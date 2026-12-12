import logging
import os
import re
import time
from pathlib import Path
from urllib.parse import urlencode

import httpx
import jwt
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import HTMLResponse
from starlette.responses import RedirectResponse
from starlette.templating import Jinja2Templates

log = logging.getLogger("curio.web")

# ---------- Settings (all required: a missing one stops the app at start) ----------
API_BASE_URL = os.environ["API_BASE_URL"]
CATEGORIES = ["Networking", "Security", "Programming"]

# Sign-out: Cognito's logout endpoint, our app client, and where Cognito
# sends the browser afterwards (must be in the app client's logout_urls).
COGNITO_DOMAIN = os.environ["COGNITO_DOMAIN"]
CLIENT_ID = os.environ["CLIENT_ID"]
LOGOUT_URL = os.environ["LOGOUT_URL"]

# The ALB's session cookie (default name), split into up to 4 shards.
ALB_SESSION_COOKIES = [f"AWSELBAuthSessionCookie-{i}" for i in range(4)]

# Identity: the ARN of OUR public ALB. Tokens signed by any other ALB are rejected.
ALB_ARN = os.environ["EXPECTED_ALB_ARN"]

# ECS sets AWS_REGION in the container; set it yourself when running locally.
AWS_REGION = os.environ["AWS_REGION"]

# Where the ALB publishes the public keys it signs x-amzn-oidc-data with.
# One key per key ID ("kid"). No trailing slash: the kid is appended as /<kid>.
ALB_KEYS_URL = f"https://public-keys.auth.elb.{AWS_REGION}.amazonaws.com"

# The kid comes from the request, so an attacker controls it. Only accept a
# UUID, so it can't change the path of the URL we fetch.
KID_PATTERN = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
    re.IGNORECASE,
)

# Separate client for the key endpoint: short timeout, no base URL.
keys_http = httpx.Client(timeout=httpx.Timeout(timeout=3.0))

# Keys already fetched, by kid. A kid's key never changes, so caching is safe.
_alb_keys: dict[str, str] = {}


# ---------- Identity: verify the user the ALB signed in ----------

class IdentityError(Exception):
    """The request has no identity we can verify. The caller returns 401."""


def get_alb_public_key(kid: str) -> str:
    """Return the ALB's public key (PEM text) for this key ID.

    Raises IdentityError on any problem. It never returns a default key,
    because a fallback key would let unverified requests through.
    """
    # 1. Reject anything that isn't a UUID before it goes into a URL.
    if not isinstance(kid, str) or not KID_PATTERN.match(kid):
        raise IdentityError("invalid key id")

    # 2. Already fetched: no network call.
    if kid in _alb_keys:
        return _alb_keys[kid]

    # 3. Fetch it. Timeouts, connection errors and 4xx/5xx all become
    #    IdentityError, so the request fails closed.
    try:
        res = keys_http.get(f"{ALB_KEYS_URL}/{kid}")
        res.raise_for_status()
    except httpx.HTTPError as e:
        raise IdentityError("could not fetch ALB public key") from e

    # 4. Check it looks like a public key before trusting or caching it.
    pem = res.text
    if not pem.startswith("-----BEGIN PUBLIC KEY-----"):
        raise IdentityError("ALB public key response is not a PEM key")

    _alb_keys[kid] = pem
    return pem


def verify_alb_identity(token: str | None) -> dict:
    """Verify x-amzn-oidc-data and return the signed-in user.

    Raises IdentityError if anything is missing or wrong. The caller turns
    that into a 401, so an unverified request never gets a page.
    """
    if not token:
        raise IdentityError("missing x-amzn-oidc-data header")

    # 1. Read the token's HEADER without verifying it yet. We only use it to
    #    decide whether to continue and which key to fetch. Nothing in it is
    #    trusted until the signature check in step 3 passes.
    try:
        header = jwt.get_unverified_header(token)
    except jwt.InvalidTokenError as e:
        raise IdentityError("malformed token") from e

    # 2. Cheap checks before any network call.
    #    alg:    the ALB always signs with ES256. Never use the alg the token names.
    #    signer: must be OUR load balancer's ARN, not any ALB in any account.
    #    client: must be our Cognito app client.
    #    exp:    the ALB puts the expiry in the token HEADER, not the payload,
    #            so jwt.decode below would not check it. We check it here.
    if header.get("alg") != "ES256":
        raise IdentityError("unexpected algorithm")
    if header.get("signer") != ALB_ARN:
        raise IdentityError("token not signed by our ALB")
    if header.get("client") != CLIENT_ID:
        raise IdentityError("token issued for another app client")
    try:
        exp = int(header.get("exp"))
    except (TypeError, ValueError) as e:
        raise IdentityError("token has no valid expiry") from e
    if exp <= time.time():
        raise IdentityError("token expired")

    # 3. Verify the signature with the ALB's public key for this kid.
    #    algorithms=["ES256"] pins the algorithm, so a token that claims
    #    another one (for example HS256) is rejected.
    key = get_alb_public_key(header.get("kid"))
    try:
        claims = jwt.decode(token, key=key, algorithms=["ES256"])
    except jwt.InvalidTokenError as e:
        raise IdentityError("invalid signature or claims") from e

    # 4. Only now are the claims trusted. sub is the stable user ID.
    sub = claims.get("sub")
    if not sub:
        raise IdentityError("token has no subject")

    groups = claims.get("cognito:groups") or []
    if isinstance(groups, str):
        groups = [groups]

    return {
        "sub": sub,
        "username": claims.get("username"),
        "email": claims.get("email"),
        "name": claims.get("given_name"),
        "roles": sorted(groups),
    }


def current_user(request: Request) -> dict:
    """FastAPI dependency: the verified signed-in user, or a 401.

    Add it to every route that shows anything to a signed-in user:
        def page(request: Request, user: dict = Depends(current_user)): ...

    In normal use the ALB has already signed the user in, so a failure here
    means a misconfiguration or a request that didn't come through the ALB.
    """
    try:
        return verify_alb_identity(request.headers.get("x-amzn-oidc-data"))
    except IdentityError as e:
        # Log the reason only. Never the header or claims: they hold personal data.
        log.warning("identity check failed: %s path=%s", e, request.url.path)
        raise HTTPException(status_code=401, detail="Not signed in")


# Pages that show a user's data must not be stored by the browser, so the
# back button after sign-out doesn't show them again from cache.
NO_STORE = {"Cache-Control": "no-store"}


# The header the web tier uses to pass the caller's identity to the API.
# It carries the same ALB-signed token as x-amzn-oidc-data, and the API verifies
# it the same way. We use our own name because the token crosses a second load
# balancer (the internal API ALB), and the x-amzn-oidc-* names belong to ALB
# authentication: on 2026-12-12 the API received no x-amzn-oidc-data at all.
API_IDENTITY_HEADER = "x-curio-identity"


def api_headers(request: Request) -> dict:
    """Headers for calls to the API: forward the ALB-signed identity.

    The API verifies the token itself, so it knows who the call is for. We
    forward the signed token, never a plain user ID that could be made up.
    """
    return {API_IDENTITY_HEADER: request.headers.get("x-amzn-oidc-data", "")}


def api_failure(e: httpx.HTTPError, what: str) -> tuple[int, str]:
    """Turn a failed API call into a status code and a message for the page.

    401/403 from the API means it couldn't verify who is calling. That is not
    an outage, so don't report it as 503: tell the user to sign in again.
    Anything else (timeouts, connection errors, API 5xx) is a real failure: 503.
    """
    if isinstance(e, httpx.HTTPStatusError) and e.response.status_code in (401, 403):
        log.warning("API refused the identity (%s): %s", e.response.status_code, what)
        return 401, "We couldn't confirm who you are. Please sign in again."
    log.exception("API call failed: %s", what)
    return 503, "API call failed"


app = FastAPI(
    title="Curio Web",
    version="0.0.1",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)

templates = Jinja2Templates(directory=str(Path(__file__).parent / "templates"))
api = httpx.Client(base_url=API_BASE_URL, timeout=httpx.Timeout(timeout=3.0))

def render(request: Request, *, user, selected=None, courses=None, error=None, status_code=200):
    return templates.TemplateResponse(
        request = request,
        name = "index.html",
        context={
            "user": user,
            "selected": selected,
            "courses": courses,
            "error": error,
            "categories": CATEGORIES,
        },
        status_code=status_code,
        headers=NO_STORE,
    )

def render_course(request, *, user, course=None, error=None, status_code=200):
    return templates.TemplateResponse(
        request = request,
        name = "course.html",
        context={
            "user": user,
            "course": course,
            "error": error,
        },
        status_code=status_code,
        headers=NO_STORE,
    )

@app.get("/health")
def health():
    return {"status": "ok"}

@app.get("/signed-out", response_class=HTMLResponse)
def signed_out(request: Request):
    return templates.TemplateResponse(
        request=request,
        name="signed_out.html",
        context={"categories": CATEGORIES},
    )
@app.get("/sign-in", response_class=HTMLResponse)
def sign_in():
    response = RedirectResponse(url="/courses", status_code=303)
    return response

@app.post("/logout")
def logout():
    # logout_uri (not redirect_uri) is where Cognito sends the browser after
    # ending its session. It must be in the app client's logout_urls.
    params = urlencode({"client_id": CLIENT_ID, "logout_uri": LOGOUT_URL})

    # 303 makes the browser follow with a GET; the default 307 would repeat the POST.
    response = RedirectResponse(url=f"{COGNITO_DOMAIN}/logout?{params}", status_code=303)

    # We can't delete the ALB's cookies, but we can replace them with expired
    # ones (same name, path "/"). Expiring a shard that doesn't exist is harmless.
    for name in ALB_SESSION_COOKIES:
        response.delete_cookie(name, path="/")

    return response


@app.get("/", response_class=HTMLResponse)
def index(request: Request):
    return templates.TemplateResponse(
        request=request,
        name="landing.html",
        context={"categories": CATEGORIES},
    )

@app.get("/courses", response_class=HTMLResponse)
def search_courses(request: Request, category: str | None = None, user: dict = Depends(current_user)):
    if not category:
        return render(request, user=user)

    if category not in CATEGORIES:
        return render(request, user=user, error = "Unknown category", status_code = 400)

    try:
        res = api.get("/courses", params={"category": category}, headers=api_headers(request))
        res.raise_for_status()
        courses = res.json()
    except httpx.HTTPError as e:
        status, message = api_failure(e, f"GET /courses category={category}")
        return render(
            request,
            user = user,
            selected = category,
            error = message,
            status_code = status,
        )
    return render(
        request,
        user = user,
        selected = category,
        courses = courses,
    )

@app.get("/courses/{course_id}", response_class=HTMLResponse)
def course_page(request: Request, course_id: str, user: dict = Depends(current_user)):
    try:
        res = api.get(f"/courses/{course_id}", headers=api_headers(request))

        if res.status_code == 404:
            return render_course(request, user=user, error="Course not found", status_code=404)
        res.raise_for_status()
        course = res.json()
    except httpx.HTTPError as e:
        status, message = api_failure(e, f"GET /courses/{course_id}")
        if status == 503:
            message = "Course unavailable right now."
        return render_course(request, user=user, error=message, status_code=status)
    return render_course(request, user=user, course=course)


import logging
import os
from pathlib import Path
from urllib.parse import urlencode

import httpx
from fastapi import FastAPI, Request, params
from fastapi.responses import HTMLResponse
from starlette.responses import RedirectResponse
from starlette.templating import Jinja2Templates

log = logging.getLogger("curio.web")

API_BASE_URL= os.environ["API_BASE_URL"]
CATEGORIES = ["Networking", "Security", "Programming"]
COGNITO_DOMAIN = os.environ["COGNITO_DOMAIN"]
CLIENT_ID = os.environ["CLIENT_ID"]
LOGOUT_URL = os.environ["LOGOUT_URL"]
ALB_SESSION_COOKIES = [f"AWSELBAuthSessionCookie-{i}" for i in range(4)]

# No interactive docs or OpenAPI schema: the web tier serves HTML to browsers,
# and publishing /docs and /openapi.json on the public site was an AppSec finding.
app = FastAPI(
    title="Curio Web",
    version="0.0.1",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)

templates = Jinja2Templates(directory=str(Path(__file__).parent / "templates"))
api = httpx.Client(base_url=API_BASE_URL, timeout=httpx.Timeout(timeout=3.0))

def render(request: Request, *, selected=None, courses=None, error=None, status_code=200):
    return templates.TemplateResponse(
        request = request,
        name = "index.html",
        context={
            "selected": selected,
            "courses": courses,
            "error": error,
            "categories": CATEGORIES,
        },
        status_code=status_code,
    )

def render_course(request, *, course=None, error=None, status_code=200):
    return templates.TemplateResponse(
        request = request,
        name = "course.html",
        context={
            "course": course,
            "error": error,
        },
        status_code=status_code,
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

@app.post("/logout", response_class=HTMLResponse)
def loggout(request: Request):
    params = urlencode(
        {"client_id": CLIENT_ID, "redirect_uri": LOGOUT_URL}
    )
    response = RedirectResponse(url=f"{COGNITO_DOMAIN}/logout?{params}", status_code=303)
    for name in ALB_SESSION_COOKIES:
        response.delete_cookie(name, path="/")

    return response


@app.get("/", response_class=HTMLResponse)
def home(request: Request):
    return render(request)

@app.get("/courses", response_class=HTMLResponse)
def search_courses(request: Request, category: str | None = None):
    if not category:
        return render(request)

    if category not in CATEGORIES:
        return render(request, error = "Unknown category", status_code = 400)

    try:
        res = api.get("/courses", params={"category": category})
        res.raise_for_status()
        courses = res.json()
    except httpx.HTTPError:
        log.exception("API call failed: GET /courses category=%s",category)
        return render(
            request,
            selected = category,
            error = "API call failed",
            status_code = 503,
        )
    return render(
        request,
        selected = category,
        courses = courses,
    )

@app.get("/courses/{course_id}", response_class=HTMLResponse)
def course_page(request: Request, course_id: str):
    try:
        res = api.get(f"/courses/{course_id}")

        if res.status_code == 404:
            return render_course(request, error="Course not found", status_code=404)
        res.raise_for_status()
        course = res.json()
    except httpx.HTTPError:
        log.exception("API call failed: GET /courses/%s", course_id)
        return render_course(request, error="Course unavailable right now.", status_code=503)
    return render_course(request, course=course)


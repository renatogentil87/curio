# Curio API - who is calling.
#
# The browser never talks to the API. The web tier calls it through the internal
# ALB and passes the ALB-signed token that the PUBLIC ALB added after sign-in
# (x-amzn-oidc-data), under our own header name, x-curio-identity. The API
# verifies that token itself, with the same checks as the web tier, so nothing
# else in the VPC can call the API as a user it isn't.
#
# Why not x-amzn-oidc-data on this hop: on 2026-12-12 the API received no
# x-amzn-oidc-data at all through the internal ALB, so every call got 401. The
# x-amzn-oidc-* names belong to ALB authentication; our own name doesn't depend
# on how a load balancer treats them. The token and its checks are unchanged.
#
# This is a copy of the web tier's verification code (app/web/app/main.py).
# If you change one, change the other.

# Header the web tier puts the signed token in. Must match API_IDENTITY_HEADER in web.
IDENTITY_HEADER = "x-curio-identity"

import logging
import os
import re
import time

import httpx
import jwt
from fastapi import HTTPException, Request

log = logging.getLogger("curio.api.identity")

# ARN of the PUBLIC (web) ALB: the one that signs users in. Not the internal ALB.
ALB_ARN = os.environ["EXPECTED_ALB_ARN"]
# Cognito app client the token must be for.
CLIENT_ID = os.environ["CLIENT_ID"]
# ECS sets AWS_REGION in the container; set it yourself when running locally.
AWS_REGION = os.environ["AWS_REGION"]

# Where the ALB publishes the public keys it signs tokens with, one per key ID.
ALB_KEYS_URL = f"https://public-keys.auth.elb.{AWS_REGION}.amazonaws.com"

# The kid comes from the request, so only accept a UUID before it goes in a URL.
KID_PATTERN = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
    re.IGNORECASE,
)

keys_http = httpx.Client(timeout=httpx.Timeout(timeout=3.0))
_alb_keys: dict[str, str] = {}


class IdentityError(Exception):
    """The request has no identity we can verify. The caller returns 401."""


def get_alb_public_key(kid: str) -> str:
    """Return the ALB's public key (PEM) for this key ID, or raise IdentityError."""
    if not isinstance(kid, str) or not KID_PATTERN.match(kid):
        raise IdentityError("invalid key id")
    if kid in _alb_keys:
        return _alb_keys[kid]
    try:
        res = keys_http.get(f"{ALB_KEYS_URL}/{kid}")
        res.raise_for_status()
    except httpx.HTTPError as e:
        raise IdentityError("could not fetch ALB public key") from e
    pem = res.text
    if not pem.startswith("-----BEGIN PUBLIC KEY-----"):
        raise IdentityError("ALB public key response is not a PEM key")
    _alb_keys[kid] = pem
    return pem


def verify_alb_identity(token: str | None) -> dict:
    """Verify x-amzn-oidc-data and return the caller, or raise IdentityError."""
    if not token:
        raise IdentityError(f"missing {IDENTITY_HEADER} header")

    # Read the header unverified, only to decide whether to go on and which key to use.
    try:
        header = jwt.get_unverified_header(token)
    except jwt.InvalidTokenError as e:
        raise IdentityError("malformed token") from e

    # Cheap checks first. The ALB puts exp in the HEADER, so check it here.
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

    # Signature check, with the algorithm pinned.
    key = get_alb_public_key(header.get("kid"))
    try:
        claims = jwt.decode(token, key=key, algorithms=["ES256"])
    except jwt.InvalidTokenError as e:
        raise IdentityError("invalid signature or claims") from e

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
    """FastAPI dependency: the verified caller, or 401.

    Use it on every route except /health:
        def route(user: dict = Depends(current_user)): ...
    """
    try:
        return verify_alb_identity(request.headers.get(IDENTITY_HEADER))
    except IdentityError as e:
        # The reason only. Never the token or the claims.
        log.warning("identity check failed: %s path=%s", e, request.url.path)
        raise HTTPException(status_code=401, detail="Not authenticated")

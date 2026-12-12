# Curio API — minimal FastAPI application.
#
# This is the API tier. Its whole job (eventually) is orchestration: take an HTTP
# request, call the right data store, return JSON. For now it does the smallest
# useful thing: a health check (what the load balancer pings to decide the
# container is alive) and a stub course lookup (so we can see the shape of a real
# endpoint before wiring DynamoDB).
#
# Run locally:  uvicorn app.main:app --reload --port 8000
# Then open:    http://localhost:8000/health   and   http://localhost:8000/docs

import os
import boto3
from boto3.dynamodb.conditions import Key
from fastapi import Depends, FastAPI, HTTPException

from app.identity import current_user


# `app` is the application object. uvicorn (the web server) looks for it by the
# import path "app.main:app" — i.e. the `app` variable in this file (app/main.py).
# The title/version just show up in the auto-generated docs at /docs.
# Docs are off in the container. The API is internal only, but there is no reason
# to publish its schema. For local work, run with ENABLE_DOCS=true to get /docs.
_docs = os.environ.get("ENABLE_DOCS", "false").lower() == "true"
app = FastAPI(
    title="Curio API",
    version="0.1.0",
    docs_url="/docs" if _docs else None,
    redoc_url="/redoc" if _docs else None,
    openapi_url="/openapi.json" if _docs else None,
)


# ---------------------------------------------------------------------------
# Health check
# ---------------------------------------------------------------------------
@app.get("/health")
def health():
    return {"status": "ok"}


# ---------------------------------------------------------------------------
# Course lookup (STUB)
# ---------------------------------------------------------------------------
# `{course_id}` in the path is a path parameter; FastAPI passes it in as the
# `course_id` argument, typed as a string.
CATALOG_TABLE = os.environ["CATALOG_TABLE"]
_dynamodb = boto3.resource("dynamodb")
_catalog = _dynamodb.Table(CATALOG_TABLE)


# ---------------------------------------------------------------------------
# Who am I
# ---------------------------------------------------------------------------
# Every route below needs `user: dict = Depends(current_user)`: without a
# verified identity the request gets 401 before the route runs. /health is the
# only route without it, so the target group health checks keep working.
@app.get("/me")
def me(user: dict = Depends(current_user)):
    # Only the stable user ID and the roles. Nothing else about the person.
    return {"sub": user["sub"], "roles": user["roles"]}


@app.get("/courses/{course_id}")
def get_course(course_id: str, user: dict = Depends(current_user)):
    result = _catalog.query(
        KeyConditionExpression=Key("course_id").eq(course_id)
    )
    items = result.get("Items", [])
    if not items:
        raise HTTPException(status_code=404, detail="course not found")

    return items[0]


@app.get("/courses")
def list_courses(category: str, user: dict = Depends(current_user)):
    # Query the GSI named "category" (PK category, SK course_id).
    result = _catalog.query(
        IndexName="category",
        KeyConditionExpression=Key("category").eq(category),
    )
    # An empty list is a valid answer ("no courses in this category"):
    # return [] with 200, never an error.
    return result.get("Items", [])
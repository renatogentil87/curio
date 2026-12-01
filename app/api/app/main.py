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

from fastapi import FastAPI, HTTPException

# `app` is the application object. uvicorn (the web server) looks for it by the
# import path "app.main:app" — i.e. the `app` variable in this file (app/main.py).
# The title/version just show up in the auto-generated docs at /docs.
app = FastAPI(title="Curio API", version="0.1.0")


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
@app.get("/courses/{course_id}")
def get_course(course_id: str):
    # --- placeholder data. Replace with a DynamoDB GetItem when the table is wired. ---
    fake_catalog = {
        "c-101": {"course_id": "c-101", "title": "Learn Python", "price": 49.0},
    }

    course = fake_catalog.get(course_id)

    # If the course isn't found, return a proper 404 instead of null. Raising
    # HTTPException is how FastAPI turns an error into the right HTTP status code.
    if course is None:
        raise HTTPException(status_code=404, detail="course not found")

    return course

# Dockerfile for the Curio API.
#
# A Dockerfile is a recipe for building an *image*: a frozen, self-contained
# filesystem with your app and everything it needs to run. ECS/Fargate will run
# this image as a *container* (a running instance of the image).
#
# Build:  docker build -t curio-api:local .
# Run:    docker run --rm -p 8000:8000 curio-api:local
# Test:   curl http://localhost:8000/health

# ---------------------------------------------------------------------------
# Base image
# ---------------------------------------------------------------------------
# Start FROM an official Python image. "slim" is a smaller variant (less to
# download, smaller attack surface) that still has pip. The tag pins the Python
# version so builds are reproducible. "bookworm" is the Debian release it's built
# on. Verify the current digest/tag before relying on it in a pipeline.
FROM python:3.12-slim-bookworm

# ---------------------------------------------------------------------------
# Environment hygiene
# ---------------------------------------------------------------------------
# PYTHONDONTWRITEBYTECODE: don't write .pyc files (pointless in a container).
# PYTHONUNBUFFERED: send stdout/stderr straight out, unbuffered, so your logs
#   appear in CloudWatch immediately instead of being held in a buffer.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# ---------------------------------------------------------------------------
# Working directory
# ---------------------------------------------------------------------------
# All following commands run from /app inside the image. Our code will live here.
WORKDIR /app

# ---------------------------------------------------------------------------
# Dependencies first (layer caching)
# ---------------------------------------------------------------------------
# Copy ONLY requirements.txt first, then install. Docker caches each step as a
# "layer". Because dependencies change far less often than your code, doing this
# before copying the code means that editing main.py does NOT re-run pip install
# — Docker reuses the cached dependency layer. This makes rebuilds fast.
# --no-cache-dir keeps the image small (don't keep pip's download cache).
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# ---------------------------------------------------------------------------
# Application code
# ---------------------------------------------------------------------------
# Now copy the app package (app/main.py, app/__init__.py). This layer is the one
# that changes when you edit code, and it's cheap to rebuild.
COPY app ./app

# ---------------------------------------------------------------------------
# Run as a non-root user (security)
# ---------------------------------------------------------------------------
# By default a container runs as root. If the app is ever compromised, root in
# the container is a bigger problem than an unprivileged user. Create a plain user
# and switch to it. This is a best practice a security review will look for.
RUN useradd --create-home --uid 10001 appuser
USER appuser

# ---------------------------------------------------------------------------
# Port
# ---------------------------------------------------------------------------
# Document that the app listens on 8000. EXPOSE is informational (it does not
# actually publish the port); the -p flag on `docker run` and the ECS task
# definition's port mapping are what really open it.
EXPOSE 8000

# ---------------------------------------------------------------------------
# Start command
# ---------------------------------------------------------------------------
# Launch uvicorn (the ASGI web server) serving the `app` object from app/main.py.
# --host 0.0.0.0 is REQUIRED in a container: it binds all interfaces so traffic
#   from outside the container reaches the app. (127.0.0.1 would only accept
#   connections from inside the container itself — the ALB could never reach it.)
# No --reload here: that's a local-dev convenience, never in a running image.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]

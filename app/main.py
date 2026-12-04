"""Recipe book app HTTP API (FastAPI)."""

import html
import logging
import socket
import sys
import time
import uuid
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Query, Request, UploadFile
from fastapi.responses import HTMLResponse, JSONResponse, Response
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Counter, Gauge, Histogram, generate_latest
from pydantic import BaseModel, Field
from sqlalchemy import select

from .analytics import Analytics
from .config import ConfigError, Settings, load_settings
from .db import Database, Recipe
from .logs import setup_logging
from .security import check_password
from .storage import make_storage

log = logging.getLogger("campus")
HOSTNAME = socket.gethostname()


class RecipeIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    description: str = Field(default="", max_length=5000)
    ingredients: str = Field(default="", max_length=5000)
    cook_time_minutes: int = Field(default=0, ge=0, le=1440)
    servings: int = Field(default=1, ge=1, le=100)


class RecipeOut(RecipeIn):
    id: int
    created_at: str
    attachment_name: str | None = None


class PasswordIn(BaseModel):
    password: str


def to_out(recipe: Recipe) -> RecipeOut:
    return RecipeOut(
        id=recipe.id,
        title=recipe.title,
        description=recipe.description,
        ingredients=recipe.ingredients,
        cook_time_minutes=recipe.cook_time_minutes,
        servings=recipe.servings,
        created_at=recipe.created_at.isoformat(),
        attachment_name=recipe.attachment_name,
    )


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or load_settings()
    setup_logging(settings.log_level, settings.log_format, settings.secrets)

    db = Database(settings.db_url)
    storage = make_storage(settings.storage_backend, settings.bucket)

    registry = CollectorRegistry()
    requests_total = Counter("http_requests_total", "HTTP requests", ["method", "route", "status"], registry=registry)
    latency = Histogram("http_request_duration_seconds", "Request latency", ["method", "route"], registry=registry)
    recipes_total = Gauge("recipes_total", "Recipes stored in the database", registry=registry)
    db_up = Gauge("db_up", "1 if the database answers", registry=registry)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        db.create_schema()
        app.state.analytics = Analytics(settings.clickhouse_url, settings.app_owner)
        log.info("started", extra={"event": "startup"})
        log.info("db=%s storage=%s version=%s", settings.db_engine, settings.storage_backend, settings.app_version)
        yield
        db.engine.dispose()
        log.info("stopped", extra={"event": "shutdown"})

    app = FastAPI(title=settings.app_name, version=settings.app_version, lifespan=lifespan)

    @app.middleware("http")
    async def observe(request: Request, call_next):
        request_id = request.headers.get("x-request-id") or uuid.uuid4().hex[:16]
        start = time.perf_counter()
        status = 500
        try:
            response = await call_next(request)
            status = response.status_code
            response.headers["x-request-id"] = request_id
            return response
        finally:
            elapsed = time.perf_counter() - start
            route = getattr(request.scope.get("route"), "path", "unmatched")
            requests_total.labels(request.method, route, str(status)).inc()
            latency.labels(request.method, route).observe(elapsed)
            if route != "/metrics":
                log.info(
                    "request",
                    extra={
                        "request_id": request_id,
                        "method": request.method,
                        "path": request.url.path,
                        "status": status,
                        "duration_ms": round(elapsed * 1000, 1),
                    },
                )

    @app.get("/", response_class=HTMLResponse)
    def home():
        return (
            f"<!doctype html><title>{html.escape(settings.app_name)}</title>"
            f"<h1>{html.escape(settings.app_name)}</h1>"
            f"<p>Owner: <b>{html.escape(settings.app_owner)}</b></p>"
            f"<p>Version {html.escape(settings.app_version)} · served by {html.escape(HOSTNAME)}</p>"
        )

    @app.get("/info")
    def info():
        return {
            "app": settings.app_name,
            "owner": settings.app_owner,
            "version": settings.app_version,
            "git_sha": settings.git_sha,
            "hostname": HOSTNAME,
            "db_engine": settings.db_engine,
            "storage_backend": settings.storage_backend,
            "analytics": app.state.analytics.enabled,
        }

    @app.get("/healthz")
    def healthz():
        return {"status": "ok"}

    @app.get("/readyz")
    def readyz():
        checks = {"db": db.ping(), "storage": storage.check()}
        code = 200 if all(checks.values()) else 503
        return JSONResponse({"ready": code == 200, "checks": checks}, status_code=code)

    @app.get("/metrics")
    def metrics():
        up = db.ping()
        db_up.set(1 if up else 0)
        if up:
            recipes_total.set(db.count_recipes())
        return Response(generate_latest(registry), media_type=CONTENT_TYPE_LATEST)

    @app.get("/api/recipes", response_model=list[RecipeOut])
    def list_recipes(limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0)):
        with db.session() as s:
            rows = s.scalars(select(Recipe).order_by(Recipe.id).limit(limit).offset(offset)).all()
            return [to_out(r) for r in rows]

    @app.post("/api/recipes", response_model=RecipeOut, status_code=201)
    def create_recipe(body: RecipeIn):
        with db.session() as s:
            recipe = Recipe(
                title=body.title,
                description=body.description,
                ingredients=body.ingredients,
                cook_time_minutes=body.cook_time_minutes,
                servings=body.servings,
            )
            s.add(recipe)
            s.commit()
            app.state.analytics.record("create", recipe.id)
            return to_out(recipe)

    def get_or_404(s, recipe_id: int) -> Recipe:
        recipe = s.get(Recipe, recipe_id)
        if not recipe:
            raise HTTPException(404, "recipe not found")
        return recipe

    @app.get("/api/recipes/{recipe_id}", response_model=RecipeOut)
    def get_recipe(recipe_id: int):
        with db.session() as s:
            return to_out(get_or_404(s, recipe_id))

    @app.put("/api/recipes/{recipe_id}", response_model=RecipeOut)
    def update_recipe(recipe_id: int, body: RecipeIn):
        with db.session() as s:
            recipe = get_or_404(s, recipe_id)
            recipe.title, recipe.description, recipe.ingredients, recipe.cook_time_minutes, recipe.servings = (
                body.title,
                body.description,
                body.ingredients,
                body.cook_time_minutes,
                body.servings,
            )
            s.commit()
            app.state.analytics.record("update", recipe.id)
            return to_out(recipe)

    @app.delete("/api/recipes/{recipe_id}", status_code=204)
    def delete_recipe(recipe_id: int):
        with db.session() as s:
            s.delete(get_or_404(s, recipe_id))
            s.commit()
            app.state.analytics.record("delete", recipe_id)
        return Response(status_code=204)

    @app.post("/api/recipes/{recipe_id}/attachment", response_model=RecipeOut)
    async def upload(recipe_id: int, file: UploadFile):
        data = await file.read()
        if len(data) > 10 * 1024 * 1024:
            raise HTTPException(413, "file too large (max 10 MB)")
        with db.session() as s:
            recipe = get_or_404(s, recipe_id)
            key = f"recipes/{recipe_id}/{uuid.uuid4().hex}"
            storage.put(key, data, file.content_type or "application/octet-stream")
            recipe.attachment_key, recipe.attachment_name = key, file.filename
            recipe.attachment_type = file.content_type
            s.commit()
            app.state.analytics.record("attach", recipe.id)
            return to_out(recipe)

    @app.get("/api/recipes/{recipe_id}/attachment")
    def download(recipe_id: int):
        with db.session() as s:
            recipe = get_or_404(s, recipe_id)
            if not recipe.attachment_key:
                raise HTTPException(404, "no attachment")
            data = storage.get(recipe.attachment_key)
            headers = {"content-disposition": f'attachment; filename="{recipe.attachment_name}"'}
            return Response(data, media_type=recipe.attachment_type or "application/octet-stream", headers=headers)

    @app.post("/api/admin/check-password")
    def password_policy(body: PasswordIn):
        return check_password(
            body.password,
            min_length=settings.password_min_length,
            require_symbol=settings.password_require_symbol,
        )

    return app


def _build() -> FastAPI:
    try:
        return create_app()
    except ConfigError as exc:
        print(f"CONFIG ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2) from None


app = _build() if "pytest" not in sys.modules else None

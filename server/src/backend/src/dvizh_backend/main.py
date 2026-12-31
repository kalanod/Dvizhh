import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

import uvicorn
from fastapi import FastAPI

from dvizh_backend.api.errors import register_error_handlers
from dvizh_backend.api.routers import (
    admin,
    discovery,
    events,
    friends,
    lifecycle,
    maps,
    media,
    personal,
    system,
    tags,
    users,
)
from dvizh_backend.api.routers import settings as settings_router
from dvizh_backend.api.update_gate import UpdateGate
from dvizh_backend.config import get_settings
from dvizh_backend.database.database_service import DatabaseService
from dvizh_backend.logging import error_fields
from dvizh_backend.logging.http import RequestLoggingMiddleware, configure_http_logging
from dvizh_backend.services.update_policy import UpdatePolicy
from dvizh_backend.storage import MediaStorage

settings = get_settings()
update_policy = UpdatePolicy()
logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    database_service = DatabaseService(settings.database_url)
    app.state.database_service = database_service
    app.state.media_storage = MediaStorage(settings)
    try:
        await database_service.ping()
    except Exception as exc:
        if settings.require_database:
            await database_service.dispose()
            raise
        logger.warning(
            "Database unavailable", extra={"dependency": "postgresql", **error_fields(exc)}
        )
    try:
        async with update_policy.monitor(str(settings.app_updates_url)):
            yield
    finally:
        await database_service.dispose()


class Application(FastAPI):
    def build_middleware_stack(self) -> RequestLoggingMiddleware:
        return RequestLoggingMiddleware(super().build_middleware_stack())


app = Application(
    title=settings.app_name,
    description="API персонализированной афиши событий: пользователи, события и участие в них.",
    docs_url="/api/docs",
    redoc_url="/api/redoc",
    openapi_url="/api/openapi.json",
    swagger_ui_oauth2_redirect_url="/api/docs/oauth2-redirect",
    lifespan=lifespan,
)
app.add_middleware(UpdateGate, policy=update_policy)
app.include_router(admin.router)
app.include_router(settings_router.router)
app.include_router(tags.router)
app.include_router(users.router)
app.include_router(friends.router)
app.include_router(discovery.router)
app.include_router(events.router)
app.include_router(lifecycle.router)
app.include_router(media.router)
app.include_router(maps.router)
app.include_router(personal.router)
app.include_router(system.router)
register_error_handlers(app)


if __name__ == "__main__":
    configure_http_logging("backend")
    uvicorn.run(app, host="0.0.0.0", port=8000, log_config=None, access_log=False)

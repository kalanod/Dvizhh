"""Client compatibility hints never establish identity or grant access."""

from starlette.datastructures import Headers
from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Receive, Scope, Send

from dvizh_backend.services.update_policy import UpdatePolicy


class UpdateGate:
    def __init__(self, app: ASGIApp, policy: UpdatePolicy) -> None:
        self.app = app
        self.policy = policy

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        minimum = self.policy.minimum_build
        if (
                minimum > 1
                and scope["type"] == "http"
                and scope["method"] != "OPTIONS"
                and scope["path"] != "/api/health"
                and _outdated(Headers(scope=scope), minimum)
        ):
            response = JSONResponse(
                {"code": "APP_UPDATE_REQUIRED", "detail": "Обновите приложение Движж."},
                status_code=409,
            )
            await response(scope, receive, send)
            return
        await self.app(scope, receive, send)


def _outdated(headers: Headers, minimum: int) -> bool:
    build = headers.get("x-dvizh-build", "")
    return (
            headers.get("x-dvizh-client") == "flutter"
            and headers.get("x-dvizh-platform") == "android"
            and headers.get("x-dvizh-channel") == "beta"
            and len(build) <= 10
            and build.isascii()
            and build.isdecimal()
            and 0 < int(build) < minimum
    )

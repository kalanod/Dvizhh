"""HTTP session identity and authorization helpers."""

import asyncio
from typing import Annotated
from urllib.parse import urlsplit
from uuid import UUID

from fastapi import Depends, HTTPException, Request, Security
from fastapi.security import APIKeyCookie, HTTPAuthorizationCredentials, HTTPBearer

from dvizh_backend.config import Settings, get_settings
from dvizh_backend.services.account_gateway import (
    AccountCommandError,
    AdminAccount,
    fetch_current_account,
)

access_bearer = HTTPBearer(
    scheme_name="DvizhBearer", bearerFormat="JWT", auto_error=False,
)
access_cookie = APIKeyCookie(name="dvizh_access", scheme_name="DvizhCookie", auto_error=False)
BearerCredentials = Annotated[HTTPAuthorizationCredentials | None, Security(access_bearer)]
CookieCredentials = Annotated[str | None, Security(access_cookie)]


def authentication_required() -> HTTPException:
    return HTTPException(401, "Authentication required", headers={"WWW-Authenticate": "Bearer"})


def request_access_token(request: Request) -> str:
    authorization = request.headers.get("authorization")
    if authorization is None:
        return request.cookies.get("dvizh_access", "")
    parts = authorization.split()
    if len(parts) != 2 or parts[0].lower() != "bearer":
        raise authentication_required()
    return parts[1]


def check_cookie_write(request: Request, header: str = "x-dvizh-account") -> None:
    if request.headers.get("authorization") is not None or request.method in (
            "GET", "HEAD", "OPTIONS",
    ):
        return
    if request.headers.get(header) != "1":
        raise HTTPException(403, f"{header}: 1 header required")
    origin = request.headers.get("origin")
    if not origin:
        return
    try:
        parsed = urlsplit(origin)
        if (
                parsed.netloc.lower() == request.headers.get("host", "").lower()
                and parsed.scheme in ("http", "https")
                and parsed.username is None
                and parsed.path in ("", "/")
                and not parsed.query
                and not parsed.fragment
        ):
            return
    except ValueError:
        pass
    raise HTTPException(403, "Cross-origin account writes are forbidden")


def check_viewer_filters(
        viewer: UUID | None, viewer_id: UUID | None, friends_of: UUID | None,
) -> None:
    if viewer is None and (viewer_id is not None or friends_of is not None):
        raise authentication_required()
    if viewer_id is not None and viewer_id != viewer:
        raise HTTPException(403, "Viewer must match the authenticated account")
    if friends_of is not None and friends_of != viewer:
        raise HTTPException(403, "Friend ranking requires your authenticated account")


async def require_admin(
        request: Request,
        settings: Annotated[Settings, Depends(get_settings)],
        _bearer: BearerCredentials,
        _cookie: CookieCredentials,
) -> AdminAccount:
    token = request_access_token(request)
    if not token:
        raise authentication_required()
    check_cookie_write(request, "X-Dvizh-Admin")
    try:
        account = await asyncio.to_thread(fetch_current_account, settings.auth_url, token)
    except AccountCommandError as error:
        raise HTTPException(error.status_code, str(error)) from None
    if account.role != "admin":
        raise HTTPException(403, "Administrator access required")
    return account

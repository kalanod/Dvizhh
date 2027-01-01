from collections.abc import AsyncIterator
from fastapi import Depends, HTTPException, Request, Security
from fastapi.security import APIKeyCookie, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession
from typing import Annotated
from urllib.parse import urlsplit

from dvizh_auth.config import get_settings
from dvizh_auth.database import Database
from dvizh_auth.models import Account
from dvizh_auth.repository import AccountRepository, SessionRepository
from dvizh_auth.services.session_service import InvalidSessionError, SessionService

account_credentials = [
    Security(HTTPBearer(scheme_name="DvizhBearer", bearerFormat="JWT", auto_error=False)),
    Security(APIKeyCookie(name="dvizh_access", scheme_name="DvizhCookie", auto_error=False)),
]


def get_database(request: Request) -> Database:
    return request.app.state.database


async def get_session(
        database: Annotated[Database, Depends(get_database)],
) -> AsyncIterator[AsyncSession]:
    async with database.session() as session:
        yield session


SessionDep = Annotated[AsyncSession, Depends(get_session, scope="function")]


async def require_account(request: Request, session: SessionDep) -> Account:
    try:
        return await SessionService(get_settings()).current_account(
            access_token(request), AccountRepository(session), SessionRepository(session)
        )
    except InvalidSessionError:
        raise HTTPException(status_code=401, detail="Authentication required") from None


def access_token(request: Request) -> str:
    authorization = request.headers.get("authorization")
    if authorization is None:
        return request.cookies.get("dvizh_access", "")
    parts = authorization.split()
    if len(parts) != 2 or parts[0].lower() != "bearer":
        raise HTTPException(status_code=401, detail="Authentication required")
    return parts[1]


CurrentAccount = Annotated[Account, Depends(require_account)]


async def require_admin(account: CurrentAccount) -> Account:
    if account.role.name != "admin":
        raise HTTPException(status_code=403, detail="Administrator role required")
    return account


def require_account_write(request: Request) -> None:
    if request.headers.get("authorization") is not None:
        return  # The caller already authenticated using the explicit Bearer credential.
    require_cookie_write(request)


def require_cookie_write(request: Request) -> None:
    if request.headers.get("x-dvizh-account") != "1":
        raise HTTPException(status_code=403, detail="Account write header required")
    check_origin(request)


def check_origin(request: Request) -> None:
    origin = request.headers.get("origin")
    if origin:
        try:
            parsed = urlsplit(origin)
        except ValueError:
            raise HTTPException(status_code=403, detail="Invalid request origin") from None
        if (
                parsed.scheme not in {"http", "https"}
                or parsed.netloc.lower() != request.headers.get("host", "").lower()
                or parsed.username is not None
                or parsed.path not in {"", "/"}
                or parsed.query
                or parsed.fragment
        ):
            raise HTTPException(status_code=403, detail="Cross-origin account writes are forbidden")

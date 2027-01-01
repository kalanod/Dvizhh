from datetime import UTC, datetime
from fastapi import APIRouter, HTTPException, Request, Response, status
from fastapi.responses import JSONResponse
from uuid import UUID

from dvizh_auth.api.dependencies import (
    SessionDep,
    access_token,
    account_credentials,
    check_origin,
    require_account,
    require_account_write,
    require_cookie_write,
)
from dvizh_auth.api.schemas.account import (
    ChangePasswordRequest,
    CurrentAccountResponse,
    LoginRequest,
    RefreshRequest,
    RegisterRequest,
    RegisterResponse,
    SessionResponse,
    TokenResponse,
    UpdateAccountRequest,
    Username,
    UsernameAvailabilityResponse,
)
from dvizh_auth.config import get_settings
from dvizh_auth.repository import SessionRepository
from dvizh_auth.services.account_service import (
    AccountConflictError,
    AccountService,
    InvalidCurrentPasswordError,
)
from dvizh_auth.services.session_service import SessionClient, SessionService, Tokens

settings = get_settings()
router = APIRouter(prefix="/api/auth")
NO_STORE = {"Cache-Control": "no-store"}


@router.get("/username-availability", response_model=UsernameAvailabilityResponse, tags=["account"])
async def username_availability(
        username: Username, session: SessionDep, response: Response,
) -> UsernameAvailabilityResponse:
    response.headers["Cache-Control"] = "no-store"
    return UsernameAvailabilityResponse(
        username=username, available=await AccountService(session).username_available(username),
    )


@router.post(
    "/register",
    status_code=status.HTTP_201_CREATED,
    response_model=RegisterResponse,
    tags=["account"],
)
async def register(
        data: RegisterRequest,
        session: SessionDep,
) -> RegisterResponse:
    try:
        account = await AccountService(session).register(data)
    except AccountConflictError:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Username or email is already registered",
        ) from None

    return RegisterResponse(id=account.id, username=account.username, email=account.email)


async def start_session(data: LoginRequest, session: SessionDep, client: SessionClient) -> Tokens:
    account = await AccountService(session).authenticate(
        login=str(data.login),
        password=data.password.get_secret_value(),
        lock_account=True,
    )
    if account is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid login or password",
        )

    return await SessionService(settings).start(account.id, client, SessionRepository(session))


def is_https(request: Request) -> bool:
    # Auth API is internal. The public gateway overwrites X-Forwarded-Proto.
    return request.scope.get("scheme") == "https" or request.headers.get(
        "x-forwarded-proto"
    ) == "https"


def web_tokens(request: Request, tokens: Tokens) -> Response:
    response = Response(status_code=204, headers=NO_STORE)
    response.set_cookie(
        key="dvizh_access",
        value=tokens.access_token,
        max_age=tokens.expires_in,
        path="/",
        httponly=True,
        secure=settings.access_cookie_secure or is_https(request),
        samesite="lax",
    )
    response.set_cookie(
        key=settings.refresh_cookie_name,
        value=tokens.refresh_token,
        max_age=settings.refresh_token_ttl_seconds,
        path=settings.refresh_cookie_path,
        httponly=True,
        secure=settings.refresh_cookie_secure or is_https(request),
        samesite="lax",
    )
    return response


def clear_web_tokens(request: Request, response: Response) -> Response:
    response.delete_cookie(
        "dvizh_access", path="/", httponly=True,
        secure=settings.access_cookie_secure or is_https(request),
    )
    response.delete_cookie(
        settings.refresh_cookie_name, path=settings.refresh_cookie_path, httponly=True,
        secure=settings.refresh_cookie_secure or is_https(request),
    )
    return response


def invalid_refresh() -> Response:
    # Returning the response lets the transaction commit any replay revocation.
    return JSONResponse({"detail": "Refresh session is invalid"}, status_code=401, headers=NO_STORE)


@router.post("/login", status_code=status.HTTP_204_NO_CONTENT, tags=["web-session"])
async def login(data: LoginRequest, request: Request, session: SessionDep) -> Response:
    check_origin(request)
    return web_tokens(request, await start_session(data, session, "web"))


@router.post("/refresh", status_code=204, responses={401: {"description": "Invalid session"}},
             tags=["web-session"])
async def refresh(request: Request, session: SessionDep) -> Response:
    require_cookie_write(request)
    tokens = await SessionService(settings).refresh(
        request.cookies.get(settings.refresh_cookie_name, ""), "web", SessionRepository(session)
    )
    return web_tokens(request, tokens) if tokens else clear_web_tokens(request, invalid_refresh())


@router.post("/mobile/login", response_model=TokenResponse, tags=["mobile-session"])
async def mobile_login(data: LoginRequest, response: Response, session: SessionDep) -> Tokens:
    response.headers.update(NO_STORE)
    return await start_session(data, session, "mobile")


@router.post("/mobile/refresh", response_model=TokenResponse, tags=["mobile-session"])
async def mobile_refresh(
        data: RefreshRequest, response: Response, session: SessionDep,
) -> Tokens | Response:
    response.headers.update(NO_STORE)
    tokens = await SessionService(settings).refresh(
        data.refresh_token.get_secret_value(), "mobile", SessionRepository(session)
    )
    return tokens if tokens else invalid_refresh()


@router.post("/mobile/logout", status_code=204, tags=["mobile-session"])
async def mobile_logout(data: RefreshRequest, session: SessionDep) -> Response:
    await SessionService(settings).revoke_refresh(
        data.refresh_token.get_secret_value(), "mobile", SessionRepository(session)
    )
    return Response(status_code=204, headers=NO_STORE)


@router.get("/me", response_model=CurrentAccountResponse, tags=["account"],
            dependencies=account_credentials)
async def current_account(
        request: Request, session: SessionDep, response: Response,
) -> CurrentAccountResponse:
    response.headers.update(NO_STORE)
    account = await require_account(request, session)
    return CurrentAccountResponse(
        id=account.id,
        username=account.username,
        email=account.email,
        role=account.role.name,
    )


@router.patch("/me", response_model=CurrentAccountResponse, tags=["account"],
              dependencies=account_credentials)
async def update_current_account(
        data: UpdateAccountRequest,
        request: Request,
        session: SessionDep,
) -> CurrentAccountResponse:
    account = await require_account(request, session)
    require_account_write(request)
    try:
        await AccountService(session).update(account, data)
    except AccountConflictError:
        raise HTTPException(
            status_code=409, detail="Username or email is already registered"
        ) from None
    return CurrentAccountResponse(
        id=account.id,
        username=account.username,
        email=account.email,
        role=account.role.name,
    )


@router.post("/password", status_code=status.HTTP_204_NO_CONTENT, tags=["account"],
             dependencies=account_credentials)
async def change_password(
        data: ChangePasswordRequest,
        request: Request,
        session: SessionDep,
) -> Response:
    account = await require_account(request, session)
    require_account_write(request)
    try:
        await AccountService(session).change_password(account.id, data)
    except InvalidCurrentPasswordError:
        raise HTTPException(status_code=400, detail="Invalid current password") from None
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/logout", status_code=204, tags=["web-session"])
async def logout(request: Request, session: SessionDep) -> Response:
    require_cookie_write(request)
    service = SessionService(settings)
    sessions = SessionRepository(session)
    await service.revoke_refresh(
        request.cookies.get(settings.refresh_cookie_name, ""), "web", sessions
    )
    await service.revoke_web_access(request.cookies.get("dvizh_access", ""), sessions)
    return clear_web_tokens(request, Response(status_code=204, headers=NO_STORE))


@router.get("/sessions", response_model=list[SessionResponse], tags=["sessions"],
            dependencies=account_credentials)
async def list_sessions(
        request: Request, response: Response, session: SessionDep,
) -> list[SessionResponse]:
    account = await require_account(request, session)
    current = SessionService(settings).access_claims(access_token(request)).session_id
    response.headers.update(NO_STORE)
    return [
        SessionResponse(
            id=item.id, client=item.client, created_at=item.created_at,
            refreshed_at=item.refreshed_at, expires_at=item.expires_at, current=item.id == current,
        )
        for item in await SessionRepository(session).list_active(account.id, datetime.now(UTC))
    ]


@router.delete("/sessions/{session_id}", status_code=204, tags=["sessions"],
               dependencies=account_credentials)
async def revoke_session(session_id: UUID, request: Request, session: SessionDep) -> Response:
    account = await require_account(request, session)
    require_account_write(request)
    await SessionRepository(session).revoke_for_account(account.id, session_id)
    response = Response(status_code=204, headers=NO_STORE)
    if request.headers.get("authorization") is None:
        current = SessionService(settings).access_claims(access_token(request)).session_id
        if session_id == current:
            return clear_web_tokens(request, response)
    return response

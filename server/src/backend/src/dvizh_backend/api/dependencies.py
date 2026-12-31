import asyncio
from collections.abc import AsyncIterator
from typing import Annotated
from uuid import UUID

from fastapi import Depends, HTTPException, Request, Response
from sqlalchemy.ext.asyncio import AsyncSession

from dvizh_backend.api.security import (
    BearerCredentials,
    CookieCredentials,
    authentication_required,
    check_cookie_write,
    request_access_token,
)
from dvizh_backend.config import Settings, get_settings
from dvizh_backend.database.database_service import DatabaseService
from dvizh_backend.database.services.event_read_scope import (
    allow_author_private_events,
    hide_private_events,
)
from dvizh_backend.services.account_context import AccountRequestContext
from dvizh_backend.services.account_gateway import (
    AccountCommandError,
    AccountGateway,
    AdminAccount,
    fetch_current_account,
)
from dvizh_backend.services.event_service import EventService
from dvizh_backend.services.maps_service import MapsService
from dvizh_backend.services.media_service import MediaService
from dvizh_backend.services.notification_service import NotificationService
from dvizh_backend.services.settings_service import SettingsService
from dvizh_backend.services.tag_service import TagService
from dvizh_backend.services.user_service import UserService
from dvizh_backend.storage import MediaStorage


def get_database_service(request: Request) -> DatabaseService:
    return request.app.state.database_service


def is_flutter_client(request: Request) -> bool:
    return request.headers.get("X-Dvizh-Client") == "flutter"


FlutterClientDep = Annotated[bool, Depends(is_flutter_client)]


async def get_db_session(
        database_service: Annotated[DatabaseService, Depends(get_database_service)],
        flutter_client: FlutterClientDep,
) -> AsyncIterator[AsyncSession]:
    async with database_service.session() as session:
        if flutter_client:
            hide_private_events(session)
        yield session


DatabaseSession = Annotated[AsyncSession, Depends(get_db_session, scope="function")]


def get_user_service(
        session: DatabaseSession, settings: Annotated[Settings, Depends(get_settings)]
) -> UserService:
    return UserService(session, AccountGateway(settings.auth_url))


UserServiceDep = Annotated[UserService, Depends(get_user_service)]

SettingsDep = Annotated[Settings, Depends(get_settings)]


def get_media_storage(request: Request) -> MediaStorage:
    return request.app.state.media_storage


def get_tag_service(session: DatabaseSession) -> TagService:
    return TagService(session)


TagServiceDep = Annotated[TagService, Depends(get_tag_service)]


def get_settings_service(tags: TagServiceDep, users: UserServiceDep) -> SettingsService:
    return SettingsService(tags, users)


SettingsServiceDep = Annotated[SettingsService, Depends(get_settings_service)]


def get_maps_service(settings: SettingsDep) -> MapsService:
    return MapsService(settings)


MapsServiceDep = Annotated[MapsService, Depends(get_maps_service)]


def get_timezone_service():
    from dvizh_backend.services.event_timezone_service import EventTimezoneService

    return EventTimezoneService()


def get_account_context(
        request: Request, _bearer: BearerCredentials, _cookie: CookieCredentials,
) -> AccountRequestContext:
    return AccountRequestContext(
        token=request_access_token(request),
        host=request.headers.get("host", ""),
        origin=request.headers.get("origin"),
        write_header=request.headers.get("x-dvizh-account", ""),
        bearer=request.headers.get("authorization") is not None,
    )


AccountContextDep = Annotated[AccountRequestContext, Depends(get_account_context)]


async def get_optional_account(
        request: Request,
        settings: SettingsDep,
        _bearer: BearerCredentials,
        _cookie: CookieCredentials,
) -> AdminAccount | None:
    """Resolve the request's verified account, if credentials were supplied."""
    token = request_access_token(request)
    if not token:
        return None
    try:
        return await asyncio.to_thread(fetch_current_account, settings.auth_url, token)
    except AccountCommandError as error:
        if error.status_code == 401:
            raise authentication_required() from None
        raise HTTPException(error.status_code, str(error)) from None


OptionalAccountDep = Annotated[AdminAccount | None, Depends(get_optional_account)]


def require_verified_account(
        request: Request, response: Response, account: OptionalAccountDep,
) -> AdminAccount:
    if account is None:
        raise authentication_required()
    check_cookie_write(request)
    response.headers["Cache-Control"] = "private, no-store"
    return account


RequiredAccountDep = Annotated[AdminAccount, Depends(require_verified_account)]


async def get_discovery_viewer(account: OptionalAccountDep) -> UUID | None:
    return account.id if account is not None else None


OptionalActorDep = Annotated[UUID | None, Depends(get_discovery_viewer)]


def get_event_db_session(session: DatabaseSession, actor: OptionalActorDep) -> AsyncSession:
    allow_author_private_events(session, actor)
    return session


EventDatabaseSession = Annotated[AsyncSession, Depends(get_event_db_session)]


def get_event_service(session: EventDatabaseSession, request: Request) -> EventService:
    from dvizh_backend.services.place_geocoding import ProfileCityGeocoder

    cities = ProfileCityGeocoder.from_settings(
        get_settings(), request.headers.get("referer", str(request.base_url)),
    )
    return EventService(session, cities)


EventServiceDep = Annotated[EventService, Depends(get_event_service)]


def get_media_service(
        session: EventDatabaseSession,
        storage: Annotated[MediaStorage, Depends(get_media_storage)],
        settings: SettingsDep,
) -> MediaService:
    return MediaService(session, storage, settings)


def get_notification_service(session: EventDatabaseSession) -> NotificationService:
    return NotificationService(session)


MediaServiceDep = Annotated[MediaService, Depends(get_media_service)]
NotificationServiceDep = Annotated[NotificationService, Depends(get_notification_service)]


def require_actor(request: Request, response: Response, actor: OptionalActorDep) -> UUID:
    if actor is None:
        raise authentication_required()
    check_cookie_write(request)
    response.headers["Cache-Control"] = "private, no-store"
    return actor


RequiredActorDep = Annotated[UUID, Depends(require_actor)]


def check_actor(actor: UUID, claimed: UUID | None) -> None:
    if claimed is not None and actor != claimed:
        raise HTTPException(403, "Requested user does not match the authenticated account")


async def get_discovery_service(
        session: EventDatabaseSession, settings: SettingsDep, request: Request,
):
    from dvizh_backend.database.services.discovery import DiscoveryRepository
    from dvizh_backend.services.discovery_service import EventDiscoveryService
    await DiscoveryRepository.begin_snapshot(session)
    from dvizh_backend.services.place_geocoding import ProfileCityGeocoder

    cities = ProfileCityGeocoder.from_settings(
        settings, request.headers.get("referer", str(request.base_url)),
    )
    return EventDiscoveryService(session, settings, cities)

"""Persistence for accounts and sessions."""

from datetime import datetime
from uuid import UUID

from sqlalchemy import delete, exists, or_, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from .models import Account, AuthSession, ConsumedRefresh


class AccountRepository:
    def __init__(self, session: AsyncSession) -> None:
        self.session = session

    async def get(self, account_id: UUID) -> Account | None:
        return await self.session.get(Account, account_id)

    async def find(self, identifier: str) -> Account | None:
        column = Account.email if "@" in identifier else Account.username
        return await self.session.scalar(select(Account).where(column == identifier))

    async def username_exists(self, username: str) -> bool:
        return bool(await self.session.scalar(select(exists().where(Account.username == username))))

    async def create(self, **fields: object) -> Account | None:
        statement = insert(Account).values(**fields).on_conflict_do_nothing().returning(Account)
        return await self.session.scalar(statement)

    async def get_for_update(self, account_id: UUID) -> Account | None:
        # Refresh an identity already loaded by authentication after waiting for the lock.
        statement = (
            select(Account)
            .where(Account.id == account_id)
            .with_for_update(of=Account)
            .execution_options(populate_existing=True)
        )
        return await self.session.scalar(statement)

    async def update(self, account: Account, fields: dict[str, object]) -> None:
        async with self.session.begin_nested():
            for name, value in fields.items():
                setattr(account, name, value)
            await self.session.flush()

    async def flush(self) -> None:
        await self.session.flush()


class SessionRepository:
    def __init__(self, session: AsyncSession) -> None:
        self.session = session

    async def add(self, auth_session: AuthSession) -> None:
        self.session.add(auth_session)
        await self.session.flush()

    async def get(self, session_id: UUID) -> AuthSession | None:
        return await self.session.get(AuthSession, session_id)

    async def lock(self, session_id: UUID) -> AuthSession | None:
        return await self.session.scalar(
            select(AuthSession)
            .where(AuthSession.id == session_id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )

    async def was_consumed(self, session_id: UUID, digest: str) -> bool:
        return await self.session.get(ConsumedRefresh, (session_id, digest)) is not None

    def consume(self, session_id: UUID, digest: str) -> None:
        self.session.add(ConsumedRefresh(session_id=session_id, digest=digest))

    async def remove(self, auth_session: AuthSession) -> None:
        await self.session.delete(auth_session)

    async def list_active(self, account_id: UUID, now: datetime) -> list[AuthSession]:
        return list(await self.session.scalars(
            select(AuthSession)
            .where(
                AuthSession.account_id == account_id,
                or_(AuthSession.expires_at.is_(None), AuthSession.expires_at > now),
            )
            .order_by(AuthSession.refreshed_at.desc(), AuthSession.id)
        ))

    async def revoke_for_account(self, account_id: UUID, session_id: UUID | None = None) -> None:
        statement = delete(AuthSession).where(AuthSession.account_id == account_id)
        if session_id is not None:
            statement = statement.where(AuthSession.id == session_id)
        await self.session.execute(statement)

    async def remove_expired(self, account_id: UUID, now: datetime) -> None:
        await self.session.execute(delete(AuthSession).where(
            AuthSession.account_id == account_id, AuthSession.expires_at <= now,
        ))

"""Issuance, verification and renewal of web and mobile sessions."""

import jwt
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from hashlib import sha256
from hmac import compare_digest
from secrets import token_urlsafe
from typing import Literal
from uuid import UUID, uuid4

from dvizh_auth.config import Settings
from dvizh_auth.models import Account, AuthSession
from dvizh_auth.repository import AccountRepository, SessionRepository

SessionClient = Literal["web", "mobile"]


class InvalidSessionError(Exception):
    pass


@dataclass(frozen=True)
class AccessClaims:
    account_id: UUID
    session_id: UUID | None


@dataclass(frozen=True)
class Tokens:
    access_token: str = field(repr=False)
    refresh_token: str = field(repr=False)
    expires_in: int


class SessionService:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def issue_access_token(self, account_id: UUID, session_id: UUID | None = None) -> str:
        now = datetime.now(UTC)
        claims = {
            "sub": str(account_id),
            "iss": self.settings.jwt_issuer,
            "aud": self.settings.jwt_audience,
            "iat": now,
            "exp": now + timedelta(seconds=self.settings.access_token_ttl_seconds),
        }
        if session_id is not None:
            claims["sid"] = str(session_id)
        return jwt.encode(
            claims,
            self.settings.jwt_secret,
            algorithm=self.settings.jwt_algorithm,
        )

    def verify_access_token(self, token: str) -> UUID:
        return self.access_claims(token).account_id

    def access_claims(self, token: str) -> AccessClaims:
        try:
            payload = jwt.decode(
                token,
                self.settings.jwt_secret,
                algorithms=[self.settings.jwt_algorithm],
                audience=self.settings.jwt_audience,
                issuer=self.settings.jwt_issuer,
                options={"require": ["sub", "exp", "iat", "iss", "aud"]},
            )
            return AccessClaims(
                account_id=UUID(payload["sub"]),
                session_id=UUID(payload["sid"]) if "sid" in payload else None,
            )
        except (jwt.InvalidTokenError, ValueError, TypeError, KeyError):
            raise InvalidSessionError("Invalid session") from None

    async def current_account(
            self, token: str, accounts: AccountRepository, sessions: SessionRepository | None = None,
    ) -> Account:
        claims = self.access_claims(token)
        if claims.session_id is not None:
            auth_session = await sessions.get(claims.session_id) if sessions is not None else None
            if (
                    auth_session is None
                    or auth_session.account_id != claims.account_id
                    or self._expired(auth_session, datetime.now(UTC))
            ):
                raise InvalidSessionError("Invalid session")
        # Legacy access-only cookies continue working until their JWT expires.
        account = await accounts.get(claims.account_id)
        if account is None:
            raise InvalidSessionError("Invalid session")
        return account

    async def start(
            self, account_id: UUID, client: SessionClient, sessions: SessionRepository,
    ) -> Tokens:
        now = datetime.now(UTC)
        await sessions.remove_expired(account_id, now)
        session_id = uuid4()
        tokens = self._issue_tokens(account_id, session_id)
        await sessions.add(AuthSession(
            id=session_id,
            account_id=account_id,
            client=client,
            refresh_digest=self._digest(tokens.refresh_token),
            created_at=now,
            refreshed_at=now,
            expires_at=self._expiration(client, now),
        ))
        return tokens

    async def refresh(
            self, token: str, client: SessionClient, sessions: SessionRepository,
    ) -> Tokens | None:
        auth_session = await self._lock_for_refresh(token, client, sessions)
        if auth_session is None:
            return None
        digest = self._digest(token)
        now = datetime.now(UTC)
        if self._expired(auth_session, now):
            await sessions.remove(auth_session)
            return None
        if not compare_digest(auth_session.refresh_digest, digest):
            if await sessions.was_consumed(auth_session.id, digest):
                # The caller returns 401 without raising, so the revocation is committed.
                await sessions.remove(auth_session)
            return None

        tokens = self._issue_tokens(auth_session.account_id, auth_session.id)
        sessions.consume(auth_session.id, digest)
        auth_session.refresh_digest = self._digest(tokens.refresh_token)
        auth_session.refreshed_at = now
        auth_session.expires_at = self._expiration(client, now)
        return tokens

    async def revoke_refresh(
            self, token: str, client: SessionClient, sessions: SessionRepository,
    ) -> None:
        auth_session = await self._lock_for_refresh(token, client, sessions)
        if auth_session is not None:
            digest = self._digest(token)
            if (
                    compare_digest(auth_session.refresh_digest, digest)
                    or await sessions.was_consumed(auth_session.id, digest)
            ):
                await sessions.remove(auth_session)

    async def revoke_web_access(self, token: str, sessions: SessionRepository) -> None:
        try:
            claims = self.access_claims(token)
        except InvalidSessionError:
            return
        if claims.session_id is None:
            return
        auth_session = await sessions.lock(claims.session_id)
        if (
                auth_session is not None
                and auth_session.client == "web"
                and auth_session.account_id == claims.account_id
        ):
            await sessions.remove(auth_session)

    @staticmethod
    async def _lock_for_refresh(
            token: str, client: SessionClient, sessions: SessionRepository,
    ) -> AuthSession | None:
        session_id, separator, secret = token.partition(".")
        if not separator or len(secret) != 43 or not token.isascii():
            return None
        try:
            identifier = UUID(session_id)
        except ValueError:
            return None
        auth_session = await sessions.lock(identifier)
        return auth_session if auth_session is not None and auth_session.client == client else None

    def _expiration(self, client: SessionClient, now: datetime) -> datetime | None:
        if client == "mobile":
            return None
        return now + timedelta(seconds=self.settings.refresh_token_ttl_seconds)

    @staticmethod
    def _expired(auth_session: AuthSession, now: datetime) -> bool:
        return auth_session.expires_at is not None and auth_session.expires_at <= now

    @staticmethod
    def _digest(token: str) -> str:
        return sha256(token.encode("ascii")).hexdigest()

    def _issue_tokens(self, account_id: UUID, session_id: UUID) -> Tokens:
        return Tokens(
            access_token=self.issue_access_token(account_id, session_id),
            refresh_token=f"{session_id}.{token_urlsafe(32)}",
            expires_in=self.settings.access_token_ttl_seconds,
        )

from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, String, Text, Uuid, func, text
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship

USER_ROLE_ID = UUID("741abca2-761f-5f9c-b35d-8b1efa9ef675")
ADMIN_ROLE_ID = UUID("76524bee-a7f4-51b5-8b58-bb300ee09f3e")


class Base(DeclarativeBase):
    pass


class Role(Base):
    __tablename__ = "roles"
    __table_args__ = (CheckConstraint("name IN ('user', 'admin')", name="ck_roles_name"),)

    id: Mapped[UUID] = mapped_column(Uuid(), primary_key=True)
    name: Mapped[str] = mapped_column(String(20), unique=True, nullable=False)


class Account(Base):
    __tablename__ = "accounts"
    __table_args__ = (
        CheckConstraint("username ~ '^[a-z0-9_]{3,50}$'", name="ck_accounts_username"),
        CheckConstraint("email IS NULL OR email = lower(btrim(email))", name="ck_accounts_email"),
    )

    id: Mapped[UUID] = mapped_column(Uuid(), primary_key=True, default=uuid4)
    username: Mapped[str] = mapped_column(String(50), unique=True, nullable=False)
    email: Mapped[str | None] = mapped_column(String(254), unique=True)
    password_hash: Mapped[str] = mapped_column(Text(), nullable=False)
    role_id: Mapped[UUID] = mapped_column(
        Uuid(),
        ForeignKey("roles.id", ondelete="RESTRICT"),
        nullable=False,
        default=USER_ROLE_ID,
        server_default=text(f"'{USER_ROLE_ID}'"),
    )
    role: Mapped[Role] = relationship(lazy="joined")
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )


class AuthSession(Base):
    __tablename__ = "auth_sessions"
    __table_args__ = (
        CheckConstraint(
            "(client = 'web' AND expires_at IS NOT NULL) OR "
            "(client = 'mobile' AND expires_at IS NULL)",
            name="ck_auth_sessions_client_expiry",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid(), primary_key=True)
    account_id: Mapped[UUID] = mapped_column(
        ForeignKey("accounts.id", ondelete="CASCADE"), index=True,
    )
    client: Mapped[str] = mapped_column(String(10))
    refresh_digest: Mapped[str] = mapped_column(String(64))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    refreshed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class ConsumedRefresh(Base):
    __tablename__ = "consumed_refresh_tokens"

    session_id: Mapped[UUID] = mapped_column(
        ForeignKey("auth_sessions.id", ondelete="CASCADE"), primary_key=True,
    )
    digest: Mapped[str] = mapped_column(String(64), primary_key=True)

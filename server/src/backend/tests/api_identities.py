from uuid import UUID

from fastapi import Request

from dvizh_backend.services.account_gateway import AdminAccount


def acting_as(user_id: UUID | str, username: str | None = None) -> dict[str, str]:
    headers = {"Authorization": f"Bearer test:{user_id}"}
    if username is not None:
        headers["X-Test-Username"] = username
    return headers


async def test_actor(request: Request) -> UUID | None:
    token = request.headers.get("authorization", "")
    if token.startswith("Bearer test:"):
        return UUID(token.removeprefix("Bearer test:"))
    return None


async def fake_account(request: Request) -> AdminAccount | None:
    actor = await test_actor(request)
    if actor is None:
        return None
    return AdminAccount(id=actor, role="user", username=request.headers.get("X-Test-Username"))

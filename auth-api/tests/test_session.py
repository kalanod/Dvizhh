import unittest
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock
from uuid import uuid4

import jwt
from fastapi import HTTPException, Response
from starlette.requests import Request

from dvizh_auth.api.routers.auth import current_account, logout, settings


class SessionTests(unittest.IsolatedAsyncioTestCase):
    async def test_cookie_identity_requires_valid_signature_and_expiry(self):
        account = SimpleNamespace(
            id=uuid4(),
            username="session_user",
            email="session@example.com",
            role=SimpleNamespace(name="user"),
        )
        now = datetime.now(UTC)
        claims = dict(
            sub=str(account.id),
            iss=settings.jwt_issuer,
            aud=settings.jwt_audience,
            iat=now,
            exp=now + timedelta(minutes=5),
        )
        valid = jwt.encode(claims, settings.jwt_secret, algorithm=settings.jwt_algorithm)
        expired = jwt.encode(
            {**claims, "exp": now - timedelta(minutes=1)},
            settings.jwt_secret,
            algorithm=settings.jwt_algorithm,
        )
        forged = jwt.encode(
            claims, "different-secret-with-at-least-32-characters", algorithm=settings.jwt_algorithm
        )
        session = SimpleNamespace(get=AsyncMock(return_value=account))
        for token in ("", expired, forged):
            request = Request(
                {"type": "http", "headers": [(b"cookie", f"dvizh_access={token}".encode())]}
            )
            with self.assertRaises(HTTPException) as error:
                await current_account(request, session, Response())
            self.assertEqual(error.exception.status_code, 401)
        session.get.assert_not_awaited()
        request = Request(
            {"type": "http", "headers": [(b"cookie", f"dvizh_access={valid}".encode())]}
        )
        self.assertEqual((await current_account(request, session, Response())).id, account.id)
        session.get.return_value = None
        with self.assertRaises(HTTPException):
            await current_account(request, session, Response())

    async def test_logout_expires_cookie(self):
        request = Request({
            "type": "http", "path": "/api/auth/logout", "scheme": "https",
            "headers": [(b"x-dvizh-account", b"1")],
        })
        response = await logout(request, SimpleNamespace())
        self.assertEqual(response.status_code, 204)
        cookies = response.headers.getlist("set-cookie")
        self.assertEqual(len(cookies), 2)
        self.assertTrue(all("Max-Age=0" in cookie and "Secure" in cookie for cookie in cookies))


if __name__ == "__main__":
    unittest.main()

import os
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.engine import make_url

from dvizh_auth.config import get_settings
from dvizh_auth.main import app

AUTH = "/api/auth"
WEB_WRITE = {"X-Dvizh-Account": "1", "Origin": "https://testserver"}


@pytest.mark.skipif(not os.getenv("TEST_DATABASE_URL"), reason="Requires disposable PostgreSQL")
def test_web_and_mobile_session_lifecycle(monkeypatch: pytest.MonkeyPatch) -> None:
    url = os.environ["TEST_DATABASE_URL"]
    assert make_url(url).database == "auth_roles_test"
    monkeypatch.setattr(get_settings(), "database_url", url)
    username = f"session_{uuid4().hex}"
    password = "test-password"
    login = {"login": username, "password": password}
    with TestClient(app, base_url="https://testserver") as client:
        registered = client.post(f"{AUTH}/register", json={
            "username": username, "password": password,
        })
        assert registered.status_code == 201
        account_id = registered.json()["id"]
        web = client.post(f"{AUTH}/login", json=login)
        assert web.status_code == 204
        cookies = web.headers.get_list("set-cookie")
        assert all("HttpOnly" in item and "Secure" in item for item in cookies)
        assert any("Max-Age=7776000" in item and "Path=/api/auth" in item for item in cookies)

        assert client.post(f"{AUTH}/refresh").status_code == 403
        client.cookies.delete("dvizh_access")
        assert client.get(f"{AUTH}/me").status_code == 401
        assert client.post(f"{AUTH}/refresh", headers=WEB_WRITE).status_code == 204
        assert client.get(f"{AUTH}/me").json()["id"] == account_id

        response = client.post(f"{AUTH}/mobile/login", json=login)
        assert response.status_code == 200 and not response.headers.get("set-cookie")
        mobile = response.json()
        assert mobile["expires_in"] == 900
        bearer = {"Authorization": f"Bearer {mobile['access_token']}"}
        assert client.get(f"{AUTH}/me", headers=bearer).json()["id"] == account_id
        sessions = client.get(f"{AUTH}/sessions", headers=bearer).json()
        mobile_session = next(item for item in sessions if item["client"] == "mobile")
        web_session = next(item for item in sessions if item["client"] == "web")
        assert mobile_session["current"] and mobile_session["expires_at"] is None
        assert web_session["expires_at"] and not web_session["current"]

        refresh = {"refresh_token": mobile["refresh_token"]}
        assert client.post(
            f"{AUTH}/mobile/refresh", json={"refresh_token": client.cookies["dvizh_refresh"]},
        ).status_code == 401
        rotated = client.post(f"{AUTH}/mobile/refresh", json=refresh)
        assert rotated.status_code == 200
        assert rotated.json()["refresh_token"] != mobile["refresh_token"]
        assert client.post(f"{AUTH}/mobile/refresh", json=refresh).status_code == 401
        assert client.get(f"{AUTH}/me", headers=bearer).status_code == 401
        assert client.get(f"{AUTH}/me").status_code == 200

        mobile = client.post(f"{AUTH}/mobile/login", json=login).json()
        bearer = {"Authorization": f"Bearer {mobile['access_token']}"}
        sessions = client.get(f"{AUTH}/sessions").json()
        mobile_id = next(item["id"] for item in sessions if item["client"] == "mobile")
        assert client.delete(f"{AUTH}/sessions/{mobile_id}", headers=WEB_WRITE).status_code == 204
        assert client.get(f"{AUTH}/me", headers=bearer).status_code == 401
        assert client.get(f"{AUTH}/me").status_code == 200

        mobile = client.post(f"{AUTH}/mobile/login", json=login).json()
        bearer = {"Authorization": f"Bearer {mobile['access_token']}"}
        assert client.post(f"{AUTH}/logout", headers=WEB_WRITE).status_code == 204
        assert client.get(f"{AUTH}/me", headers=bearer).status_code == 200
        assert client.post(f"{AUTH}/mobile/logout", json={
            "refresh_token": mobile["refresh_token"],
        }).status_code == 204
        assert client.get(f"{AUTH}/me", headers=bearer).status_code == 401

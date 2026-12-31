from functools import lru_cache
from pathlib import Path
from secrets import token_urlsafe
from typing import Literal

from pydantic import Field, HttpUrl, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "Dvizh API"
    database_url: str = "postgresql+asyncpg://dvizh:change-me@localhost:5432/dvizh"
    # Если False, приложение стартует и без БД — удобно, чтобы локально открыть Swagger.
    require_database: bool = False
    vector_database_url: str = "postgresql+asyncpg://dvizh:change-me@localhost:5433/dvizh_vectors"
    s3_endpoint: str = "localhost:8333"
    s3_credentials_dir: Path | None = None
    s3_access_key: str = ""
    s3_secret_key: str = Field("", repr=False)
    s3_bucket: str = "media"
    s3_secure: bool = False
    s3_timeout_seconds: float = Field(10, gt=0, le=120)
    media_max_mib: int = Field(10, ge=1, le=128)
    media_max_pixels: int = Field(25_000_000, ge=1, le=100_000_000)
    recommendation_url: str = "http://recommendation-service:8001"
    discovery_token_secret: str = Field(default_factory=lambda: token_urlsafe(48), min_length=32)
    discovery_token_ttl_seconds: int = Field(default=600, ge=60, le=3600)

    @field_validator("discovery_token_secret", mode="before")
    @classmethod
    def discovery_default_when_blank(cls, value):
        return token_urlsafe(48) if isinstance(value, str) and not value.strip() else value

    app_updates_url: HttpUrl | Literal[""] = ""
    auth_url: str = "http://auth-api:8003"
    yandex_maps_api_key: str = ""
    yandex_suggest_api_key: str = ""
    yandex_geocoder_api_key: str = ""
    yandex_search_api_key: str = ""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")


@lru_cache
def get_settings() -> Settings:
    return Settings()

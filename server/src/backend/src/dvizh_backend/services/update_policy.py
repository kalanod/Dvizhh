"""Cache the published Android beta minimum outside the HTTP request path."""

import asyncio
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Literal

import httpx
from pydantic import BaseModel, Field

logger = logging.getLogger(__name__)


class _Release(BaseModel):
    platform: Literal["android"]
    channel: Literal["beta"]
    minimum_build: int = Field(strict=True, gt=0)
    latest_build: int = Field(strict=True, gt=0, le=2_100_000_000)


class UpdatePolicy:
    def __init__(self) -> None:
        self.minimum_build = 0

    async def refresh(self, client: httpx.AsyncClient) -> None:
        try:
            response = await client.get("/updates/v1/check")
            if response.status_code == 204:
                self.minimum_build = 0
                return
            response.raise_for_status()
            release = _Release.model_validate_json(response.content)
            if response.status_code != 200 or release.minimum_build > release.latest_build:
                raise ValueError("Invalid release")
        except (httpx.HTTPError, ValueError):
            logger.warning("Update policy refresh failed, keeping previous minimum")
            return
        self.minimum_build = release.minimum_build

    async def _poll(self, url: str) -> None:
        async with httpx.AsyncClient(base_url=url, timeout=3, trust_env=False) as client:
            while True:
                await self.refresh(client)
                await asyncio.sleep(30)

    @asynccontextmanager
    async def monitor(self, url: str) -> AsyncIterator[None]:
        self.minimum_build = 0
        if not url:
            yield
            return
        async with asyncio.TaskGroup() as group:
            task = group.create_task(self._poll(url))
            try:
                yield
            finally:
                task.cancel()

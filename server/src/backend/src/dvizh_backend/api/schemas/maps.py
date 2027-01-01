from typing import Literal

from pydantic import BaseModel, Field


class MapClientError(BaseModel):
    stage: Literal["script_load", "sdk_missing", "sdk_ready", "map_init", "marker_update"]
    message: str | None = Field(default=None, max_length=2000)
    online: bool | None = None


class PlaceSuggestion(BaseModel):
    title: str
    subtitle: str
    uri: str
    kind: Literal["geo", "biz"]
    city: str | None
    address: str


class GeocodedPlace(BaseModel):
    country: str | None = None
    name: str | None = None
    address_line: str | None
    city: str | None
    latitude: str
    longitude: str

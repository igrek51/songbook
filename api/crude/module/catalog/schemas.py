from datetime import datetime
from typing import Any

from pydantic import BaseModel, Field


class ArtistSchema(BaseModel):
    id: str
    legacy_id: int | None = None
    name: str


class SongVersionSchema(BaseModel):
    id: str
    legacy_id: int | None = None
    version_number: int
    is_default: bool
    language: str | None = None
    content: str
    metadata: dict[str, Any] = Field(default_factory=dict)
    created_at: datetime
    updated_at: datetime


class SongSchema(BaseModel):
    id: str
    legacy_id: int | None = None
    title: str
    artists: list[ArtistSchema] = Field(default_factory=list)
    rank: float | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)
    created_at: datetime
    updated_at: datetime
    default_version_id: str | None = None
    versions: list[SongVersionSchema] = Field(default_factory=list)


class ManifestSchema(BaseModel):
    catalog_version: int
    schema_version: int
    revision: int
    song_count: int
    version_count: int
    artist_count: int
    updated_at: datetime | None = None


class SongListSchema(BaseModel):
    catalog_version: int
    revision: int
    has_more: bool
    next_cursor: str | None = None
    songs: list[SongSchema] = Field(default_factory=list)


class ArtistListSchema(BaseModel):
    has_more: bool
    next_cursor: str | None = None
    artists: list[ArtistSchema] = Field(default_factory=list)


class CatalogEventSchema(BaseModel):
    revision: int
    type: str
    changed_at: datetime
    data: dict[str, Any] = Field(default_factory=dict)


class ChangesSchema(BaseModel):
    since_revision: int
    next_revision: int
    has_more: bool
    next_cursor: str | None = None
    catalog_version: int
    server_time: datetime
    events: list[CatalogEventSchema] = Field(default_factory=list)


class LanguageFacetSchema(BaseModel):
    code: str
    count: int


class ArtistFacetSchema(BaseModel):
    id: str
    name: str
    count: int


class TagFacetSchema(BaseModel):
    name: str
    count: int


class FacetsSchema(BaseModel):
    languages: list[LanguageFacetSchema] = Field(default_factory=list)
    artists: list[ArtistFacetSchema] = Field(default_factory=list)
    tags: list[TagFacetSchema] = Field(default_factory=list)

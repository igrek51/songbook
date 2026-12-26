from datetime import datetime
from typing import Any

from pydantic import BaseModel, Field


class ProposalCreate(BaseModel):
    title: str = Field(min_length=1, max_length=512)
    artist: str | None = Field(None, max_length=512)
    content: str = Field(default='', max_length=256 * 1024)
    language: str | None = Field(None, max_length=8)
    metadata: dict[str, Any] = Field(default_factory=dict)
    original_song_id: str | None = None
    app_version: str | None = Field(None, max_length=128)


class ProposalSchema(BaseModel):
    id: str
    title: str
    artist: str | None = None
    content: str
    language: str | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)
    status: str
    reviewer_note: str | None = None
    original_song_id: str | None = None
    submitted_at: datetime
    updated_at: datetime


class ProposalListSchema(BaseModel):
    proposals: list[ProposalSchema] = Field(default_factory=list)
    has_more: bool = False
    next_cursor: str | None = None


class SongRequestCreate(BaseModel):
    title: str = Field(min_length=1, max_length=512)
    artist: str = Field(min_length=1, max_length=512)


class SongRequestSchema(BaseModel):
    id: str
    title: str
    artist: str
    status: str
    request_count: int
    requested_at: datetime
    last_requested_at: datetime


class SongRequestListSchema(BaseModel):
    requests: list[SongRequestSchema] = Field(default_factory=list)
    has_more: bool = False
    next_cursor: str | None = None

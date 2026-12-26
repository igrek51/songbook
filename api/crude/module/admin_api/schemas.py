from datetime import datetime
from typing import Any

from pydantic import BaseModel, Field

from crude.module.feedback.schemas import FeedbackMessageSchema


class AdminTokenSchema(BaseModel):
    id: str
    name: str
    scopes: list[str] = Field(default_factory=list)
    created_at: datetime
    last_used_at: datetime | None = None
    expires_at: datetime | None = None


def token_to_schema(token) -> AdminTokenSchema:
    return AdminTokenSchema(
        id=str(token.id),
        name=token.name,
        scopes=token.scopes or [],
        created_at=token.created_at,
        last_used_at=token.last_used_at,
        expires_at=token.expires_at,
    )


class AdminSongVersionInput(BaseModel):
    id: str | None = None
    version_number: int | None = Field(None, ge=1)
    is_default: bool = False
    language: str | None = Field(None, max_length=8)
    content: str = Field(default='', max_length=256 * 1024)
    metadata: dict[str, Any] = Field(default_factory=dict)


class AdminSongCreate(BaseModel):
    title: str = Field(min_length=1, max_length=512)
    artist_ids: list[str] = Field(default_factory=list)
    rank: float | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)
    versions: list[AdminSongVersionInput] = Field(min_length=1)
    change_note: str | None = Field(None, max_length=1000)
    fulfill_request_id: str | None = None


class AdminSongUpdate(BaseModel):
    title: str | None = Field(None, min_length=1, max_length=512)
    artist_ids: list[str] | None = None
    rank: float | None = None
    metadata: dict[str, Any] | None = None
    versions: list[AdminSongVersionInput] | None = None
    change_note: str | None = Field(None, max_length=1000)


class SongUpdateHistorySchema(BaseModel):
    id: str
    song_id: str
    action: str
    catalog_revision: int | None = None
    admin_token_name: str | None = None
    change_note: str = ''
    before_snapshot: dict[str, Any] | None = None
    after_snapshot: dict[str, Any] = Field(default_factory=dict)
    created_at: datetime


class SongUpdateHistoryListSchema(BaseModel):
    entries: list[SongUpdateHistorySchema] = Field(default_factory=list)


class AdminSongRevertInput(BaseModel):
    target: str = Field(default='before', pattern='^(before|after)$')
    change_note: str | None = Field(None, max_length=1000)


class AdminArtistInput(BaseModel):
    name: str = Field(min_length=1, max_length=512)


class AdminProposalSchema(BaseModel):
    id: str
    title: str
    artist: str | None = None
    content: str
    language: str | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)
    status: str
    reviewer_note: str | None = None
    source: str
    submitted_by: str | None = None
    submitted_at: datetime
    updated_at: datetime
    reviewed_at: datetime | None = None
    original_song_id: str | None = None


class AdminProposalListSchema(BaseModel):
    proposals: list[AdminProposalSchema] = Field(default_factory=list)
    has_more: bool = False
    next_cursor: str | None = None


class AdminProposalUpdate(BaseModel):
    title: str | None = Field(None, min_length=1, max_length=512)
    artist: str | None = Field(None, max_length=512)
    content: str | None = Field(None, max_length=256 * 1024)
    language: str | None = Field(None, max_length=8)
    metadata: dict[str, Any] | None = None
    reviewer_note: str | None = Field(None, max_length=2000)
    original_song_id: str | None = None


class AdminProposalApprove(BaseModel):
    title: str | None = Field(None, min_length=1, max_length=512)
    artist: str | None = Field(None, max_length=512)
    artist_ids: list[str] | None = None
    content: str | None = Field(None, max_length=256 * 1024)
    language: str | None = Field(None, max_length=8)
    rank: float | None = None
    metadata: dict[str, Any] | None = None
    reviewer_note: str | None = Field(None, max_length=2000)
    target_song_id: str | None = None
    version_mode: str = Field(default='new_version', pattern='^(new_version|replace_default)$')


class AdminProposalReject(BaseModel):
    reviewer_note: str | None = Field(None, max_length=2000)


class AdminSongRequestUpdate(BaseModel):
    status: str = Field(pattern='^(open|fulfilled|dismissed)$')


class AdminFeedbackThreadSummarySchema(BaseModel):
    id: str
    account_id: str
    subject: str | None = None
    category: str | None = None
    status: str
    last_message_at: datetime
    unread_count: int = 0
    last_message_preview: str = ''
    metadata: dict[str, Any] = Field(default_factory=dict)


class AdminFeedbackThreadListSchema(BaseModel):
    threads: list[AdminFeedbackThreadSummarySchema] = Field(default_factory=list)
    next_cursor: str | None = None
    has_more: bool = False
    unread_total: int = 0


class AdminFeedbackThreadSchema(BaseModel):
    id: str
    account_id: str
    subject: str | None = None
    category: str | None = None
    status: str
    metadata: dict[str, Any] = Field(default_factory=dict)
    created_at: datetime
    updated_at: datetime
    messages: list[FeedbackMessageSchema] = Field(default_factory=list)


class AdminFeedbackReply(BaseModel):
    body: str = Field(min_length=1, max_length=64 * 1024)

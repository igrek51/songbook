from datetime import datetime
from typing import Any

from pydantic import BaseModel, Field


class FeedbackThreadCreate(BaseModel):
    subject: str | None = Field(None, max_length=256)
    message: str = Field(min_length=1, max_length=64 * 1024)
    category: str | None = Field(None, max_length=128)
    metadata: dict[str, Any] = Field(default_factory=dict)


class FeedbackMessageCreate(BaseModel):
    body: str = Field(min_length=1, max_length=64 * 1024)


class FeedbackMessageSchema(BaseModel):
    id: str
    author_type: str
    author_name: str | None = None
    body: str
    created_at: datetime
    read_at: datetime | None = None


class FeedbackThreadCreatedSchema(BaseModel):
    id: str
    status: str
    created_at: datetime
    unread_count: int = 0


class FeedbackThreadSummarySchema(BaseModel):
    id: str
    subject: str | None = None
    status: str
    last_message_at: datetime
    unread_count: int = 0
    last_message_preview: str = ''


class FeedbackThreadListSchema(BaseModel):
    threads: list[FeedbackThreadSummarySchema] = Field(default_factory=list)
    next_cursor: str | None = None
    has_more: bool = False
    unread_total: int = 0


class FeedbackThreadSchema(BaseModel):
    id: str
    subject: str | None = None
    category: str | None = None
    status: str
    created_at: datetime
    updated_at: datetime
    unread_count: int = 0
    messages: list[FeedbackMessageSchema] = Field(default_factory=list)


class FeedbackReadSchema(BaseModel):
    updated: int

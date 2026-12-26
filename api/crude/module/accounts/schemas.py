from datetime import datetime

from pydantic import BaseModel, Field


class AccountSchema(BaseModel):
    id: str
    display_name: str | None = None
    created_at: datetime
    last_seen_at: datetime
    proposal_count: int = 0
    share_count: int = 0
    unread_feedback_count: int = 0


class AccountUpdate(BaseModel):
    display_name: str | None = Field(None, max_length=256)

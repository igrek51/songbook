from typing import Any

from pydantic import BaseModel, Field


class CastSessionJoin(BaseModel):
    member_name: str


class CastSessionJoined(BaseModel):
    short_id: str
    public_member_id: str
    member_name: str
    rejoined: bool = False


class CastMember(BaseModel):
    public_member_id: str
    name: str
    type: str  # models.CastMemberType: owner | guest


class CastSong(BaseModel):
    id: str
    chosen_by: str
    title: str
    artist: str | None = None
    content: str
    chords_notation_id: int
    metadata: dict[str, Any] = Field(default_factory=dict)


class CastScroll(BaseModel):
    view_start: float
    view_end: float
    visible_text: str | None
    # Cast Scroll Control mode: 0 = None, 1 = share scroll, 2 = slides 1, 3 = slides 2, 4 = slides 4, 5 = slides 8
    mode: int | None
    scroll_fraction: float | None = Field(default=None, ge=0.0, le=1.0)


class CastTranspose(BaseModel):
    transposed_by: int


class CastChatMessage(BaseModel):
    timestamp: int  # in seconds
    author: str
    text: str


class CastPlaylistSong(BaseModel):
    id: str
    title: str
    artist: str | None = None
    content: str
    chords_notation_id: int
    metadata: dict[str, Any] = Field(default_factory=dict)


class CastPlaylist(BaseModel):
    name: str = 'Playlist'
    playlist_short_id: str | None = None
    current_index: int = 0
    songs: list[CastPlaylistSong] = Field(default_factory=list)


class CastPlaylistSelected(BaseModel):
    name: str | None = None
    songs: list[CastPlaylistSong] = Field(default_factory=list)
    playlist_short_id: str | None = None


class CastPlaylistSelect(BaseModel):
    index: int | None = None
    song_id: str | None = None


class CastSession(BaseModel):
    short_id: str
    create_timestamp: int  # in seconds
    update_timestamp: int  # in seconds
    ttl: int  # in seconds
    members: list[CastMember]
    song: CastSong | None
    playlist: CastPlaylist | None = None
    scroll: CastScroll | None
    chat_messages: list[CastChatMessage]
    song_transposition: int | None = None


class CastSongSelected(BaseModel):
    id: str
    title: str
    artist: str | None = None
    content: str
    chords_notation_id: int
    song_transposition: int | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)


class CastChatMessageSent(BaseModel):
    text: str

from pydantic import BaseModel


class SongSelectedEvent(BaseModel):
    id: str
    title: str
    artist: str | None
    chords_notation_id: int
    chosen_by: str
    song_transposition: int | None


class SongDeselectedEvent(BaseModel):
    pass


class SongScrolledEvent(BaseModel):
    view_start: float
    view_end: float
    visible_text: str | None
    mode: int | None
    scroll_fraction: float | None = None


class SongTransposedEvent(BaseModel):
    transposed_by: int


class ChatMessageReceivedEvent(BaseModel):
    timestamp: int  # in seconds
    author: str
    text: str


class CastMembersUpdatedEvent(BaseModel):
    pass


class PlaylistSelectedEvent(BaseModel):
    session: str
    timestamp: int  # in seconds
    playlist_short_id: str | None = None
    current_index: int = 0


class PlaylistPositionChangedEvent(BaseModel):
    playlist_short_id: str | None = None
    current_index: int
    song_id: str


class PlaylistClearedEvent(BaseModel):
    session: str
    timestamp: int  # in seconds

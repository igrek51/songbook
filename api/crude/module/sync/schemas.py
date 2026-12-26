from pydantic import BaseModel


class EditorSessionCreate(BaseModel):
    device_id: str


class EditorSessionCreated(BaseModel):
    id: str
    create_timestamp: int  # in seconds
    update_timestamp: int  # in seconds


class EditorSong(BaseModel):
    id: str
    update_timestamp: int  # in seconds
    title: str
    artist: str | None = None
    content: str
    chords_notation_id: int


class EditorSession(BaseModel):
    id: str
    create_timestamp: int  # in seconds
    update_timestamp: int  # in seconds
    current_hash: str
    songs: list[EditorSong]


class EditorSessionPush(BaseModel):
    songs: list[EditorSong]


class EditorSongCreate(BaseModel):
    title: str
    artist: str | None = None
    content: str
    chords_notation_id: int


class EditorSongUpdate(BaseModel):
    title: str | None = None
    artist: str | None = None
    content: str | None = None
    chords_notation_id: int | None = None


class EditorTrashSong(BaseModel):
    song_id: str
    delete_timestamp: int  # in seconds


class EditorSongHeader(BaseModel):
    song_id: str
    song_hash: str
    update_timestamp: int  # in seconds


class EditorSyncHeader(BaseModel):
    session_id: str
    create_timestamp: int  # in seconds
    update_timestamp: int  # in seconds
    session_hash: str
    song_headers: list[EditorSongHeader]
    deleted_songs: list[EditorTrashSong]

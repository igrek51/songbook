from crude.module.sync import schemas
from crude.module.sync import models
from crude.module.sync.hasher import hash_editor_song_model
from crude.utils.time import datetime_to_timestamp


def session_to_schema(model: models.EditorSession) -> schemas.EditorSession:
    song_models = model.songs.all().order_by('title', '-update_time')
    return schemas.EditorSession(
        id=model.id,
        create_timestamp=datetime_to_timestamp(model.create_time),
        update_timestamp=datetime_to_timestamp(model.update_time),
        current_hash=model.current_hash,
        songs=songs_to_schema(song_models),
    )


def song_to_schema(model: models.EditorSong) -> schemas.EditorSong:
    return schemas.EditorSong(
        id=model.id,
        update_timestamp=datetime_to_timestamp(model.update_time),
        title=model.title,
        artist=model.artist,
        content=model.content,
        chords_notation_id=model.chords_notation_id,
    )


def songs_to_schema(models: list[models.EditorSong]) -> list[schemas.EditorSong]:
    return [song_to_schema(model) for model in models]


def trash_song_to_schema(model: models.EditorTrashSong) -> schemas.EditorTrashSong:
    return schemas.EditorTrashSong(
        song_id=model.id,
        delete_timestamp=datetime_to_timestamp(model.delete_time),
    )


def song_to_header_schema(model: models.EditorSong) -> schemas.EditorSongHeader:
    song_hash = hash_editor_song_model(model)
    return schemas.EditorSongHeader(
        song_id=model.id,
        song_hash=song_hash,
        update_timestamp=datetime_to_timestamp(model.update_time),
    )


def session_to_sync_header(session_model: models.EditorSession) -> schemas.EditorSyncHeader:
    song_models: list[models.EditorSong] = session_model.songs.all().order_by('title', '-update_time')
    trash_models: list[models.EditorTrashSong] = session_model.trash.all().order_by('-delete_time')
    return schemas.EditorSyncHeader(
        session_id=session_model.id,
        create_timestamp=datetime_to_timestamp(session_model.create_time),
        update_timestamp=datetime_to_timestamp(session_model.update_time),
        session_hash=session_model.current_hash,
        song_headers=[song_to_header_schema(model) for model in song_models],
        deleted_songs=[trash_song_to_schema(model) for model in trash_models],
    )
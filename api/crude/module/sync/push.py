from typing import Callable

from django.db import IntegrityError, transaction
from nuclear.sublog import log
from pydantic import BaseModel

from crude.module.sync import schemas, models
from crude.module.sync.converters import session_to_schema
from crude.module.sync.database import get_session, get_song, record_trash_song, rehash_session
from crude.module.sync.hasher import hash_editor_song_model
from crude.server.errors import AlreadyExists
from crude.utils.time import timestamp_to_datetime


def push_songs_to_remote(session_id: str, payload: schemas.EditorSessionPush) -> models.EditorSession:
    with transaction.atomic():
        session_model = get_session(session_id)
        local_songs: list[schemas.EditorSong] = payload.songs
        remote_session: schemas.EditorSession = session_to_schema(session_model)
        remote_songs: list[schemas.EditorSong] = remote_session.songs

        split: SetSplit = _split_sets(local_songs, remote_songs, lambda e: e.id)

        changed = 0
        for song in split.common:  # Apply local version over remote
            if _push_update_song(session_id, song):
                changed += 1

        for song in split.local_only:  # Create new songs
            _push_create_song(session_model, song)

        for song in split.remote_only:  # Delete absent songs
            _push_delete_song(session_model, song.id)

        if changed or split.local_only or split.remote_only:
            session_model = get_session(session_id)
            rehash_session(session_model)

        result = get_session(session_id)

    log.info('Editor Songs pushed',
             updated=changed, added=len(split.local_only), deleted=len(split.remote_only), session_id=session_model.id)
    return result


class SetSplit(BaseModel):
    common: list[schemas.EditorSong] = []
    local_only: list[schemas.EditorSong] = []
    remote_only: list[schemas.EditorSong] = []


def _split_sets(
    locals: list[schemas.EditorSong],
    remotes: list[schemas.EditorSong],
    id_extractor: Callable[[schemas.EditorSong], str],
) -> SetSplit:
    split = SetSplit()

    local_ids: set = set(id_extractor(element) for element in locals)
    remote_ids: set = set(id_extractor(element) for element in remotes)

    for element in locals:
        if id_extractor(element) in remote_ids:
            split.common.append(element)
        else:
            split.local_only.append(element)
    for element in remotes:
        if id_extractor(element) not in local_ids:
            split.remote_only.append(element)

    return split


def _push_update_song(session_id: str, input: schemas.EditorSong) -> bool:
    song_model = get_song(input.id, session_id)
    changed = False

    if song_model.title != input.title:
        song_model.title = input.title
        changed = True
    if not input.artist:
        input.artist = ''
    if song_model.artist != input.artist:
        song_model.artist = input.artist
        changed = True
    if song_model.content != input.content:
        song_model.content = input.content
        changed = True
    if song_model.chords_notation_id != input.chords_notation_id:
        song_model.chords_notation_id = input.chords_notation_id
        changed = True

    if changed:
        song_model.update_time = timestamp_to_datetime(input.update_timestamp)
        song_model.current_hash = hash_editor_song_model(song_model)
        song_model.save()
    return changed


def _push_create_song(session: models.EditorSession, dto: schemas.EditorSong) -> models.EditorSong:
    song_model = models.EditorSong(
        id=dto.id,
        session=session,
        update_time=timestamp_to_datetime(dto.update_timestamp),
        title=dto.title,
        artist=dto.artist or '',
        content=dto.content,
        chords_notation_id=dto.chords_notation_id,
    )
    song_model.current_hash = hash_editor_song_model(song_model)
    try:
        song_model.save(force_insert=True)
    except IntegrityError:
        raise AlreadyExists(f'Editor Song with id "{dto.id}" already exists')
    return song_model


def _push_delete_song(session: models.EditorSession, id: str):
    song_model = get_song(id, session.id)
    record_trash_song(session, song_model)
    song_model.delete()

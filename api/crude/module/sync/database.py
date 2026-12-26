from django.db import IntegrityError, transaction
from nuclear.sublog import log

from crude.module.sync import schemas, models
from crude.module.sync.hasher import hash_editor_session_model, hash_editor_song_model, short_hash
from crude.server.errors import AlreadyExists, EntityNotFound, ValidationError
from crude.utils.datamodel import datamodel_to_dict
from crude.utils.time import now
from crude.module.metrics import metric_editor_session_created

EDITOR_SESSION_TTL: int = 24 * 3600  # in seconds


def create_or_sustain_session(id: str, client_ip: str | None) -> models.EditorSession:
    try:
        session_model = get_session(id)
    except EntityNotFound:
        session_model = create_session(id, client_ip)
        metric_editor_session_created.inc()
    session_model.update_time = now()
    session_model.save()
    return session_model


def sustain_session(session_model: models.EditorSession):
    session_model.update_time = now()
    session_model.save()
    return session_model


def create_session(session_id: str, client_ip: str | None) -> models.EditorSession:
    if not session_id:
        raise ValidationError('session_id must be not empty')
    if len(session_id) < 32:
        raise ValidationError('session_id must be at least 32 characters long')

    session_hash = hash_editor_session_model(session_id, [])
    session_model = models.EditorSession(
        id=session_id,
        create_time=now(),
        update_time=now(),
        current_hash=session_hash,
        ttl=EDITOR_SESSION_TTL,
    )
    session_model.save()

    log.info('Editor Session created', session_id=session_model.id, hash=short_hash(session_hash), client_ip=client_ip)
    return session_model


def get_session(id: str) -> models.EditorSession:
    try:
        return models.EditorSession.objects.get(id=id)
    except models.EditorSession.DoesNotExist:
        raise EntityNotFound(f'Editor Session with id "{id}" was not found')


def get_song(id: str, session_id: str) -> models.EditorSong:
    try:
        return models.EditorSong.objects.get(id=id, session_id=session_id)
    except models.EditorSong.DoesNotExist:
        raise EntityNotFound(f'Editor Song with id "{id}" was not found')


def get_trash_song(song_id: str, session_id: str) -> models.EditorTrashSong | None:
    try:
        return models.EditorTrashSong.objects.get(id=song_id, session_id=session_id)
    except models.EditorTrashSong.DoesNotExist:
        return None


def create_new_song(session: models.EditorSession, dto: schemas.EditorSongCreate) -> models.EditorSong:
    song_model = models.EditorSong(
        session=session,
        update_time=now(),
        title=dto.title,
        artist=dto.artist or '',
        content=dto.content,
        chords_notation_id=dto.chords_notation_id,
    )
    song_model.current_hash = hash_editor_song_model(song_model)
    song_model.save()
    rehash_session(session)
    log.info('Editor Song created', song_id=song_model.id, title=song_model.title, artist=song_model.artist)
    return song_model


def update_song_fields(session_id: str, song_id: str, input: schemas.EditorSongUpdate) -> models.EditorSong:
    with transaction.atomic():
        session = get_session(session_id)
        get_song(song_id, session_id)
        updates_dict = datamodel_to_dict(input)
        models.EditorSong.objects.filter(id=song_id, session_id=session_id).update(**updates_dict)
        song_model = get_song(song_id, session_id)
        song_model.update_time = now()
        song_model.current_hash = hash_editor_song_model(song_model)
        song_model.save()
        rehash_session(session)
    log.info('Editor Song updated', song_id=song_id, title=input.title, artist=input.artist)
    return song_model


def record_trash_song(session: models.EditorSession, song_model: models.EditorSong) -> models.EditorTrashSong:
    trash_model = get_trash_song(song_model.id, session.id)
    if trash_model is not None:
        log.warn('Trash song already exists', song_id=song_model.id)
        trash_model.delete_time = now()
        trash_model.title = song_model.title
        trash_model.artist = song_model.artist
        trash_model.save()
        return trash_model

    trash_model = models.EditorTrashSong(
        id=song_model.id,
        session=session,
        delete_time=now(),
        title=song_model.title,
        artist=song_model.artist,
    )
    try:
        trash_model.save(force_insert=True)
    except IntegrityError:
        raise AlreadyExists(f'Editor Trash Song with id "{song_model.id}" already exists')
    return trash_model


def delete_song(session_id: str, id: str):
    with transaction.atomic():
        session = get_session(session_id)
        song_model: models.EditorSong = get_song(id, session_id)
        title = song_model.title
        artist = song_model.artist

        record_trash_song(session, song_model)
        song_model.delete()
        rehash_session(session)
    log.info('Editor Song deleted', song_id=id, title=title, artist=artist)


def rehash_session(session: models.EditorSession):
    songs = [m for m in session.songs.all()]
    session_hash = hash_editor_session_model(session.id, songs)
    if session_hash == session.current_hash:
        return
    session.current_hash = session_hash
    session.update_time = now()
    session.save()

    log.debug('Editor Session rehashed', session_id=session.id, hash=short_hash(session_hash))
    return session_hash


def delete_editor_session(id: str):
    session_model = get_session(id)
    session_model.delete()
    log.info('Editor Session deleted', session_id=id)

from fastapi import FastAPI, Request

from crude.module.metrics import metric_editor_session_synced
from crude.module.sync import schemas
from crude.module.sync.converters import session_to_schema, session_to_sync_header, song_to_schema
from crude.module.sync.database import (
    create_new_song,
    create_or_sustain_session,
    delete_song,
    get_session,
    get_song,
    sustain_session,
    update_song_fields,
)
from crude.module.sync.push import push_songs_to_remote
from crude.utils.ip import get_client_ip
from crude.utils.time import datetime_to_timestamp

EDITOR_PREFIXES = ('/api/editor', '/api/v2/editor')


def setup_sync_endpoints(app: FastAPI):
    for prefix in EDITOR_PREFIXES:
        _setup_sync_routes(app, prefix)


def _setup_sync_routes(app: FastAPI, prefix: str):

    @app.post(f'{prefix}/session')
    def _create_editor_session(payload: schemas.EditorSessionCreate, request: Request) -> schemas.EditorSessionCreated:
        session_model = create_or_sustain_session(payload.device_id, get_client_ip(request))
        return schemas.EditorSessionCreated(
            id=session_model.id,
            create_timestamp=datetime_to_timestamp(session_model.create_time),
            update_timestamp=datetime_to_timestamp(session_model.update_time),
        )

    @app.get(f'{prefix}/session/{{session_id}}')
    def _pull_all_songs_from_session(session_id: str) -> schemas.EditorSession:
        session_model = get_session(session_id)
        sustain_session(session_model)
        metric_editor_session_synced.inc()
        return session_to_schema(session_model)

    @app.get(f'{prefix}/session/{{session_id}}/header')
    def _pull_sync_header(session_id: str) -> schemas.EditorSyncHeader:
        session_model = get_session(session_id)
        sustain_session(session_model)
        metric_editor_session_synced.inc()
        return session_to_sync_header(session_model)

    # Deprecated
    @app.post(f'{prefix}/session/{{session_id}}')
    def _push_songs_to_remote(session_id: str, payload: schemas.EditorSessionPush) -> schemas.EditorSession:
        session_model = push_songs_to_remote(session_id, payload)
        return session_to_schema(session_model)

    @app.post(f'{prefix}/session/{{session_id}}/push')
    def _push_songs_to_remote_v2(session_id: str, payload: schemas.EditorSessionPush):
        push_songs_to_remote(session_id, payload)

    @app.post(f'{prefix}/session/{{session_id}}/song')
    def _create_editor_song(session_id: str, payload: schemas.EditorSongCreate) -> schemas.EditorSong:
        session_model = get_session(session_id)
        song_model = create_new_song(session_model, payload)
        return song_to_schema(song_model)

    @app.put(f'{prefix}/session/{{session_id}}/song/{{song_id}}')
    def _update_editor_song(session_id: str, song_id: str, payload: schemas.EditorSongUpdate) -> schemas.EditorSong:
        song_model = update_song_fields(session_id, song_id, payload)
        return song_to_schema(song_model)

    @app.get(f'{prefix}/session/{{session_id}}/song/{{song_id}}')
    def _get_editor_song(session_id: str, song_id: str) -> schemas.EditorSong:
        get_session(session_id)
        song_model = get_song(song_id, session_id)
        return song_to_schema(song_model)

    @app.delete(f'{prefix}/session/{{session_id}}/song/{{song_id}}', status_code=204)
    def _delete_editor_song(session_id: str, song_id: str):
        delete_song(session_id, song_id)

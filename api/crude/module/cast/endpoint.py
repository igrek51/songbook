import re

from fastapi import FastAPI, Request
from fastapi.responses import RedirectResponse

from crude.module.cast import schemas
from crude.module.cast.cast_streamer_endpoint import setup_websocket_endpoint
from crude.module.cast.converters import (
    session_to_schema,
    session_to_scroll_schema,
    session_to_song_schema,
)
from crude.module.cast.database import (
    clear_playlist,
    create_chat_message,
    create_or_rejoin_session,
    deselect_cast_song,
    drop_from_session,
    ensure_a_member,
    ensure_a_owner,
    get_playlist,
    get_session_by_short_id,
    join_session,
    move_playlist_item,
    promote_member,
    rejoin_session,
    scroll_cast_song,
    select_cast_song,
    select_playlist_item,
    set_playlist,
    transpose_cast_song,
)
from crude.module.metrics import metric_cast_session_data_retrieved
from crude.server.errors import EntityNotFound, UnauthorizedError
from crude.utils.ip import get_client_ip

AUTH_HEADER = 'X-Songbook-Device-Id'
CAST_PREFIXES = ('/api/cast', '/api/v2/cast')
CAST_SHORT_ID_PATTERN = re.compile(r'^[A-Za-z0-9]{4,16}$')


def setup_cast_endpoints(app: FastAPI):
    for prefix in CAST_PREFIXES:
        _setup_cast_routes(app, prefix)
    setup_websocket_endpoint(app)

    @app.get('/c/{short_id}', tags=['cast'])
    def _cast_room_link(short_id: str) -> RedirectResponse:
        if not CAST_SHORT_ID_PATTERN.fullmatch(short_id):
            raise EntityNotFound(f'Cast session "{short_id}" was not found')
        get_session_by_short_id(short_id)
        return RedirectResponse(url=f'/app/#/cast/{short_id}', status_code=302)


def _setup_cast_routes(app: FastAPI, prefix: str):

    @app.post(prefix)
    def _create_or_rejoin_cast_session(payload: schemas.CastSessionJoin, request: Request) -> schemas.CastSessionJoined:
        device_id = require_private_device_id(request)
        return create_or_rejoin_session(device_id, payload.member_name, get_client_ip(request))

    @app.get(f'{prefix}/rejoin')
    def _rejoin_cast_session(request: Request) -> schemas.CastSessionJoined:
        device_id = require_private_device_id(request)
        return rejoin_session(device_id, get_client_ip(request))

    @app.post(f'{prefix}/{{session_id}}/join')
    def _join_cast_session(session_id: str, payload: schemas.CastSessionJoin, request: Request) -> schemas.CastSessionJoined:
        device_id = require_private_device_id(request)
        client_ip = get_client_ip(request)
        return join_session(device_id, payload.member_name, session_id, client_ip)

    @app.post(f'{prefix}/{{session_id}}/drop')
    def _drop_from_cast_session(session_id: str, request: Request):
        device_id = require_private_device_id(request)
        return drop_from_session(device_id, session_id)

    @app.get(f'{prefix}/{{session_id}}')
    def _get_cast_session_data(session_id: str, request: Request) -> schemas.CastSession:
        device_id = require_private_device_id(request)
        ensure_a_member(device_id, session_id)
        session = get_session_by_short_id(session_id)
        metric_cast_session_data_retrieved.inc()
        return session_to_schema(session)

    @app.get(f'{prefix}/{{session_id}}/song')
    def _get_current_song(session_id: str, request: Request) -> schemas.CastSong | None:
        device_id = require_private_device_id(request)
        ensure_a_member(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return session_to_song_schema(session)

    @app.get(f'{prefix}/{{session_id}}/scroll')
    def _get_current_scroll_state(session_id: str, request: Request) -> schemas.CastScroll | None:
        device_id = require_private_device_id(request)
        ensure_a_member(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return session_to_scroll_schema(session)

    @app.post(f'{prefix}/{{session_id}}/song')
    def _select_a_cast_song(session_id: str, payload: schemas.CastSongSelected, request: Request):
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        select_cast_song(session, owner, payload)

    @app.delete(f'{prefix}/{{session_id}}/song')
    def _deselect_cast_song(session_id: str, request: Request):
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        deselect_cast_song(session, owner)

    @app.post(f'{prefix}/{{session_id}}/scroll')
    def _scroll_a_cast_song(session_id: str, payload: schemas.CastScroll, request: Request):
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        scroll_cast_song(session, owner, payload)

    @app.post(f'{prefix}/{{session_id}}/transpose')
    def _transpose_a_cast_song(session_id: str, payload: schemas.CastTranspose, request: Request):
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        transpose_cast_song(session, owner, payload)

    @app.get(f'{prefix}/{{session_id}}/playlist', response_model=schemas.CastPlaylist | None)
    def _get_cast_playlist(session_id: str, request: Request) -> schemas.CastPlaylist | None:
        device_id = require_private_device_id(request)
        ensure_a_member(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return get_playlist(session)

    @app.post(f'{prefix}/{{session_id}}/playlist', response_model=schemas.CastPlaylist)
    def _share_cast_playlist(
        session_id: str,
        payload: schemas.CastPlaylistSelected,
        request: Request,
    ) -> schemas.CastPlaylist:
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return set_playlist(session, owner, payload)

    @app.delete(f'{prefix}/{{session_id}}/playlist')
    def _clear_cast_playlist(session_id: str, request: Request):
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        clear_playlist(session, owner)

    @app.post(f'{prefix}/{{session_id}}/playlist/select', response_model=schemas.CastPlaylist)
    def _select_cast_playlist_item(
        session_id: str,
        payload: schemas.CastPlaylistSelect,
        request: Request,
    ) -> schemas.CastPlaylist:
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return select_playlist_item(session, owner, payload)

    @app.post(f'{prefix}/{{session_id}}/playlist/next', response_model=schemas.CastPlaylist)
    def _next_cast_playlist_item(session_id: str, request: Request) -> schemas.CastPlaylist:
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return move_playlist_item(session, owner, 1)

    @app.post(f'{prefix}/{{session_id}}/playlist/previous', response_model=schemas.CastPlaylist)
    def _previous_cast_playlist_item(session_id: str, request: Request) -> schemas.CastPlaylist:
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return move_playlist_item(session, owner, -1)

    @app.post(f'{prefix}/{{session_id}}/chat')
    def _send_chat_message(session_id: str, payload: schemas.CastChatMessageSent, request: Request):
        device_id = require_private_device_id(request)
        member = ensure_a_member(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return create_chat_message(session, member, payload.text)

    @app.post(f'{prefix}/{{session_id}}/member/{{member_public_id}}/promote')
    def _promote_member(session_id: str, member_public_id: str, request: Request):
        device_id = require_private_device_id(request)
        owner = ensure_a_owner(device_id, session_id)
        session = get_session_by_short_id(session_id)
        return promote_member(member_public_id, session, owner)


def require_private_device_id(request: Request) -> str:
    device_id = request.headers.get(AUTH_HEADER)
    if not device_id:
        raise UnauthorizedError(f'auth token not found in a header {AUTH_HEADER}')
    if len(device_id) < 16:
        raise UnauthorizedError('auth token is too short')
    return device_id

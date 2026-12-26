import asyncio
import anyio
from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from nuclear import ContextError, logger, log_exception

from crude.module.cast.cast_streamer import CastStreamer
from crude.module.cast.database import get_session_by_short_id
from crude.module.metrics import (
    metric_cast_websocket_connected,
    metric_cast_websocket_diconnected,
    metric_cast_websocket_errors,
)
from crude.server.cache import Cache
from crude.server.errors import EntityNotFound

WEBSOCKET_PING_INTERVAL = 10


def setup_websocket_endpoint(app: FastAPI):

    cast_streamer: CastStreamer = Cache.get_cast_streamer()
    
    @app.websocket('/api/cast/{session_id}/events/ws')
    async def api_websocket_events_endpoint(session_id: str, websocket: WebSocket):
        await handle_websocket_events(session_id, websocket, cast_streamer)

    @app.websocket('/api/v2/cast/{session_id}/events/ws')
    async def api_v2_websocket_events_endpoint(session_id: str, websocket: WebSocket):
        await handle_websocket_events(session_id, websocket, cast_streamer)

    @app.websocket('/ws/cast/{session_id}/events')
    async def ws_events_endpoint(session_id: str, websocket: WebSocket):
        await handle_websocket_events(session_id, websocket, cast_streamer)

    @app.websocket('/ws/v2/cast/{session_id}/events')
    async def ws_v2_events_endpoint(session_id: str, websocket: WebSocket):
        await handle_websocket_events(session_id, websocket, cast_streamer)


async def handle_websocket_events(session_id: str, websocket: WebSocket, cast_streamer: CastStreamer):
    client = None
    connected = False
    try:
        try:
            await anyio.to_thread.run_sync(get_session_by_short_id, session_id)
        except EntityNotFound:
            logger.debug('SongCast Websocket rejected: room not found', room=session_id)
            await websocket.close(code=1008, reason='Cast session not found')
            return

        await websocket.accept()
        client = cast_streamer.ws_accept(session_id, websocket)
        metric_cast_websocket_connected.inc()
        connected = True

        while True:
            try:
                message_coro = client.message_queue.get()
                message: str | None = await asyncio.wait_for(message_coro, timeout=WEBSOCKET_PING_INTERVAL)
            except asyncio.TimeoutError:
                await websocket.send_text('ping')
                continue

            if message is None:
                client.message_queue.task_done()
                break

            await websocket.send_text(message)
            logger.debug(f"SongCast Websocket: sent: {message}")
            client.message_queue.task_done()

    except WebSocketDisconnect:
        logger.debug('SongCast Websocket client disconnected', room=session_id, connection=id(websocket))
    except BaseException as e:
        metric_cast_websocket_errors.inc()
        log_exception(ContextError('SongCast Websocket error', e))
    finally:
        if connected:
            metric_cast_websocket_diconnected.inc()
        if client is not None:
            cast_streamer.ws_clean_up(session_id, websocket)

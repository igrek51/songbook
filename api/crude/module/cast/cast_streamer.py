import asyncio
from collections import defaultdict
from dataclasses import dataclass
import json
import threading

import anyio
from nuclear import logger, log_exception
from pydantic import BaseModel
import socketio
from fastapi import WebSocket

from crude.module.metrics import (
    metric_cast_socketio_clients,
    metric_cast_socketio_connected,
    metric_cast_socketio_subscribed,
    metric_cast_socketio_errors,
    metric_cast_socketio_disconnected,
    metric_cast_socketio_sesssion_notified,
)
from crude.server.errors import EntityNotFound, ValidationError

MAX_WS_QUEUE_SIZE = 64


@dataclass
class CastWebsocketClient:
    connection: WebSocket
    room_code: str
    message_queue: asyncio.Queue
    loop: asyncio.AbstractEventLoop
    closed: bool = False


class CastStreamer:
    def __init__(self):
        """Server for streaming real-time events to clients"""
        self.sio = socketio.AsyncServer(async_mode='asgi', cors_allowed_origins='*')
        self.client_sessions: dict[str, str] = {}  # Map Client ID to a short session ID
        self.connected_clients: set[str] = set()
        self.asgi_app = socketio.ASGIApp(self.sio, socketio_path='socket.io/cast')
        self._loop: asyncio.AbstractEventLoop | None = None

        # Map: Room code -> List of client connections
        self.ws_room_clients: dict[str, list[CastWebsocketClient]] = defaultdict(list)
        self.rw_lock = threading.Lock()

    def set_event_loop(self, loop: asyncio.AbstractEventLoop) -> None:
        self._loop = loop

    def _capture_loop(self) -> None:
        self._loop = asyncio.get_running_loop()

    @staticmethod
    def _ensure_room_exists(session_id: str) -> None:
        from crude.module.cast.database import get_session_by_short_id
        get_session_by_short_id(session_id)

    @staticmethod
    def _log_broadcast_error(future) -> None:
        exc = future.exception()
        if exc is not None:
            log_exception(exc)

    def setup(self):
        @self.sio.event
        async def connect(client_id: str, environ):
            self._capture_loop()
            logger.debug(f'socket.io: Client {client_id} connected')
            self.connected_clients.add(client_id)
            metric_cast_socketio_clients.set(len(self.connected_clients))
            metric_cast_socketio_connected.inc()
            await self.sio.emit('connected', {}, to=client_id)

        @self.sio.on('subscribe_for_session_events')
        async def subscribe_for_session_events(client_id: str, *args) -> str:
            try:
                self._capture_loop()
                logger.debug(f'socket.io: Client {client_id} subscribing for session events')
                if len(args) < 1:
                    raise ValidationError('no event data found')
                data = args[0]
                if not isinstance(data, dict):
                    raise ValidationError('event data is not a dict')
                session_id = data.get('session_id')
                if not isinstance(session_id, str) or not session_id:
                    raise ValidationError('no session_id found')
                await anyio.to_thread.run_sync(self._ensure_room_exists, session_id)
                if client_id not in self.client_sessions:
                    self.client_sessions[client_id] = session_id
                    logger.info(f'socket.io: Client {client_id} subscribed for session {session_id}')
                await self.sio.emit('subscribe_for_session_events_ack', {}, to=client_id)
                logger.debug(f'socket.io: ACK sent to client {client_id}')
                metric_cast_socketio_subscribed.inc()
            except (ValidationError, EntityNotFound) as e:
                logger.warning(f'socket.io: Subscription rejected for client {client_id}: {e}')
                metric_cast_socketio_errors.inc()
            except BaseException as e:
                log_exception(e)
                metric_cast_socketio_errors.inc()
            return ''

        @self.sio.event
        async def disconnect(client_id: str):
            logger.debug(f'socket.io: Client {client_id} disconnected')
            self.client_sessions.pop(client_id, None)
            self.connected_clients.discard(client_id)
            metric_cast_socketio_clients.set(len(self.connected_clients))
            metric_cast_socketio_disconnected.inc()

        @self.sio.on('*')
        async def catch_all(event, sid, data):
            logger.warning(f'socket.io: Unhandled event: {event}, {sid}, {data}')
            metric_cast_socketio_errors.inc()

    async def notify_session(self, session_id: str, event: dict):
        for client_id, _session_id in self.client_sessions.copy().items():
            if _session_id == session_id:
                # emit doesn't wait for the response
                await self.sio.emit('broadcast_new_event', event, to=client_id)
        metric_cast_socketio_sesssion_notified.inc()

    async def disconnect_all(self):
        for client_id in list(self.client_sessions.keys()):
            await self.sio.disconnect(client_id, ignore_queue=True)
        self.ws_disconnect_all()

    def broadcast_event(self, short_session_id: str, event: BaseModel):
        event_data: dict = event.model_dump()
        event_name: str = event.__class__.__name__
        event_dict: dict = {
            'type': event_name,
            'data': event_data,
        }
        if not event_data:
            del event_dict['data']

        loop = self._loop
        if loop is not None and not loop.is_closed():
            try:
                running_loop = asyncio.get_running_loop()
            except RuntimeError:
                running_loop = None
            if running_loop is loop:
                loop.create_task(self.notify_session(short_session_id, event_dict))
            else:
                future = asyncio.run_coroutine_threadsafe(
                    self.notify_session(short_session_id, event_dict),
                    loop,
                )
                future.add_done_callback(self._log_broadcast_error)

        json_data = json.dumps(event_dict)
        self.ws_broadcast(short_session_id, json_data)

    def _enqueue_threadsafe(self, client: CastWebsocketClient, item: str | None):
        if client.loop.is_closed():
            return
        try:
            client.loop.call_soon_threadsafe(self._put_item_in_queue, client, item)
        except RuntimeError:
            pass

    @staticmethod
    def _put_item_in_queue(client: CastWebsocketClient, item: str | None):
        if client.closed:
            return
        queue = client.message_queue
        if item is None:
            client.closed = True
        while queue.full():
            try:
                dropped = queue.get_nowait()
                queue.task_done()
                if dropped is None:
                    client.closed = True
                    try:
                        queue.put_nowait(None)
                    except asyncio.QueueFull:
                        pass
                    return
            except asyncio.QueueEmpty:
                break
        try:
            queue.put_nowait(item)
        except asyncio.QueueFull:
            pass

    def ws_accept(self, room_code: str, connection: WebSocket) -> CastWebsocketClient:
        loop = asyncio.get_running_loop()
        self._loop = loop
        client = CastWebsocketClient(
            connection=connection,
            room_code=room_code,
            message_queue=asyncio.Queue(maxsize=MAX_WS_QUEUE_SIZE),
            loop=loop,
        )
        with self.rw_lock:
            self.ws_room_clients[room_code].append(client)
        logger.debug('SongCast Websocket: client connected', room=room_code, connection=id(connection))
        return client

    def ws_clean_up(self, room_code: str, connection: WebSocket):
        with self.rw_lock:
            clients = self.ws_room_clients.get(room_code, [])
            to_delete = [c for c in clients if c.connection == connection]
            new_clients = [c for c in clients if c.connection != connection]
            if new_clients:
                self.ws_room_clients[room_code] = new_clients
            else:
                self.ws_room_clients.pop(room_code, None)

        for client in to_delete:
            self._enqueue_threadsafe(client, None)

        if to_delete:
            logger.debug('SongCast Websocket: client dropped', room=room_code, connection=id(connection))
        else:
            logger.warning('SongCast Websocket: Client connection not found in a room', room=room_code)

    def ws_disconnect_all(self):
        with self.rw_lock:
            all_clients = [
                client
                for clients in self.ws_room_clients.values()
                for client in clients
            ]
            self.ws_room_clients.clear()
        for client in all_clients:
            self._enqueue_threadsafe(client, None)

    def ws_broadcast(self, room_code: str, data: str):
        with self.rw_lock:
            clients = list(self.ws_room_clients.get(room_code, ()))
        for client in clients:
            self._enqueue_threadsafe(client, data)

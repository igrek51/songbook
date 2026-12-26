import asyncio
import threading

import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from crude.module.cast import database as cast_db
from crude.module.cast import models as cast_models
from crude.module.cast.cast_streamer import CastStreamer, MAX_WS_QUEUE_SIZE
from crude.module.cast.events import SongDeselectedEvent
from crude.server.fastapi import create_fastapi_app


class _DummyWebSocket:
    async def accept(self):
        return None


def test_ws_broadcast_from_worker_thread_wakes_event_loop():
    async def _run():
        streamer = CastStreamer()
        ws = _DummyWebSocket()
        client = streamer.ws_accept('123456', ws)

        received: list[str | None] = []

        async def _reader():
            msg = await asyncio.wait_for(client.message_queue.get(), timeout=1.5)
            received.append(msg)
            sentinel = await asyncio.wait_for(client.message_queue.get(), timeout=1.5)
            received.append(sentinel)

        reader_task = asyncio.create_task(_reader())
        await asyncio.sleep(0.02)

        # Simulate a FastAPI sync endpoint running in a worker threadpool.
        def _worker():
            streamer.ws_broadcast('123456', '{"type": "SongSelectedEvent"}')
            streamer.ws_disconnect_all()

        t = threading.Thread(target=_worker)
        t.start()
        t.join(timeout=2.0)

        await reader_task
        assert received == ['{"type": "SongSelectedEvent"}', None]

    asyncio.run(_run())


def test_ws_queue_is_bounded_and_drops_oldest():
    async def _run():
        streamer = CastStreamer()
        ws = _DummyWebSocket()
        client = streamer.ws_accept('123456', ws)
        assert client.message_queue.maxsize == MAX_WS_QUEUE_SIZE == 64

        total = MAX_WS_QUEUE_SIZE + 5
        for i in range(total):
            streamer._enqueue_threadsafe(client, f'msg-{i}')
        await asyncio.sleep(0)

        items = []
        while not client.message_queue.empty():
            items.append(client.message_queue.get_nowait())
            client.message_queue.task_done()

        assert len(items) == MAX_WS_QUEUE_SIZE
        assert items[0] == 'msg-5'
        assert items[-1] == f'msg-{total - 1}'

        # Shutdown sentinel still fits when queue is full.
        for i in range(MAX_WS_QUEUE_SIZE):
            streamer._enqueue_threadsafe(client, f'fill-{i}')
        streamer._enqueue_threadsafe(client, None)
        await asyncio.sleep(0)

        drained = []
        while not client.message_queue.empty():
            drained.append(client.message_queue.get_nowait())
            client.message_queue.task_done()
        assert len(drained) == MAX_WS_QUEUE_SIZE
        assert drained[-1] is None
        assert drained[0] == 'fill-1'

    asyncio.run(_run())


def test_cast_streamer_disconnect_unknown_client_and_threadsafe_broadcast():
    async def _run():
        streamer = CastStreamer()
        streamer.setup()
        streamer.set_event_loop(asyncio.get_running_loop())

        # Trigger disconnect for unknown client_id (must not raise KeyError).
        await streamer.sio.handlers['/']['disconnect']('missing-client')

        notified: list[tuple[str, dict]] = []

        async def _fake_notify(session_id: str, event: dict):
            notified.append((session_id, event))

        streamer.notify_session = _fake_notify  # type: ignore[method-assign]

        def _worker():
            streamer.broadcast_event('123456', SongDeselectedEvent())

        t = threading.Thread(target=_worker)
        t.start()
        t.join(timeout=2.0)
        await asyncio.sleep(0.05)

        assert notified == [('123456', {'type': 'SongDeselectedEvent'})]

    asyncio.run(_run())


@pytest.mark.django_db(transaction=True)
def test_ws_rejects_nonexistent_room_and_accepts_existing_room():
    client = TestClient(create_fastapi_app())

    with pytest.raises(WebSocketDisconnect):
        with client.websocket_connect('/api/v2/cast/999999/events/ws'):
            pass

    created = client.post(
        '/api/v2/cast',
        headers={'X-Songbook-Device-Id': 'a' * 32},
        json={'member_name': 'Host'},
    )
    assert created.status_code == 200
    short_id = created.json()['short_id']

    with client.websocket_connect(f'/api/v2/cast/{short_id}/events/ws'):
        pass


@pytest.mark.django_db(transaction=True)
def test_cast_short_id_retries_on_collision(monkeypatch):
    first = cast_db.create_session('1' * 32, 'Owner1')[0]
    assert len(first.short_id) == 6
    assert first.short_id.isdigit()

    candidates = iter([first.short_id, first.short_id, '654321' if first.short_id != '654321' else '123456'])
    monkeypatch.setattr(cast_db, 'generate_short_id', lambda: next(candidates))

    second = cast_db.create_session('2' * 32, 'Owner2')[0]
    expected = '654321' if first.short_id != '654321' else '123456'
    assert second.short_id == expected
    assert cast_models.CastSession.objects.count() == 2


def test_cast_require_short_device_id_returns_401():
    client = TestClient(create_fastapi_app())
    resp = client.post(
        '/api/v2/cast',
        headers={'X-Songbook-Device-Id': 'short'},
        json={'member_name': 'Host'},
    )
    assert resp.status_code == 401

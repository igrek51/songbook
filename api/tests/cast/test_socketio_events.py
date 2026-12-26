import backoff
import httpx
import pytest
from dataclasses import dataclass

from crude.module.cast.cast_streamer import CastStreamer
from crude.module.cast.stream_client import CastEventsClient
from crude.module.cast.endpoint import AUTH_HEADER
from crude.server.cache import Cache
from crude.server.metrics import unregister_metrics
from crude.server.server import run_server_in_background
from tests.server.socket import free_tcp_port
from tests.wait import _wait_until, _wait_until_equal, _wait_until_equal_set

pytestmark = pytest.mark.anyio

@pytest.fixture
def anyio_backend():
    return 'asyncio'


@pytest.mark.django_db(transaction=True)
async def test_socketio_stream():
    unregister_metrics()
    port = free_tcp_port()
    device_id = 'a' * 32
    base_url = f'http://127.0.0.1:{port}'
    with run_server_in_background(port):
        _check_root_endpoint_pass(port)

        response = httpx.post(
            f'{base_url}/api/cast',
            headers={AUTH_HEADER: device_id},
            json={'member_name': 'stream-host'},
        )
        response.raise_for_status()
        session_id = response.json()['short_id']
        received_events = []
        socket_client = CastEventsClient(f'http://127.0.0.1:{port}',
                                         session_id=session_id,
                                         on_event=lambda event: received_events.append(event))

        streamer: CastStreamer = Cache.get_cast_streamer()

        with socket_client.connect_async():
            _wait_until(lambda: len(streamer.client_sessions) > 0, 'no client sessions connected')
            await streamer.notify_session('wrong', event={'song': 'good'})
            await streamer.notify_session(session_id, event={'song': 'good'})
            _wait_until_equal(received_events, [{'song': 'good'}], 'fetching next event failed')


@pytest.mark.django_db(transaction=True)
async def test_socketio_rejects_missing_room_subscription():
    unregister_metrics()
    port = free_tcp_port()
    with run_server_in_background(port):
        _check_root_endpoint_pass(port)

        streamer: CastStreamer = Cache.get_cast_streamer()
        socket_client = CastEventsClient(
            f'http://127.0.0.1:{port}',
            session_id='999998',
            on_event=lambda event: None,
        )
        with socket_client.connect_async():
            assert socket_client.subscribed_ack is False
            assert '999998' not in streamer.client_sessions.values()


@pytest.mark.django_db(transaction=True)
async def test_socketio_song_events():
    unregister_metrics()
    port = free_tcp_port()
    received_events = []
    device_id = '0'*32
    base_url = f'http://127.0.0.1:{port}'
    with run_server_in_background(port):
        _check_root_endpoint_pass(port)

        response = httpx.post(f'{base_url}/api/cast', headers={AUTH_HEADER: device_id}, json={
            'member_name': 'george',
        })
        response.raise_for_status()
        session_id = response.json()['short_id']
        public_member_id = response.json()['public_member_id']
    
        socket_client = CastEventsClient(f'http://127.0.0.1:{port}',
                                         session_id=session_id,
                                         on_event=lambda event: received_events.append(event))
        with socket_client.connect_async():

            httpx.post(f'{base_url}/api/cast/{session_id}/song', headers={AUTH_HEADER: device_id}, json={
                'id': '1',
                'title': 'Dogs',
                'artist': 'Pink Floyd',
                'content': 'You gotta be crazy, you gotta have a real need',
                'chords_notation_id': 1,
            }).raise_for_status()
            expected_event = {
                'type': 'SongSelectedEvent',
                'data': {
                    'id': '1',
                    'title': 'Dogs',
                    'artist': 'Pink Floyd',
                    'chords_notation_id': 1,
                    'chosen_by': public_member_id,
                    'song_transposition': None,
                },
            }
            _wait_until_equal(received_events, [expected_event], 'no song selected event')
            received_events.clear()

            httpx.delete(f'{base_url}/api/cast/{session_id}/song', headers={AUTH_HEADER: device_id}).raise_for_status()
            expected_event = {
                'type': 'SongDeselectedEvent',
            }
            _wait_until_equal(received_events, [expected_event], 'no song deselected event')

        socket_client = CastEventsClient(f'http://127.0.0.1:{port}',
                                         session_id=session_id,
                                         on_event=lambda event: received_events.append(event))
        with socket_client.connect_async():
            _wait_until_equal(socket_client.subscribed_ack, True, 'didnt get ack for subscribe')


@dataclass
class ClientData:
    index: int
    device_id: str
    name: str
    received_events: list
    socket_client: CastEventsClient | None = None
    public_member_id: str = ''



@pytest.mark.django_db(transaction=True)
async def test_socketio_many_clients():
    unregister_metrics()
    port = free_tcp_port()
    base_url = f'http://127.0.0.1:{port}'
    clients_data = [
        ClientData(i, f'{i+1}'*32, f'george{i}', [])
        for i in range(5)
    ]
    owner_id = '0'*32
    with run_server_in_background(port):
        _check_root_endpoint_pass(port)

        response = httpx.post(f'{base_url}/api/cast', headers={AUTH_HEADER: owner_id}, json={
            'member_name': 'owner',
        })
        response.raise_for_status()
        session_id = response.json()['short_id']
        owner_public_member_id = response.json()['public_member_id']

        for user in clients_data:

            response = httpx.post(f'{base_url}/api/cast/{session_id}/join', headers={AUTH_HEADER: user.device_id}, json={
                'member_name': user.name,
            })
            response.raise_for_status()
            user.public_member_id = response.json()['public_member_id']

            def on_event(event, user=user):
                if event.get('type') == 'CastMembersUpdatedEvent':
                    return
                user.received_events.append(event)
    
            user.socket_client = CastEventsClient(f'http://127.0.0.1:{port}', session_id=session_id, on_event=on_event)
            user.socket_client.connect_in_background()
            _wait_until_equal(user.socket_client.subscribed_ack, True, 'didnt get ack for subscribe')

        expected_events = []

        for i in range(1):
            httpx.post(f'{base_url}/api/cast/{session_id}/song', headers={AUTH_HEADER: owner_id}, json={
                'id': f'{i}', 'title': 'Dogs', 'artist': 'Floyd', 'content': 'You', 'chords_notation_id': 1,
            }).raise_for_status()
            expected_events.append({
                'type': 'SongSelectedEvent',
                'data': {
                    'id': f'{i}',
                    'title': 'Dogs',
                    'artist': 'Floyd',
                    'chords_notation_id': 1,
                    'chosen_by': owner_public_member_id,
                    'song_transposition': None,
                },
            })

        for user in clients_data:
            _wait_until_equal_set(user.received_events, expected_events, 'unexpected events')

        for user in clients_data:
            user.socket_client.disconnect()


@backoff.on_exception(backoff.fibo, httpx.RequestError, max_time=3, jitter=None)
def _check_root_endpoint_pass(port: int):
    response = httpx.get(f'http://127.0.0.1:{port}')
    assert response.status_code == 200

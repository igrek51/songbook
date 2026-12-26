from dataclasses import dataclass

import httpx
import pytest

from crude.module.cast.stream_client import CastEventsClient
from crude.module.cast.endpoint import AUTH_HEADER
from tests.wait import _wait_until_equal, _wait_until_equal_set


@dataclass
class ClientData:
    index: int
    device_id: str
    name: str
    received_events: list
    socket_client: CastEventsClient | None = None
    public_member_id: str = ''


@pytest.mark.skip(reason="remote server stress test")
def test_prod_socketio_clients():
    base_url = 'https://songbook.igrek.dev'
    clients_data = [
        ClientData(i, f'{i+1}'*32, f'george{i}', [])
        for i in range(5)
    ]
    owner_id = '0'*32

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

        user.socket_client = CastEventsClient(base_url,
                                              session_id=session_id,
                                              on_event=on_event)
        user.socket_client.connect_in_background()
        _wait_until_equal(user.socket_client.subscribed_ack, True, 'didnt get ack for subscribe')

    expected_events = []

    for i in range(5):
        httpx.post(f'{base_url}/api/cast/{session_id}/song', headers={AUTH_HEADER: owner_id}, json={
            'id': f'{i}', 'title': 'Dogs', 'artist': 'Floyd', 'content': 'You', 'chords_notation_id': 1,
        }).raise_for_status()
        expected_events.append({
            'type': 'SongSelectedEvent',
            'data': {
                'id': f'{i}',
                'title': 'Dogs',
                'artist': 'Floyd',
                'content': 'You',
                'chords_notation_id': 1,
                'chosen_by': owner_public_member_id,
            },
        })

    for user in clients_data:
        _wait_until_equal_set(user.received_events, expected_events, 'unexpected events')
        assert user.socket_client.sio.transport() == 'websocket'

    for user in clients_data:
        user.socket_client.disconnect()

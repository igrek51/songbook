import pytest
from fastapi.testclient import TestClient

from crude.module.cast.models import CastSession
from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'a3' * 16


def cast_song(song_id: str, title: str, chord: str = 'C'):
    return {
        'id': song_id,
        'title': title,
        'artist': 'Me',
        'content': f'[{chord}] {title}',
        'chords_notation_id': 1,
        'metadata': {'language': 'en', 'tabs': 'tab'},
    }


@pytest.mark.django_db(transaction=True)
def test_cast_playlist_set_select_and_move():
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    cast = client.post('/api/v2/cast', headers=headers, json={'member_name': 'Owner'})
    assert cast.status_code == 200
    cast_short_id = cast.json()['short_id']

    set_playlist = client.post(
        f'/api/v2/cast/{cast_short_id}/playlist',
        headers=headers,
        json={
            'name': 'Set',
            'songs': [
                cast_song('song-1', 'First', 'C'),
                cast_song('song-2', 'Second', 'G'),
            ],
        },
    )
    assert set_playlist.status_code == 200
    body = set_playlist.json()
    assert body['name'] == 'Set'
    assert body['current_index'] == 0
    assert [song['title'] for song in body['songs']] == ['First', 'Second']

    fetched = client.get(f'/api/v2/cast/{cast_short_id}/playlist', headers=headers)
    assert fetched.status_code == 200
    assert len(fetched.json()['songs']) == 2

    selected = client.post(
        f'/api/v2/cast/{cast_short_id}/playlist/select',
        headers=headers,
        json={'index': 1},
    )
    assert selected.status_code == 200
    assert selected.json()['current_index'] == 1

    session = CastSession.objects.get(short_id=cast_short_id)
    assert session.song_title == 'Second'
    assert session.song_metadata['language'] == 'en'
    assert 'key' not in session.song_metadata
    assert session.playlist['current_index'] == 1

    previous = client.post(
        f'/api/v2/cast/{cast_short_id}/playlist/previous',
        headers=headers,
    )
    assert previous.status_code == 200
    assert previous.json()['current_index'] == 0

    next_item = client.post(
        f'/api/v2/cast/{cast_short_id}/playlist/next',
        headers=headers,
    )
    assert next_item.status_code == 200
    assert next_item.json()['current_index'] == 1

    out_of_range = client.post(
        f'/api/v2/cast/{cast_short_id}/playlist/next',
        headers=headers,
    )
    assert out_of_range.status_code == 400


@pytest.mark.django_db(transaction=True)
def test_cast_playlist_is_visible_to_members_and_v2_alias_works():
    client = TestClient(create_fastapi_app())
    owner_headers = {'X-Songbook-Device-Id': DEVICE_ID}
    guest_id = 'b4' * 16
    guest_headers = {'X-Songbook-Device-Id': guest_id}

    cast = client.post('/api/v2/cast', headers=owner_headers, json={'member_name': 'Owner'})
    cast_short_id = cast.json()['short_id']
    client.post(
        f'/api/v2/cast/{cast_short_id}/playlist',
        headers=owner_headers,
        json={
            'name': 'Solo',
            'songs': [cast_song('song-solo', 'Only')],
        },
    )

    joined = client.post(
        f'/api/v2/cast/{cast_short_id}/join',
        headers=guest_headers,
        json={'member_name': 'Guest'},
    )
    assert joined.status_code == 200

    guest_view = client.get(
        f'/api/v2/cast/{cast_short_id}/playlist',
        headers=guest_headers,
    )
    assert guest_view.status_code == 200
    assert guest_view.json()['name'] == 'Solo'

    legacy_view = client.get(f'/api/cast/{cast_short_id}', headers=owner_headers)
    assert legacy_view.status_code == 200
    assert legacy_view.json()['playlist']['name'] == 'Solo'


@pytest.mark.django_db(transaction=True)
def test_cast_playlist_clear_keeps_current_song_and_rejects_guest():
    client = TestClient(create_fastapi_app())
    owner_headers = {'X-Songbook-Device-Id': DEVICE_ID}
    guest_headers = {'X-Songbook-Device-Id': 'c5' * 16}

    cast = client.post('/api/v2/cast', headers=owner_headers, json={'member_name': 'Owner'})
    assert cast.status_code == 200
    cast_short_id = cast.json()['short_id']

    client.post(
        f'/api/v2/cast/{cast_short_id}/join',
        headers=guest_headers,
        json={'member_name': 'Guest'},
    )
    client.post(
        f'/api/v2/cast/{cast_short_id}/playlist',
        headers=owner_headers,
        json={
            'name': 'Live Set',
            'songs': [
                cast_song('song-1', 'First', 'C'),
                cast_song('song-2', 'Second', 'G'),
            ],
        },
    )
    client.post(
        f'/api/v2/cast/{cast_short_id}/playlist/select',
        headers=owner_headers,
        json={'index': 0},
    )

    guest_clear = client.delete(f'/api/v2/cast/{cast_short_id}/playlist', headers=guest_headers)
    assert guest_clear.status_code in (401, 403)

    owner_clear = client.delete(f'/api/v2/cast/{cast_short_id}/playlist', headers=owner_headers)
    assert owner_clear.status_code == 200

    session_resp = client.get(f'/api/v2/cast/{cast_short_id}', headers=owner_headers)
    assert session_resp.status_code == 200
    body = session_resp.json()
    assert body['playlist'] is None
    assert body['song']['title'] == 'First'


@pytest.mark.django_db(transaction=True)
def test_cast_promote_allows_multiple_presenters_without_demoting_current():
    client = TestClient(create_fastapi_app())
    owner_headers = {'X-Songbook-Device-Id': DEVICE_ID}
    guest_headers = {'X-Songbook-Device-Id': 'd6' * 16}

    cast = client.post('/api/v2/cast', headers=owner_headers, json={'member_name': 'Host'})
    assert cast.status_code == 200
    cast_short_id = cast.json()['short_id']

    joined = client.post(
        f'/api/v2/cast/{cast_short_id}/join',
        headers=guest_headers,
        json={'member_name': 'Alice'},
    )
    assert joined.status_code == 200
    alice_public_id = joined.json()['public_member_id']

    promoted = client.post(
        f'/api/v2/cast/{cast_short_id}/member/{alice_public_id}/promote',
        headers=owner_headers,
    )
    assert promoted.status_code == 200

    session_resp = client.get(f'/api/v2/cast/{cast_short_id}', headers=owner_headers)
    assert session_resp.status_code == 200
    members = {m['name']: m['type'] for m in session_resp.json()['members']}
    assert members == {'Host': 'owner', 'Alice': 'owner'}

    # Both presenters can select songs.
    assert client.post(
        f'/api/v2/cast/{cast_short_id}/song',
        headers=guest_headers,
        json=cast_song('s-alice', 'Alice Song'),
    ).status_code == 200
    assert client.post(
        f'/api/v2/cast/{cast_short_id}/song',
        headers=owner_headers,
        json=cast_song('s-host', 'Host Song'),
    ).status_code == 200

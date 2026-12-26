import pytest
from fastapi.testclient import TestClient

from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'd1' * 16
OTHER_DEVICE_ID = 'd2' * 16


@pytest.mark.django_db(transaction=True)
def test_editor_v2_alias():
    client = TestClient(create_fastapi_app())

    created = client.post('/api/v2/editor/session', json={'device_id': DEVICE_ID})
    assert created.status_code == 200
    session_id = created.json()['id']

    pushed = client.post(f'/api/v2/editor/session/{session_id}/push', json={
        'songs': [
            {
                'id': 'song-1',
                'update_timestamp': 7,
                'title': 'V2 Song',
                'artist': 'Artist',
                'content': '[C] lyrics',
                'chords_notation_id': 1,
            },
        ],
    })
    assert pushed.status_code == 200

    session = client.get(f'/api/v2/editor/session/{session_id}').json()
    assert session['songs'][0]['title'] == 'V2 Song'
    assert session['songs'][0]['update_timestamp'] == 7

    header = client.get(f'/api/v2/editor/session/{session_id}/header')
    assert header.status_code == 200
    assert header.json()['song_headers'][0]['song_id'] == 'song-1'


@pytest.mark.django_db(transaction=True)
def test_editor_song_cross_session_idor_blocked():
    client = TestClient(create_fastapi_app())

    s1 = client.post('/api/v2/editor/session', json={'device_id': DEVICE_ID}).json()['id']
    s2 = client.post('/api/v2/editor/session', json={'device_id': OTHER_DEVICE_ID}).json()['id']

    song = client.post(
        f'/api/v2/editor/session/{s1}/song',
        json={'title': 'Private', 'artist': 'Owner', 'content': '[C]', 'chords_notation_id': 1},
    ).json()
    song_id = song['id']

    # Cross-session read, update, delete all return 404.
    assert client.get(f'/api/v2/editor/session/{s2}/song/{song_id}').status_code == 404
    assert client.put(
        f'/api/v2/editor/session/{s2}/song/{song_id}',
        json={'title': 'Hijacked'},
    ).status_code == 404
    assert client.delete(f'/api/v2/editor/session/{s2}/song/{song_id}').status_code == 404

    # Non-existent session also returns 404.
    missing_session = 'f' * 32
    assert client.get(f'/api/v2/editor/session/{missing_session}/song/{song_id}').status_code == 404

    # Victim song remains intact.
    still = client.get(f'/api/v2/editor/session/{s1}/song/{song_id}')
    assert still.status_code == 200
    assert still.json()['title'] == 'Private'


@pytest.mark.django_db(transaction=True)
def test_editor_push_blocks_pk_collision_hijack_and_rolls_back():
    client = TestClient(create_fastapi_app())

    s1 = client.post('/api/v2/editor/session', json={'device_id': DEVICE_ID}).json()['id']
    s2 = client.post('/api/v2/editor/session', json={'device_id': OTHER_DEVICE_ID}).json()['id']

    client.post(f'/api/v2/editor/session/{s1}/push', json={
        'songs': [
            {
                'id': 'shared-id-1',
                'update_timestamp': 10,
                'title': 'Victim Song',
                'artist': 'Victim',
                'content': '[G]',
                'chords_notation_id': 1,
            },
        ],
    })

    # Attacker tries to create a new song first and collide with victim's ID in same push.
    hijack = client.post(f'/api/v2/editor/session/{s2}/push', json={
        'songs': [
            {
                'id': 'attacker-new',
                'update_timestamp': 11,
                'title': 'Should Roll Back',
                'artist': 'Attacker',
                'content': '[D]',
                'chords_notation_id': 1,
            },
            {
                'id': 'shared-id-1',
                'update_timestamp': 12,
                'title': 'Overwritten',
                'artist': 'Attacker',
                'content': '[Em]',
                'chords_notation_id': 1,
            },
        ],
    })
    assert hijack.status_code == 409

    victim_song = client.get(f'/api/v2/editor/session/{s1}/song/shared-id-1')
    assert victim_song.status_code == 200
    assert victim_song.json()['title'] == 'Victim Song'

    attacker_session = client.get(f'/api/v2/editor/session/{s2}').json()
    assert attacker_session['songs'] == []


@pytest.mark.django_db(transaction=True)
def test_editor_session_short_device_id_returns_400():
    client = TestClient(create_fastapi_app())
    assert client.post('/api/v2/editor/session', json={'device_id': ''}).status_code == 400
    assert client.post('/api/v2/editor/session', json={'device_id': 'too-short'}).status_code == 400

import pytest
from fastapi.testclient import TestClient

from crude.server.fastapi import create_fastapi_app
from crude.utils.time import now_timestamp


@pytest.mark.django_db(transaction=True)
def test_sync_headers():

    fastapi_app = create_fastapi_app(response_access_log=True)
    client = TestClient(fastapi_app)

    device_id = '0'*32
    nowts = now_timestamp()
    # create session
    response = client.post('/api/editor/session', json={
        'device_id': device_id,
    })
    response.raise_for_status()
    session_id = response.json()['id']

    # push songs
    response = client.post(f'/api/editor/session/{session_id}', json={
        'songs': [
            {
                'id': '1',
                'update_timestamp': 7,
                'title': 'First',
                'artist': 'Johny',
                'content': '[C G D A E B F#]',
                'chords_notation_id': 1,
            },
            {
                'id': '2',
                'update_timestamp': 8,
                'title': 'Second',
                'artist': None,
                'content': '[Db Ab Eb Bb F]',
                'chords_notation_id': 1,
            },
        ],
    })
    response.raise_for_status()
    session = response.json()
    assert len(session['songs']) == 2

    # delete a song
    client.delete(f'/api/editor/session/{session_id}/song/1').raise_for_status()

    # get all songs
    response = client.get(f'/api/editor/session/{session_id}')
    response.raise_for_status()
    session = response.json()
    assert len(session['songs']) == 1
    assert session['songs'][0]['id'] == '2'
    assert session['songs'][0]['update_timestamp'] == 8

    # get sync header
    response = client.get(f'/api/editor/session/{session_id}/header')
    response.raise_for_status()
    sync_header = response.json()
    assert len(sync_header['song_headers']) == 1
    assert sync_header['song_headers'][0]['song_id'] == '2'
    assert sync_header['song_headers'][0]['song_hash'] == '46c8c10700bae2017d143c4de237e75675d3256b47239f66ee635242469db6fd'
    assert sync_header['song_headers'][0]['update_timestamp'] == 8
    assert len(sync_header['deleted_songs']) == 1
    assert sync_header['deleted_songs'][0]['song_id'] == '1'
    assert sync_header['deleted_songs'][0]['delete_timestamp'] >= nowts

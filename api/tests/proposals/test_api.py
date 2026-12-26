import pytest
from fastapi.testclient import TestClient

from crude.module.accounts.models import Account, AdminToken
from crude.module.admin_api.auth import hash_admin_token
from crude.module.catalog.models import Artist, Song
from crude.module.feedback.models import FeedbackThread
from crude.module.proposals.models import MissingSongRequest, SongProposal
from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'a' * 32
OTHER_DEVICE_ID = 'b' * 32


@pytest.mark.django_db(transaction=True)
def test_create_and_read_own_proposal():
    client = TestClient(create_fastapi_app())

    response = client.post('/api/v2/proposals', headers={'X-Songbook-Device-Id': DEVICE_ID}, json={
        'title': 'Proposed song',
        'artist': 'Artist',
        'content': '[C G] lyrics',
        'language': 'en',
        'metadata': {'chords_notation': 1, 'tempo_bpm': 92},
        'app_version': '2.0.0',
    })

    assert response.status_code == 201
    body = response.json()
    assert body['title'] == 'Proposed song'
    assert body['artist'] == 'Artist'
    assert body['status'] == 'proposed'
    assert body['metadata']['tempo_bpm'] == 92
    assert body['metadata']['app_version'] == '2.0.0'

    proposal = SongProposal.objects.get(id=body['id'])
    assert proposal.submitted_by_id == DEVICE_ID
    assert Account.objects.filter(id=DEVICE_ID).exists()

    own = client.get(
        f"/api/v2/proposals/{body['id']}",
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    )
    assert own.status_code == 200
    assert own.json()['id'] == body['id']

    other = client.get(
        f"/api/v2/proposals/{body['id']}",
        headers={'X-Songbook-Device-Id': OTHER_DEVICE_ID},
    )
    assert other.status_code == 404


@pytest.mark.django_db(transaction=True)
def test_proposal_requires_device_id_and_links_original_song():
    client = TestClient(create_fastapi_app())

    missing = client.post('/api/v2/proposals', json={
        'title': 'Proposed song',
    })
    assert missing.status_code == 401

    original = Song.objects.create(title='Original song')

    response = client.post('/api/v2/proposals', headers={'X-Songbook-Device-Id': DEVICE_ID}, json={
        'title': 'Improved song',
        'original_song_id': str(original.id),
    })
    assert response.status_code == 201
    assert response.json()['original_song_id'] == str(original.id)

    invalid = client.post('/api/v2/proposals', headers={'X-Songbook-Device-Id': DEVICE_ID}, json={
        'title': 'Improved song',
        'original_song_id': '00000000-0000-0000-0000-000000000000',
    })
    assert invalid.status_code == 404


@pytest.mark.django_db(transaction=True)
def test_missing_song_requests_dedupe_rank_and_reject_existing_catalog():
    client = TestClient(create_fastapi_app())

    # Seed an official catalog song to verify duplicate rejection.
    artist = Artist.objects.create(name='Pink Floyd')
    existing = Song.objects.create(title='Wish You Were Here')
    existing.artists.add(artist)

    # Whitespace-only fields are rejected.
    bad = client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'title': '   ', 'artist': 'Oasis'},
    )
    assert bad.status_code == 400

    # Existing catalog song (case / whitespace / diacritics insensitive) is rejected with 409.
    dup = client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'title': '  wish  you were here ', 'artist': ' pink floyd '},
    )
    assert dup.status_code == 409

    # Create two requests from DEVICE_ID (trimmed before saving) and a second vote from OTHER_DEVICE_ID.
    r1 = client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'title': '  Hotel California  ', 'artist': '  Eagles  '},
    )
    assert r1.status_code == 201
    assert r1.json()['title'] == 'Hotel California'
    assert r1.json()['artist'] == 'Eagles'
    assert r1.json()['request_count'] == 1

    # Re-requesting the same song from the same device does NOT inflate request_count.
    r1_again = client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'title': 'hotel california', 'artist': 'eagles'},
    )
    assert r1_again.status_code == 201
    assert r1_again.json()['request_count'] == 1

    # Requesting a second song from DEVICE_ID.
    r2 = client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'title': 'Stairway to Heaven', 'artist': 'Led Zeppelin'},
    )
    assert r2.status_code == 201
    assert r2.json()['request_count'] == 1

    # Second device requests Stairway to Heaven -> request_count increments to 2.
    r2_second = client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': OTHER_DEVICE_ID},
        json={'title': '  stairway to heaven', 'artist': 'led  zeppelin '},
    )
    assert r2_second.status_code == 201
    assert r2_second.json()['request_count'] == 2

    # Missing song requests must NOT create FeedbackThread inbox items.
    assert FeedbackThread.objects.count() == 0

    # Own list returns both songs for DEVICE_ID, newest first.
    own_list = client.get(
        '/api/v2/accounts/me/song-requests',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    )
    assert own_list.status_code == 200
    titles = [item['title'] for item in own_list.json()['requests']]
    assert titles == ['Stairway to Heaven', 'Hotel California']

    # Admin API returns requests ordered by most requested first.
    raw_token = 'test-admin-token-requests'
    AdminToken.objects.create(
        name='tester',
        token_hash=hash_admin_token(raw_token),
        scopes=['proposals:review'],
    )
    admin_list = client.get(
        '/api/v2/admin/song-requests',
        headers={'X-Auth-Token': raw_token},
    )
    assert admin_list.status_code == 200
    admin_items = admin_list.json()['requests']
    assert [item['title'] for item in admin_items] == ['Stairway to Heaven', 'Hotel California']
    assert [item['request_count'] for item in admin_items] == [2, 1]
    assert MissingSongRequest.objects.count() == 2

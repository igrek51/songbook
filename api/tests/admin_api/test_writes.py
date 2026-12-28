from datetime import timedelta

import pytest
from fastapi.testclient import TestClient

from crude.module.accounts.models import AdminAuditLog, AdminToken
from crude.module.admin_api.auth import hash_admin_token
from crude.module.catalog.models import Artist, CatalogChange, Song
from crude.module.feedback.models import FeedbackThread
from crude.module.proposals.models import SongProposal
from crude.server.fastapi import create_fastapi_app
from crude.utils.time import now

DEVICE_ID = 'f' * 32


def make_admin_token(scopes: list[str]) -> str:
    raw = 'admin-secret-token'
    AdminToken.objects.create(
        name='admin',
        token_hash=hash_admin_token(raw),
        token_prefix=raw[:8],
        scopes=scopes,
        expires_at=now() + timedelta(days=1),
    )
    return raw


def admin_headers(raw: str) -> dict:
    return {'X-Auth-Token': raw}


@pytest.mark.django_db(transaction=True)
def test_admin_song_and_artist_writes_emit_changes_and_audit():
    raw = make_admin_token(['songs:write', 'artists:write'])
    client = TestClient(create_fastapi_app())

    artist_response = client.post(
        '/api/v2/admin/artists',
        headers=admin_headers(raw),
        json={'name': 'Artist A'},
    )
    assert artist_response.status_code == 201
    artist_id = artist_response.json()['id']

    create_response = client.post(
        '/api/v2/admin/songs',
        headers=admin_headers(raw),
        json={
            'title': 'Admin Song',
            'artist_ids': [artist_id],
            'rank': 4.5,
            'metadata': {'author': 'Author'},
            'versions': [
                {
                    'version_number': 1,
                    'is_default': True,
                    'language': 'en',
                    'content': '[C] lyrics',
                    'metadata': {'chords_notation': 1, 'tabs': 'tab'},
                },
            ],
        },
    )
    assert create_response.status_code == 201
    song_id = create_response.json()['id']
    assert create_response.json()['default_version_id'] is not None

    song = Song.objects.get(id=song_id)
    assert song.artists.count() == 1
    assert song.versions.count() == 1
    assert CatalogChange.objects.filter(entity_type='song', operation='upsert').count() == 1
    assert AdminAuditLog.objects.filter(action='song.create').count() == 1

    update_response = client.put(
        f'/api/v2/admin/songs/{song_id}',
        headers=admin_headers(raw),
        json={
            'title': 'Admin Song Updated',
            'versions': [
                {
                    'id': str(song.versions.get().id),
                    'version_number': 1,
                    'is_default': True,
                    'language': 'en',
                    'content': '[D] updated lyrics',
                },
            ],
        },
    )
    assert update_response.status_code == 200
    assert update_response.json()['title'] == 'Admin Song Updated'
    assert update_response.json()['versions'][0]['content'] == '[D] updated lyrics'
    assert AdminAuditLog.objects.filter(action='song.update').count() == 1

    delete_response = client.delete(
        f'/api/v2/admin/songs/{song_id}',
        headers=admin_headers(raw),
    )
    assert delete_response.status_code == 204
    song.refresh_from_db()
    assert song.deleted_at is not None
    assert CatalogChange.objects.filter(entity_type='song', operation='delete').count() == 1
    assert AdminAuditLog.objects.filter(action='song.delete').count() == 1


@pytest.mark.django_db(transaction=True)
def test_admin_artist_rename_updates_song_payloads():
    raw = make_admin_token(['songs:write', 'artists:write'])
    client = TestClient(create_fastapi_app())
    artist = Artist.objects.create(name='Old Name')
    song = Song.objects.create(title='Song')
    song.artists.add(artist)
    song.versions.create(version_number=1, is_default=True, content='lyrics')

    response = client.put(
        f'/api/v2/admin/artists/{artist.id}',
        headers=admin_headers(raw),
        json={'name': 'New Name'},
    )
    assert response.status_code == 200
    artist.refresh_from_db()
    assert artist.name == 'New Name'
    assert CatalogChange.objects.filter(entity_type='artist', operation='upsert').count() == 1
    assert CatalogChange.objects.filter(entity_type='song', operation='upsert').count() == 1


@pytest.mark.django_db(transaction=True)
def test_admin_proposal_review_flow():
    public_client = TestClient(create_fastapi_app())
    public_headers = {'X-Songbook-Device-Id': DEVICE_ID}
    response = public_client.post('/api/v2/proposals', headers=public_headers, json={
        'title': 'Proposal',
        'artist': 'Artist A',
        'content': '[C] proposal',
        'metadata': {'chords_notation': 1, 'author': 'Author'},
    })
    assert response.status_code == 201
    proposal_id = response.json()['id']

    raw = make_admin_token(['proposals:review'])
    client = TestClient(create_fastapi_app())

    listed = client.get('/api/v2/admin/proposals', headers=admin_headers(raw))
    assert listed.status_code == 200
    assert len(listed.json()['proposals']) == 1
    assert listed.json()['proposals'][0]['submitted_by'] == DEVICE_ID

    approved = client.post(
        f'/api/v2/admin/proposals/{proposal_id}/approve',
        headers=admin_headers(raw),
        json={},
    )
    assert approved.status_code == 200
    assert approved.json()['status'] == 'approved'
    proposal = SongProposal.objects.get(id=proposal_id)
    assert proposal.status == 'approved'
    assert Song.objects.filter(title='Proposal').exists()
    assert CatalogChange.objects.filter(entity_type='song', operation='upsert').count() == 1
    assert AdminAuditLog.objects.filter(action='proposal.approve').count() == 1

    second = public_client.post('/api/v2/proposals', headers=public_headers, json={
        'title': 'Rejected',
    })
    second_id = second.json()['id']
    rejected = client.post(
        f'/api/v2/admin/proposals/{second_id}/reject',
        headers=admin_headers(raw),
    )
    assert rejected.status_code == 200
    assert rejected.json()['status'] == 'rejected'

    third = public_client.post('/api/v2/proposals', headers=public_headers, json={
        'title': 'Deleted',
    })
    third_id = third.json()['id']
    deleted = client.delete(
        f'/api/v2/admin/proposals/{third_id}',
        headers=admin_headers(raw),
    )
    assert deleted.status_code == 204
    assert not SongProposal.objects.filter(id=third_id).exists()


@pytest.mark.django_db(transaction=True)
def test_admin_approval_appends_version_to_original_song():
    original = Song.objects.create(title='Original')
    original.versions.create(
        version_number=1,
        is_default=True,
        language='en',
        content='old lyrics',
    )

    public_client = TestClient(create_fastapi_app())
    proposal = public_client.post(
        '/api/v2/proposals',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={
            'title': 'Original',
            'content': 'new lyrics',
            'original_song_id': str(original.id),
        },
    )
    assert proposal.status_code == 201

    raw = make_admin_token(['proposals:review'])
    client = TestClient(create_fastapi_app())
    approved = client.post(
        f"/api/v2/admin/proposals/{proposal.json()['id']}/approve",
        headers=admin_headers(raw),
        json={},
    )
    assert approved.status_code == 200

    original.refresh_from_db()
    versions = list(original.versions.order_by('version_number'))
    assert len(versions) == 2
    assert versions[1].version_number == 2
    assert versions[1].is_default
    assert versions[1].content == 'new lyrics'


@pytest.mark.django_db(transaction=True)
def test_admin_feedback_reply_and_close():
    public_client = TestClient(create_fastapi_app())
    public_headers = {'X-Songbook-Device-Id': DEVICE_ID}
    thread_response = public_client.post('/api/v2/feedback/threads', headers=public_headers, json={
        'subject': 'Question',
        'message': 'Help',
        'category': 'bug',
        'metadata': {'app_version': '2.0.0', 'platform': 'web Android'},
    })
    thread_id = thread_response.json()['id']

    raw = make_admin_token(['feedback:reply'])
    client = TestClient(create_fastapi_app())

    listed = client.get('/api/v2/admin/feedback/threads', headers=admin_headers(raw))
    assert listed.status_code == 200
    assert listed.json()['threads'][0]['account_id'] == DEVICE_ID
    assert listed.json()['threads'][0]['category'] == 'bug'
    assert listed.json()['threads'][0]['metadata'] == {
        'app_version': '2.0.0',
        'platform': 'web Android',
    }

    reply = client.post(
        f'/api/v2/admin/feedback/{thread_id}/messages',
        headers=admin_headers(raw),
        json={'body': 'Here is the answer.'},
    )
    assert reply.status_code == 201
    assert reply.json()['author_type'] == 'admin'
    thread = FeedbackThread.objects.get(id=thread_id)
    assert thread.status == 'answered'

    detail = client.get(
        f'/api/v2/admin/feedback/threads/{thread_id}',
        headers=admin_headers(raw),
    )
    assert detail.status_code == 200
    assert len(detail.json()['messages']) == 2
    assert detail.json()['metadata'] == {
        'app_version': '2.0.0',
        'platform': 'web Android',
    }

    closed = client.post(
        f'/api/v2/admin/feedback/{thread_id}/close',
        headers=admin_headers(raw),
    )
    assert closed.status_code == 200
    assert closed.json()['status'] == 'closed'
    assert AdminAuditLog.objects.filter(action='feedback.reply').count() == 1
    assert AdminAuditLog.objects.filter(action='feedback.close').count() == 1


@pytest.mark.django_db(transaction=True)
def test_admin_write_requires_correct_scope():
    raw = make_admin_token(['feedback:reply'])
    client = TestClient(create_fastapi_app())

    response = client.post(
        '/api/v2/admin/artists',
        headers=admin_headers(raw),
        json={'name': 'Not Allowed'},
    )
    assert response.status_code == 401
    assert not Artist.objects.filter(name='Not Allowed').exists()


@pytest.mark.django_db(transaction=True)
def test_admin_song_and_proposal_key_and_capo_metadata():
    raw = make_admin_token(['songs:write', 'proposals:review'])
    client = TestClient(create_fastapi_app())

    # Valid key (0..11) and capo (1..12) stored in SongVersion metadata.
    create_response = client.post(
        '/api/v2/admin/songs',
        headers=admin_headers(raw),
        json={
            'title': 'Key & Capo Song',
            'versions': [
                {
                    'version_number': 1,
                    'is_default': True,
                    'language': 'en',
                    'content': '[G]Hello [Em]world',
                    'metadata': {'chords_notation': 3, 'key': 7, 'capo': 2},
                },
            ],
        },
    )
    assert create_response.status_code == 201
    body = create_response.json()
    assert body['versions'][0]['metadata']['key'] == 7
    assert body['versions'][0]['metadata']['capo'] == 2

    # Invalid key (>11, bool, or str) and invalid capo (>12 or <0) rejected.
    for bad_meta in [
        {'key': 12},
        {'key': -1},
        {'key': 'C'},
        {'key': True},
        {'capo': 13},
        {'capo': -1},
        {'capo': '2'},
        {'capo': False},
    ]:
        bad_resp = client.post(
            '/api/v2/admin/songs',
            headers=admin_headers(raw),
            json={
                'title': 'Bad Meta Song',
                'versions': [{'content': '[C]test', 'metadata': bad_meta}],
            },
        )
        assert bad_resp.status_code == 400, f'Expected 400 for {bad_meta}, got {bad_resp.status_code}'

    # Proposal with key & capo preserves them in SongVersion.metadata upon approval.
    prop_resp = client.post(
        '/api/v2/proposals',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={
            'title': 'Proposed Key Song',
            'content': '[C]test [Am]song',
            'metadata': {'key': 0, 'capo': 3, 'author': 'Someone'},
        },
    )
    assert prop_resp.status_code == 201
    prop_id = prop_resp.json()['id']

    approve_resp = client.post(
        f'/api/v2/admin/proposals/{prop_id}/approve',
        headers=admin_headers(raw),
        json={},
    )
    assert approve_resp.status_code == 200
    approved_song = Song.objects.get(title='Proposed Key Song')
    assert approved_song.metadata.get('author') == 'Someone'
    ver = approved_song.versions.get()
    assert ver.metadata.get('key') == 0
    assert ver.metadata.get('capo') == 3


@pytest.mark.django_db(transaction=True)
def test_admin_song_update_history_and_revert():
    raw = make_admin_token(['songs:write'])
    client = TestClient(create_fastapi_app())

    created = client.post(
        '/api/v2/admin/songs',
        headers=admin_headers(raw),
        json={
            'title': 'History Song',
            'change_note': 'Initial publish',
            'versions': [{'is_default': True, 'language': 'en', 'content': '[C]Line 1'}],
        },
    )
    assert created.status_code == 201
    song_id = created.json()['id']
    ver_id = created.json()['versions'][0]['id']

    updated = client.put(
        f'/api/v2/admin/songs/{song_id}',
        headers=admin_headers(raw),
        json={
            'title': 'History Song Fixed',
            'change_note': 'Fixed chords in chorus',
            'versions': [
                {
                    'id': ver_id,
                    'version_number': 1,
                    'is_default': True,
                    'language': 'en',
                    'content': '[G]Line 1 fixed',
                },
            ],
        },
    )
    assert updated.status_code == 200
    assert updated.json()['title'] == 'History Song Fixed'

    history_resp = client.get(
        f'/api/v2/admin/songs/{song_id}/history',
        headers=admin_headers(raw),
    )
    assert history_resp.status_code == 200
    entries = history_resp.json()['entries']
    assert len(entries) == 2
    latest = entries[0]
    assert latest['action'] == 'update'
    assert latest['change_note'] == 'Fixed chords in chorus'
    assert latest['catalog_revision'] is not None
    assert latest['before_snapshot']['title'] == 'History Song'
    assert latest['after_snapshot']['title'] == 'History Song Fixed'

    reverted = client.post(
        f"/api/v2/admin/songs/{song_id}/revert/{latest['id']}",
        headers=admin_headers(raw),
        json={'target': 'before', 'change_note': 'Undo bad edit'},
    )
    assert reverted.status_code == 200
    assert reverted.json()['title'] == 'History Song'
    assert reverted.json()['versions'][0]['content'] == '[C]Line 1'

    history_after = client.get(
        f'/api/v2/admin/songs/{song_id}/history',
        headers=admin_headers(raw),
    )
    assert len(history_after.json()['entries']) == 3
    assert history_after.json()['entries'][0]['action'] == 'revert'


@pytest.mark.django_db(transaction=True)
def test_admin_proposal_edit_approve_reject_and_song_request_fulfill():
    existing_artist = Artist.objects.create(name='Dżem')
    raw = make_admin_token(['songs:write', 'proposals:review'])
    client = TestClient(create_fastapi_app())
    pub_headers = {'X-Songbook-Device-Id': DEVICE_ID}

    # User submits proposal with unpolished lyrics and diacritic-free artist spelling.
    prop = client.post(
        '/api/v2/proposals',
        headers=pub_headers,
        json={
            'title': 'Whisky',
            'artist': 'Dzem',
            'content': '[A]Bad chord draft',
            'language': 'pl',
        },
    )
    assert prop.status_code == 201
    prop_id = prop.json()['id']

    # Admin saves draft edits + reviewer note before approving.
    draft = client.put(
        f'/api/v2/admin/proposals/{prop_id}',
        headers=admin_headers(raw),
        json={
            'content': '[A]Polished [E]draft',
            'reviewer_note': 'Cleaned up brackets',
        },
    )
    assert draft.status_code == 200
    assert draft.json()['content'] == '[A]Polished [E]draft'
    assert draft.json()['reviewer_note'] == 'Cleaned up brackets'

    # Approve with content override & diacritic-insensitive artist matching (reuses existing Dżem!).
    approved = client.post(
        f'/api/v2/admin/proposals/{prop_id}/approve',
        headers=admin_headers(raw),
        json={
            'content': '[A]Final [D]published [E]lyrics',
            'artist': 'Dzem',
            'reviewer_note': 'Published to catalog!',
        },
    )
    assert approved.status_code == 200
    assert approved.json()['status'] == 'approved'
    assert approved.json()['reviewer_note'] == 'Published to catalog!'

    assert Artist.objects.count() == 1
    published = Song.objects.get(title='Whisky')
    assert list(published.artists.values_list('id', flat=True)) == [existing_artist.id]
    assert published.default_version.content == '[A]Final [D]published [E]lyrics'
    assert published.update_history.filter(action='approve_proposal').count() == 1

    # Reject with reviewer note is visible to submitter in own proposals.
    prop2 = client.post(
        '/api/v2/proposals',
        headers=pub_headers,
        json={'title': 'Incomplete', 'content': 'no chords'},
    )
    prop2_id = prop2.json()['id']
    rejected = client.post(
        f'/api/v2/admin/proposals/{prop2_id}/reject',
        headers=admin_headers(raw),
        json={'reviewer_note': 'Please add chords in [brackets].'},
    )
    assert rejected.status_code == 200
    assert rejected.json()['reviewer_note'] == 'Please add chords in [brackets].'

    own = client.get('/api/v2/accounts/me/proposals', headers=pub_headers)
    by_id = {p['id']: p for p in own.json()['proposals']}
    assert by_id[prop2_id]['reviewer_note'] == 'Please add chords in [brackets].'

    # Missing song request can be fulfilled automatically on create_song or updated directly.
    req = client.post(
        '/api/v2/song-requests',
        headers=pub_headers,
        json={'title': 'Requested Ballad', 'artist': 'Dżem'},
    )
    assert req.status_code == 201
    req_id = req.json()['id']

    created = client.post(
        '/api/v2/admin/songs',
        headers=admin_headers(raw),
        json={
            'title': 'Requested Ballad',
            'artist_ids': [str(existing_artist.id)],
            'fulfill_request_id': req_id,
            'versions': [{'is_default': True, 'language': 'pl', 'content': '[Em]Ballad'}],
        },
    )
    assert created.status_code == 201

    req_list = client.get('/api/v2/admin/song-requests', headers=admin_headers(raw))
    assert req_list.json()['requests'][0]['status'] == 'fulfilled'

    dismissed = client.put(
        f'/api/v2/admin/song-requests/{req_id}',
        headers=admin_headers(raw),
        json={'status': 'dismissed'},
    )
    assert dismissed.status_code == 200
    assert dismissed.json()['status'] == 'dismissed'


@pytest.mark.django_db(transaction=True)
def test_song_artists_preserve_arbitrary_order_and_history_revert():
    raw = make_admin_token(['songs:write', 'artists:write'])
    client = TestClient(create_fastapi_app())

    alpha = client.post(
        '/api/v2/admin/artists',
        headers=admin_headers(raw),
        json={'name': 'Alpha Band'},
    ).json()
    zulu = client.post(
        '/api/v2/admin/artists',
        headers=admin_headers(raw),
        json={'name': 'Zulu Singer'},
    ).json()
    middle = client.post(
        '/api/v2/admin/artists',
        headers=admin_headers(raw),
        json={'name': 'Middle Guest'},
    ).json()

    created = client.post(
        '/api/v2/admin/songs',
        headers=admin_headers(raw),
        json={
            'title': 'Ordered Duet',
            'artist_ids': [zulu['id'], alpha['id'], middle['id']],
            'versions': [{'is_default': True, 'language': 'en', 'content': '[C]Duet'}],
        },
    )
    assert created.status_code == 201
    song_id = created.json()['id']
    assert [a['name'] for a in created.json()['artists']] == [
        'Zulu Singer',
        'Alpha Band',
        'Middle Guest',
    ]

    fetched = client.get(f'/api/v2/catalog/songs/{song_id}')
    assert fetched.status_code == 200
    assert [a['name'] for a in fetched.json()['artists']] == [
        'Zulu Singer',
        'Alpha Band',
        'Middle Guest',
    ]

    changes_before = CatalogChange.objects.filter(entity_type='song', entity_id=song_id).count()
    updated = client.put(
        f'/api/v2/admin/songs/{song_id}',
        headers=admin_headers(raw),
        json={
            'artist_ids': [middle['id'], zulu['id'], alpha['id']],
        },
    )
    assert updated.status_code == 200
    assert [a['name'] for a in updated.json()['artists']] == [
        'Middle Guest',
        'Zulu Singer',
        'Alpha Band',
    ]
    assert (
        CatalogChange.objects.filter(entity_type='song', entity_id=song_id).count()
        == changes_before + 1
    )

    history = client.get(
        f'/api/v2/admin/songs/{song_id}/history',
        headers=admin_headers(raw),
    ).json()['entries']
    reverted = client.post(
        f'/api/v2/admin/songs/{song_id}/revert/{history[0]["id"]}',
        headers=admin_headers(raw),
        json={'target': 'before'},
    )
    assert reverted.status_code == 200
    assert [a['name'] for a in reverted.json()['artists']] == [
        'Zulu Singer',
        'Alpha Band',
        'Middle Guest',
    ]

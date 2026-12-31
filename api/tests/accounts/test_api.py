import pytest
from fastapi.testclient import TestClient

from crude.module.cast.models import CastMember, CastSession
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.proposals.models import MissingSongRequest, MissingSongRequestVote, SongProposal
from crude.module.sync.models import EditorSession
from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'e' * 32


@pytest.mark.django_db(transaction=True)
def test_device_owned_data_endpoints_and_removed_account_routes():
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    assert client.post('/api/v2/accounts', headers=headers).status_code == 404
    assert client.get('/api/v2/accounts/me', headers=headers).status_code == 405
    assert client.patch('/api/v2/accounts/me', headers=headers, json={'display_name': 'X'}).status_code == 405

    proposal = client.post('/api/v2/proposals', headers=headers, json={
        'title': 'Proposed song',
    })
    assert proposal.status_code == 201

    feedback = client.post('/api/v2/feedback/threads', headers=headers, json={
        'subject': 'Question',
        'message': 'Why?',
    })
    assert feedback.status_code == 201
    thread = FeedbackThread.objects.get(id=feedback.json()['id'])
    FeedbackMessage.objects.create(
        thread=thread,
        author_type='admin',
        author_name='Owner',
        body='Because.',
    )

    proposals = client.get('/api/v2/accounts/me/proposals', headers=headers)
    assert proposals.status_code == 200
    assert len(proposals.json()['proposals']) == 1

    feedback_list = client.get('/api/v2/accounts/me/feedback', headers=headers)
    assert feedback_list.status_code == 200
    assert len(feedback_list.json()['threads']) == 1
    assert feedback_list.json()['unread_total'] == 1


@pytest.mark.django_db(transaction=True)
def test_delete_server_data_removes_all_device_rows():
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    client.post('/api/v2/proposals', headers=headers, json={'title': 'Proposal'})
    feedback = client.post('/api/v2/feedback/threads', headers=headers, json={
        'message': 'Feedback',
    })
    req = MissingSongRequest.objects.create(
        title='Missing',
        artist_name='Artist',
        normalized_title='missing',
        normalized_artist='artist',
    )
    MissingSongRequestVote.objects.create(song_request=req, device_id=DEVICE_ID)
    session = CastSession.objects.create(short_id='123456')
    CastMember.objects.create(
        private_device_id=DEVICE_ID,
        public_member_id='pub-1',
        name='Fox',
        type='owner',
        session=session,
    )
    EditorSession.objects.create(id=DEVICE_ID, current_hash='abc')

    assert SongProposal.objects.count() == 1
    assert FeedbackThread.objects.filter(id=feedback.json()['id']).exists()
    assert MissingSongRequestVote.objects.filter(device_id=DEVICE_ID).exists()
    assert CastMember.objects.filter(private_device_id=DEVICE_ID).exists()
    assert EditorSession.objects.filter(id=DEVICE_ID).exists()

    deleted = client.delete('/api/v2/accounts/me', headers=headers)
    assert deleted.status_code == 204

    assert SongProposal.objects.count() == 0
    assert FeedbackThread.objects.count() == 0
    assert FeedbackMessage.objects.count() == 0
    assert MissingSongRequestVote.objects.count() == 0
    assert CastMember.objects.count() == 0
    assert EditorSession.objects.count() == 0


@pytest.mark.django_db
def test_device_data_endpoints_require_device_id():
    client = TestClient(create_fastapi_app())

    assert client.delete('/api/v2/accounts/me').status_code == 401
    assert client.get('/api/v2/accounts/me/proposals').status_code == 401
    assert client.get('/api/v2/accounts/me/song-requests').status_code == 401
    assert client.get('/api/v2/accounts/me/feedback').status_code == 401

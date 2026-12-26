import pytest
from fastapi.testclient import TestClient

from crude.module.accounts.models import Account
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.proposals.models import SongProposal
from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'e' * 32


@pytest.mark.django_db(transaction=True)
def test_account_profile_and_owned_data():
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    created = client.post('/api/v2/accounts', headers=headers)
    assert created.status_code == 200
    assert created.json()['id'] == DEVICE_ID
    assert created.json()['proposal_count'] == 0
    assert created.json()['share_count'] == 0
    assert created.json()['unread_feedback_count'] == 0

    updated = client.patch('/api/v2/accounts/me', headers=headers, json={
        'display_name': 'Tester',
    })
    assert updated.status_code == 200
    assert updated.json()['display_name'] == 'Tester'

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

    me = client.get('/api/v2/accounts/me', headers=headers)
    assert me.status_code == 200
    body = me.json()
    assert body['display_name'] == 'Tester'
    assert body['proposal_count'] == 1
    assert body['share_count'] == 0
    assert body['unread_feedback_count'] == 1

    proposals = client.get('/api/v2/accounts/me/proposals', headers=headers)
    assert proposals.status_code == 200
    assert len(proposals.json()['proposals']) == 1

    feedback_list = client.get('/api/v2/accounts/me/feedback', headers=headers)
    assert feedback_list.status_code == 200
    assert len(feedback_list.json()['threads']) == 1


@pytest.mark.django_db(transaction=True)
def test_account_delete_cascades_owned_data():
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    client.post('/api/v2/proposals', headers=headers, json={'title': 'Proposal'})
    feedback = client.post('/api/v2/feedback/threads', headers=headers, json={
        'message': 'Feedback',
    })

    assert SongProposal.objects.count() == 1
    assert FeedbackThread.objects.filter(id=feedback.json()['id']).exists()

    deleted = client.delete('/api/v2/accounts/me', headers=headers)
    assert deleted.status_code == 204

    assert not Account.objects.filter(id=DEVICE_ID).exists()
    assert SongProposal.objects.count() == 0
    assert FeedbackThread.objects.count() == 0
    assert FeedbackMessage.objects.count() == 0


@pytest.mark.django_db
def test_account_endpoints_require_device_id():
    client = TestClient(create_fastapi_app())

    assert client.get('/api/v2/accounts/me').status_code == 401
    assert client.post('/api/v2/accounts').status_code == 401

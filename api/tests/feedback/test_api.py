import pytest
from fastapi.testclient import TestClient

from crude.module.accounts.models import Account
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'c' * 32
OTHER_DEVICE_ID = 'd' * 32


@pytest.mark.django_db(transaction=True)
def test_feedback_thread_lifecycle():
    client = TestClient(create_fastapi_app())

    created = client.post(
        '/api/v2/feedback/threads',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={
            'subject': 'Wrong chords',
            'message': 'The chords are wrong.',
            'category': 'Wrong chords',
            'metadata': {'app_version': '2.0.0', 'origin_id': 1},
        },
    )
    assert created.status_code == 201
    thread_id = created.json()['id']
    assert created.json()['status'] == 'open'

    thread = FeedbackThread.objects.get(id=thread_id)
    assert thread.account_id == DEVICE_ID
    assert thread.messages.count() == 1
    assert Account.objects.filter(id=DEVICE_ID).exists()

    FeedbackMessage.objects.create(
        thread=thread,
        author_type='admin',
        author_name='Owner',
        body='Thanks, fixed.',
    )
    thread.refresh_from_db()
    assert thread.status == 'answered'

    listed = client.get(
        '/api/v2/feedback/threads',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    )
    assert listed.status_code == 200
    body = listed.json()
    assert body['unread_total'] == 1
    assert body['threads'][0]['unread_count'] == 1
    assert body['threads'][0]['last_message_preview'] == 'Thanks, fixed.'

    detail = client.get(
        f'/api/v2/feedback/threads/{thread_id}',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    )
    assert detail.status_code == 200
    assert len(detail.json()['messages']) == 2

    read = client.post(
        f'/api/v2/feedback/threads/{thread_id}/read',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    )
    assert read.status_code == 200
    assert read.json()['updated'] == 1

    reply = client.post(
        f'/api/v2/feedback/threads/{thread_id}/messages',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'body': 'Confirmed, thank you.'},
    )
    assert reply.status_code == 201
    assert reply.json()['author_type'] == 'user'

    thread.refresh_from_db()
    assert thread.status == 'open'

    deleted = client.delete(
        f'/api/v2/feedback/threads/{thread_id}',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    )
    assert deleted.status_code == 204
    assert FeedbackThread.objects.count() == 0
    assert FeedbackMessage.objects.count() == 0


@pytest.mark.django_db(transaction=True)
def test_feedback_is_private_and_requires_device_id():
    client = TestClient(create_fastapi_app())

    missing = client.post('/api/v2/feedback/threads', json={
        'message': 'Hello',
    })
    assert missing.status_code == 401

    created = client.post(
        '/api/v2/feedback/threads',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
        json={'message': 'Hello'},
    )
    assert created.status_code == 201
    thread_id = created.json()['id']

    other = client.get(
        f'/api/v2/feedback/threads/{thread_id}',
        headers={'X-Songbook-Device-Id': OTHER_DEVICE_ID},
    )
    assert other.status_code == 404

    other_delete = client.delete(
        f'/api/v2/feedback/threads/{thread_id}',
        headers={'X-Songbook-Device-Id': OTHER_DEVICE_ID},
    )
    assert other_delete.status_code == 404


@pytest.mark.django_db(transaction=True)
def test_feedback_thread_list_pagination():
    client = TestClient(create_fastapi_app())

    for index in range(3):
        response = client.post(
            '/api/v2/feedback/threads',
            headers={'X-Songbook-Device-Id': DEVICE_ID},
            json={'subject': f'Thread {index}', 'message': f'Message {index}'},
        )
        assert response.status_code == 201

    first = client.get(
        '/api/v2/feedback/threads?limit=2',
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    ).json()
    assert len(first['threads']) == 2
    assert first['has_more'] is True

    second = client.get(
        f"/api/v2/feedback/threads?limit=2&cursor={first['next_cursor']}",
        headers={'X-Songbook-Device-Id': DEVICE_ID},
    ).json()
    assert len(second['threads']) == 1
    assert second['has_more'] is False

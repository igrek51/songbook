import pytest
from fastapi.testclient import TestClient

from crude.module.cast import models
from crude.module.cast.endpoint import AUTH_HEADER
from crude.server.fastapi import create_fastapi_app


@pytest.mark.django_db(transaction=True)
def test_cast_create_session():

    fastapi_app = create_fastapi_app(response_access_log=True)
    client = TestClient(fastapi_app)

    device_id = '0'*32

    response = client.post('/api/cast', json={'member_name': 'johny'},
                           headers={AUTH_HEADER: device_id})
    response.raise_for_status()

    sessions = list(models.CastSession.objects.all())
    assert len(sessions) == 1
    session_id = sessions[0].short_id
    assert len(sessions[0].members.all()) == 1
    member = sessions[0].members.first()
    assert member.name == 'johny'
    assert member.private_device_id == device_id
    public_member_id = member.public_member_id

    client.post(f'/api/cast/{session_id}/song', headers={AUTH_HEADER: device_id}, json={
        'id': '1',
        'title': 'Dogs',
        'artist': 'Pink Floyd',
        'content': 'Dogs etc.',
        'chords_notation_id': 1,
    }).raise_for_status()

    client.post(f'/api/cast/{session_id}/scroll', headers={AUTH_HEADER: device_id}, json={
        'view_start': 0,
        'view_end': 10.5,
        'visible_text': 'verse 1',
        'mode': 1,
        'scroll_fraction': 0.53,
    }).raise_for_status()

    response = client.get(f'/api/cast/{session_id}', headers={AUTH_HEADER: device_id}).json()
    assert response['short_id'] == session_id
    assert response['members'] == [
        {
            'public_member_id': public_member_id,
            'name': 'johny',
            'type': 'owner',
        }
    ]
    assert response['song'] == {
        'id': '1',
        'title': 'Dogs',
        'artist': 'Pink Floyd',
        'content': 'Dogs etc.',
        'chords_notation_id': 1,
        'chosen_by': public_member_id,
        'metadata': {},
    }
    assert response['scroll'] == {
        'view_start': 0,
        'view_end': 10.5,
        'visible_text': 'verse 1',
        'mode': 1,
        'scroll_fraction': 0.53,
    }
    assert response['chat_messages'] == []

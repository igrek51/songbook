import pytest
from fastapi.testclient import TestClient

from crude.server.fastapi import create_fastapi_app

DEVICE_ID = 'b4' * 16


@pytest.mark.django_db(transaction=True)
def test_cast_room_short_link_redirects_to_pwa():
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    created = client.post('/api/v2/cast', headers=headers, json={'member_name': 'Host'})
    assert created.status_code == 200
    short_id = created.json()['short_id']

    resp = client.get(f'/c/{short_id}', follow_redirects=False)
    assert resp.status_code == 302
    assert resp.headers['location'] == f'/app/#/cast/{short_id}'

    missing = client.get('/c/999999', follow_redirects=False)
    assert missing.status_code == 404

    bad = client.get('/c/bad!id', follow_redirects=False)
    assert bad.status_code == 404

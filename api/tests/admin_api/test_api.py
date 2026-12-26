from io import StringIO

import pytest
from django.core.management import call_command
from fastapi.testclient import TestClient

from crude.module.accounts.models import AdminToken
from crude.module.admin_api.auth import hash_admin_token
from crude.server.fastapi import create_fastapi_app
from crude.utils.time import now


def create_token(client, output: StringIO, **kwargs):
    call_command('create_admin_token', stdout=output, **kwargs)
    return output.getvalue().split('Token: ')[1].splitlines()[0]


@pytest.mark.django_db(transaction=True)
def test_create_admin_token_and_authenticate():
    output = StringIO()
    raw_token = create_token(
        None,
        output,
        name='android-admin',
        scopes='songs:write,proposals:review',
        expires_in='30d',
    )

    token = AdminToken.objects.get()
    assert token.name == 'android-admin'
    assert token.token_hash == hash_admin_token(raw_token)
    assert token.token_hash != raw_token
    assert token.token_prefix == raw_token[:8]
    assert token.scopes == ['songs:write', 'proposals:review']
    assert token.is_active()

    response = TestClient(create_fastapi_app()).get(
        '/api/v2/admin/me',
        headers={'X-Auth-Token': raw_token},
    )
    assert response.status_code == 200
    body = response.json()
    assert body['name'] == 'android-admin'
    assert body['scopes'] == ['songs:write', 'proposals:review']


@pytest.mark.django_db(transaction=True)
def test_admin_token_rejects_missing_invalid_expired_and_revoked():
    client = TestClient(create_fastapi_app())

    assert client.get('/api/v2/admin/me').status_code == 401
    assert client.get(
        '/api/v2/admin/me',
        headers={'X-Auth-Token': 'not-a-token'},
    ).status_code == 401

    expired_raw = 'expired-token'
    AdminToken.objects.create(
        name='expired',
        token_hash=hash_admin_token(expired_raw),
        token_prefix=expired_raw[:8],
        expires_at=now(),
    )
    assert client.get(
        '/api/v2/admin/me',
        headers={'X-Auth-Token': expired_raw},
    ).status_code == 401

    revoked_raw = 'revoked-token'
    AdminToken.objects.create(
        name='revoked',
        token_hash=hash_admin_token(revoked_raw),
        token_prefix=revoked_raw[:8],
        revoked_at=now(),
    )
    assert client.get(
        '/api/v2/admin/me',
        headers={'X-Auth-Token': revoked_raw},
    ).status_code == 401

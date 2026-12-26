import pytest
from types import SimpleNamespace
from fastapi.testclient import TestClient

from crude.module import rate_limits
from crude.module.accounts.models import AdminToken
from crude.module.admin_api.auth import hash_admin_token
from crude.server.errors import RateLimitError
from crude.server.fastapi import create_fastapi_app
from crude.utils import ip as ip_utils
from crude.utils import rate_limit as rate_limit_utils
from crude.utils.rate_limit import check_rate_limit, is_rate_limited
from crude.utils.time import now

DEVICE_ID = 'c1' * 16


def _make_request(peer_host: str | None, headers: dict[str, str] | None = None):
    return SimpleNamespace(
        client=SimpleNamespace(host=peer_host) if peer_host is not None else None,
        headers=headers or {},
    )


def test_check_rate_limit_raises_after_limit():
    check_rate_limit('unit-test', 2, 60)
    check_rate_limit('unit-test', 2, 60)

    with pytest.raises(RateLimitError):
        check_rate_limit('unit-test', 2, 60)


def test_rate_limit_prunes_expired_buckets(monkeypatch):
    clock = [100.0]
    monkeypatch.setattr(rate_limit_utils.time, 'monotonic', lambda: clock[0])

    check_rate_limit('ephemeral-1', 2, 10)
    check_rate_limit('ephemeral-2', 2, 10)
    assert len(rate_limit_utils._buckets) == 2

    # Advance past both window and sweep interval.
    clock[0] = 200.0
    assert is_rate_limited('nonexistent', 2, 10) is False
    assert rate_limit_utils._buckets == {}


def test_get_client_ip_proxy_trust_and_spoofing(monkeypatch):
    monkeypatch.delenv('TRUSTED_PROXY_IPS', raising=False)

    # Untrusted public peer cannot spoof X-Forwarded-For or X-Real-IP.
    untrusted = _make_request(
        '198.51.100.9',
        {'X-Forwarded-For': '203.0.113.1', 'X-Real-IP': '203.0.113.2'},
    )
    assert ip_utils.get_client_ip(untrusted) == '198.51.100.9'

    # Non-IP peer (e.g., Starlette TestClient) ignores forwarded headers.
    testclient = _make_request('testclient', {'X-Forwarded-For': '203.0.113.1'})
    assert ip_utils.get_client_ip(testclient) == 'testclient'

    # Trusted Docker bridge / loopback proxy takes rightmost untrusted hop.
    proxied = _make_request(
        '172.17.0.1',
        {'X-Forwarded-For': '1.2.3.4, 203.0.113.55, 172.17.0.1'},
    )
    assert ip_utils.get_client_ip(proxied) == '203.0.113.55'

    # Invalid rightmost XFF entry falls back safely rather than trusting spoofed left hop.
    invalid_xff = _make_request(
        '127.0.0.1',
        {'X-Forwarded-For': '203.0.113.9, not-an-ip'},
    )
    assert ip_utils.get_client_ip(invalid_xff) == '127.0.0.1'

    # Explicit TRUSTED_PROXY_IPS overrides default RFC1918 trust.
    monkeypatch.setenv('TRUSTED_PROXY_IPS', '127.0.0.1/32')
    no_longer_trusted = _make_request('172.17.0.1', {'X-Forwarded-For': '203.0.113.5'})
    assert ip_utils.get_client_ip(no_longer_trusted) == '172.17.0.1'


@pytest.mark.django_db(transaction=True)
def test_proposal_rate_limit(monkeypatch):
    monkeypatch.setattr(rate_limits, 'PROPOSALS', (1, 3600))
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    first = client.post('/api/v2/proposals', headers=headers, json={'title': 'First'})
    second = client.post('/api/v2/proposals', headers=headers, json={'title': 'Second'})

    assert first.status_code == 201
    assert second.status_code == 429
    assert second.json()['code'] == 'rate_limited'


@pytest.mark.django_db(transaction=True)
def test_ip_rate_limit_blocks_device_id_rotation(monkeypatch):
    monkeypatch.setattr(rate_limits, 'PROPOSALS_PER_IP', (2, 3600))
    monkeypatch.setattr(rate_limits, 'SONG_REQUESTS_PER_IP', (1, 3600))
    monkeypatch.setattr(rate_limits, 'FEEDBACK_THREADS_PER_IP', (1, 3600))
    client = TestClient(create_fastapi_app())

    # Rotating device IDs and spoofing X-Forwarded-For from TestClient still hits IP limit.
    assert client.post(
        '/api/v2/proposals',
        headers={'X-Songbook-Device-Id': '1' * 32, 'X-Forwarded-For': '203.0.113.1'},
        json={'title': 'P1'},
    ).status_code == 201
    assert client.post(
        '/api/v2/proposals',
        headers={'X-Songbook-Device-Id': '2' * 32, 'X-Forwarded-For': '203.0.113.2'},
        json={'title': 'P2'},
    ).status_code == 201
    assert client.post(
        '/api/v2/proposals',
        headers={'X-Songbook-Device-Id': '3' * 32, 'X-Forwarded-For': '203.0.113.3'},
        json={'title': 'P3'},
    ).status_code == 429

    assert client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': '4' * 32},
        json={'title': 'Song A', 'artist': 'Artist A'},
    ).status_code == 201
    assert client.post(
        '/api/v2/song-requests',
        headers={'X-Songbook-Device-Id': '5' * 32},
        json={'title': 'Song B', 'artist': 'Artist B'},
    ).status_code == 429

    assert client.post(
        '/api/v2/feedback/threads',
        headers={'X-Songbook-Device-Id': '6' * 32},
        json={'message': 'Hello 1'},
    ).status_code == 201
    assert client.post(
        '/api/v2/feedback/threads',
        headers={'X-Songbook-Device-Id': '7' * 32},
        json={'message': 'Hello 2'},
    ).status_code == 429


@pytest.mark.django_db(transaction=True)
def test_feedback_thread_rate_limit(monkeypatch):
    monkeypatch.setattr(rate_limits, 'FEEDBACK_THREADS', (1, 3600))
    client = TestClient(create_fastapi_app())
    headers = {'X-Songbook-Device-Id': DEVICE_ID}

    first = client.post('/api/v2/feedback/threads', headers=headers, json={'message': 'First'})
    second = client.post('/api/v2/feedback/threads', headers=headers, json={'message': 'Second'})

    assert first.status_code == 201
    assert second.status_code == 429


@pytest.mark.django_db(transaction=True)
def test_admin_auth_failure_rate_limit(monkeypatch):
    monkeypatch.setattr(rate_limits, 'ADMIN_AUTH_FAILURES', (2, 300))
    client = TestClient(create_fastapi_app())
    headers = {'X-Auth-Token': 'invalid'}

    assert client.get('/api/v2/admin/me', headers=headers).status_code == 401
    assert client.get('/api/v2/admin/me', headers=headers).status_code == 401
    limited = client.get('/api/v2/admin/me', headers=headers)

    assert limited.status_code == 429
    assert limited.json()['code'] == 'rate_limited'


@pytest.mark.django_db(transaction=True)
def test_valid_admin_auth_clears_failure_counter(monkeypatch):
    monkeypatch.setattr(rate_limits, 'ADMIN_AUTH_FAILURES', (2, 300))
    client = TestClient(create_fastapi_app())

    raw = 'valid-admin-token'
    AdminToken.objects.create(
        name='test',
        token_hash=hash_admin_token(raw),
        token_prefix=raw[:8],
        expires_at=now().replace(year=now().year + 1),
    )

    assert client.get('/api/v2/admin/me', headers={'X-Auth-Token': 'invalid'}).status_code == 401
    assert client.get('/api/v2/admin/me', headers={'X-Auth-Token': raw}).status_code == 200
    assert client.get('/api/v2/admin/me', headers={'X-Auth-Token': 'invalid'}).status_code == 401
    assert client.get('/api/v2/admin/me', headers={'X-Auth-Token': raw}).status_code == 200

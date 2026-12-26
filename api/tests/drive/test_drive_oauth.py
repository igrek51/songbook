from fastapi import FastAPI
from fastapi.testclient import TestClient

from crude.module.drive_oauth import endpoint as drive_oauth_endpoint
from crude.server.error_handler import register_error_handlers
from crude.utils.rate_limit import reset_rate_limits


class _FakeHttpxResponse:
    def __init__(self, status_code: int, payload: dict):
        self.status_code = status_code
        self._payload = payload

    def json(self):
        return self._payload


def _build_client() -> TestClient:
    app = FastAPI()
    register_error_handlers(app)
    drive_oauth_endpoint.setup_drive_oauth_endpoints(app)
    return TestClient(app)


def test_drive_oauth_config_disabled_when_env_missing(monkeypatch):
    reset_rate_limits()
    monkeypatch.delenv('GOOGLE_DRIVE_CLIENT_ID', raising=False)
    monkeypatch.delenv('GOOGLE_DRIVE_CLIENT_SECRET', raising=False)
    client = _build_client()

    resp = client.get('/api/v2/drive/oauth/config')
    assert resp.status_code == 200
    assert resp.json() == {'enabled': False, 'client_id': None}

    exch = client.post(
        '/api/v2/drive/oauth/exchange',
        json={
            'code': 'auth-code-1234',
            'code_verifier': 'a' * 43,
            'redirect_uri': 'https://songbook.igrek.dev/app/',
        },
    )
    assert exch.status_code == 503


def test_drive_oauth_exchange_and_refresh_stateless(monkeypatch):
    reset_rate_limits()
    monkeypatch.setenv('GOOGLE_DRIVE_CLIENT_ID', 'client-123.apps.googleusercontent.com')
    monkeypatch.setenv('GOOGLE_DRIVE_CLIENT_SECRET', 'super-secret-val')

    captured: list[dict] = []

    def _fake_post(url, data=None, timeout=None):
        captured.append({'url': url, 'data': dict(data or {})})
        if data['grant_type'] == 'authorization_code':
            return _FakeHttpxResponse(
                200,
                {
                    'access_token': 'ya29.fresh-access',
                    'refresh_token': '1//durable-refresh',
                    'expires_in': 3600,
                    'token_type': 'Bearer',
                    'scope': 'https://www.googleapis.com/auth/drive.file',
                },
            )
        return _FakeHttpxResponse(
            200,
            {
                'access_token': 'ya29.refreshed-access',
                'expires_in': 3599,
                'token_type': 'Bearer',
            },
        )

    monkeypatch.setattr(drive_oauth_endpoint.httpx, 'post', _fake_post)
    client = _build_client()

    cfg = client.get('/api/v2/drive/oauth/config')
    assert cfg.status_code == 200
    assert cfg.json() == {
        'enabled': True,
        'client_id': 'client-123.apps.googleusercontent.com',
    }

    # Disallowed redirect URI must be rejected.
    bad = client.post(
        '/api/v2/drive/oauth/exchange',
        json={
            'code': 'auth-code-1234',
            'code_verifier': 'v' * 43,
            'redirect_uri': 'https://evil.example.com/callback',
        },
    )
    assert bad.status_code == 400

    # Dedicated Web OAuth callback redirect is allowed.
    ok_web = client.post(
        '/api/v2/drive/oauth/exchange',
        json={
            'code': 'auth-code-web',
            'code_verifier': 'v' * 43,
            'redirect_uri': 'https://songbook.igrek.dev/oauth/web/',
        },
    )
    assert ok_web.status_code == 200
    assert ok_web.json()['access_token'] == 'ya29.fresh-access'

    # Legacy Web redirect remains allowed during cutover.
    ok = client.post(
        '/api/v2/drive/oauth/exchange',
        json={
            'code': 'auth-code-1234',
            'code_verifier': 'v' * 43,
            'redirect_uri': 'https://songbook.igrek.dev/app/',
        },
    )
    assert ok.status_code == 200
    assert ok.json()['access_token'] == 'ya29.fresh-access'
    assert ok.json()['refresh_token'] == '1//durable-refresh'
    assert captured[0]['data']['client_secret'] == 'super-secret-val'

    # Dedicated Android App Link callback redirect is also allowed.
    ok_android = client.post(
        '/api/v2/drive/oauth/exchange',
        json={
            'code': 'auth-code-android',
            'code_verifier': 'v' * 43,
            'redirect_uri': 'https://songbook.igrek.dev/oauth/android',
        },
    )
    assert ok_android.status_code == 200
    assert ok_android.json()['access_token'] == 'ya29.fresh-access'

    # Refresh token returns fresh access token cleanly.
    refreshed = client.post(
        '/api/v2/drive/oauth/refresh',
        json={'refresh_token': '1//durable-refresh'},
    )
    assert refreshed.status_code == 200
    assert refreshed.json()['access_token'] == 'ya29.refreshed-access'
    assert captured[-1]['data']['grant_type'] == 'refresh_token'


class _FakeStreamResponse:
    def __init__(self, status_code: int, chunks: list[bytes]):
        self.status_code = status_code
        self._chunks = chunks

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def iter_bytes(self, chunk_size: int = 16384):
        for chunk in self._chunks:
            yield chunk


class _FakeStreamClient:
    def __init__(self, response: _FakeStreamResponse, captured: list[dict]):
        self._response = response
        self._captured = captured

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def stream(self, method: str, url: str, params=None):
        self._captured.append({'method': method, 'url': url, 'params': dict(params or {})})
        return self._response


def test_drive_public_share_relay_valid_and_guardrails(monkeypatch):
    reset_rate_limits()
    client = _build_client()

    # Invalid file_id format rejected
    bad_id = client.get('/api/v2/drive/public/short')
    assert bad_id.status_code == 400

    # Valid public SB1 payload
    captured: list[dict] = []
    monkeypatch.setattr(
        drive_oauth_endpoint.httpx,
        'Client',
        lambda **kwargs: _FakeStreamClient(
            _FakeStreamResponse(200, [b'SB1:eJxLTEpOSU0CAA', b'9WAy4\n']),
            captured,
        ),
    )
    ok = client.get('/api/v2/drive/public/1AbCdEfGhIjKlMnOpQrStUvWxYz012345')
    assert ok.status_code == 200
    assert ok.json() == {
        'file_id': '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
        'payload': 'SB1:eJxLTEpOSU0CAA9WAy4',
    }
    assert ok.headers.get('cache-control') == 'public, max-age=300'
    assert captured[0]['params'] == {
        'export': 'download',
        'id': '1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
    }

    # Non-SB1 content (e.g. Google login HTML for private file) rejected with 404
    monkeypatch.setattr(
        drive_oauth_endpoint.httpx,
        'Client',
        lambda **kwargs: _FakeStreamClient(
            _FakeStreamResponse(200, [b'<!doctype html><html>Sign in</html>']),
            captured,
        ),
    )
    private_resp = client.get('/api/v2/drive/public/1AbCdEfGhIjKlMnOpQrStUvWxYz012345')
    assert private_resp.status_code == 404

    # Oversized payload (>512 KB) rejected with 413
    monkeypatch.setattr(
        drive_oauth_endpoint.httpx,
        'Client',
        lambda **kwargs: _FakeStreamClient(
            _FakeStreamResponse(200, [b'SB1:' + b'A' * (600 * 1024)]),
            captured,
        ),
    )
    too_big = client.get('/api/v2/drive/public/1AbCdEfGhIjKlMnOpQrStUvWxYz012345')
    assert too_big.status_code == 413

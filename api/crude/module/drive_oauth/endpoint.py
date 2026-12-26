import os
import re
from urllib.parse import urlparse

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
import httpx
from pydantic import BaseModel, Field

from crude.server.errors import ValidationError
from crude.utils.ip import get_client_ip
from crude.utils.rate_limit import check_rate_limit

GOOGLE_TOKEN_ENDPOINT = 'https://oauth2.googleapis.com/token'
GOOGLE_DRIVE_PUBLIC_DOWNLOAD_URL = 'https://drive.google.com/uc'
DRIVE_FILE_ID_RE = re.compile(r'^[A-Za-z0-9_-]{10,80}$')
MAX_PUBLIC_SHARE_BYTES = 512 * 1024
SB1_PREFIX = 'SB1:'
DEFAULT_ALLOWED_REDIRECT_URLS = (
    'https://songbook.igrek.dev/oauth/web/',
    'https://songbook.igrek.dev/oauth/web',
    'https://songbook.igrek.dev/app/',
    'https://songbook.igrek.dev/app',
    'https://songbook.igrek.dev/oauth/android',
    'https://songbook.igrek.dev/oauth/android/',
)


class DriveOAuthConfigResponse(BaseModel):
    enabled: bool
    client_id: str | None = None


class DriveOAuthExchangeRequest(BaseModel):
    code: str = Field(..., min_length=4, max_length=2048)
    code_verifier: str = Field(..., min_length=32, max_length=256)
    redirect_uri: str = Field(..., min_length=8, max_length=512)


class DriveOAuthRefreshRequest(BaseModel):
    refresh_token: str = Field(..., min_length=8, max_length=2048)


class DriveOAuthTokenResponse(BaseModel):
    access_token: str
    expires_in: int = 3600
    refresh_token: str | None = None
    token_type: str = 'Bearer'
    scope: str | None = None


def _get_credentials() -> tuple[str, str]:
    client_id = os.environ.get('GOOGLE_DRIVE_CLIENT_ID', '').strip()
    client_secret = os.environ.get('GOOGLE_DRIVE_CLIENT_SECRET', '').strip()
    return client_id, client_secret


def _is_allowed_redirect_uri(redirect_uri: str) -> bool:
    uri = redirect_uri.strip()
    extra = [
        item.strip()
        for item in os.environ.get('GOOGLE_DRIVE_REDIRECT_ALLOWLIST', '').split(',')
        if item.strip()
    ]
    if uri in DEFAULT_ALLOWED_REDIRECT_URLS or uri in extra:
        return True
    parsed = urlparse(uri)
    if parsed.scheme == 'http' and parsed.hostname in ('127.0.0.1', 'localhost'):
        return True
    return False


def _post_google_token(form_data: dict[str, str]) -> DriveOAuthTokenResponse:
    try:
        resp = httpx.post(GOOGLE_TOKEN_ENDPOINT, data=form_data, timeout=15.0)
    except httpx.HTTPError as exc:
        raise HTTPException(
            status_code=502,
            detail={'code': 'upstream_error', 'message': f'Google token endpoint unreachable: {exc}'},
        ) from exc

    if resp.status_code >= 400:
        detail_msg = 'Google OAuth token request failed'
        try:
            err_body = resp.json()
            if isinstance(err_body, dict):
                detail_msg = (
                    err_body.get('error_description')
                    or err_body.get('error')
                    or detail_msg
                )
        except Exception:
            pass
        raise HTTPException(
            status_code=400 if resp.status_code < 500 else 502,
            detail={'code': 'oauth_error', 'message': str(detail_msg)},
        )

    data = resp.json()
    access_token = data.get('access_token')
    if not isinstance(access_token, str) or not access_token:
        raise HTTPException(
            status_code=502,
            detail={'code': 'oauth_error', 'message': 'Missing access_token in Google response'},
        )
    return DriveOAuthTokenResponse(
        access_token=access_token,
        expires_in=int(data.get('expires_in') or 3600),
        refresh_token=data.get('refresh_token'),
        token_type=str(data.get('token_type') or 'Bearer'),
        scope=data.get('scope'),
    )


def _fetch_public_drive_sb1(file_id: str) -> str:
    """Fetch a public 'anyone with the link' Songbook share file from Google Drive.

    Enforces a strict 512 KB cap and mandatory 'SB1:' payload prefix so this
    stateless CORS relay can never be abused as an open proxy for arbitrary files.
    """
    params = {'export': 'download', 'id': file_id}
    raw_chunks: list[bytes] = []
    total = 0
    try:
        with httpx.Client(follow_redirects=True, timeout=15.0) as client:
            with client.stream('GET', GOOGLE_DRIVE_PUBLIC_DOWNLOAD_URL, params=params) as resp:
                if resp.status_code in (401, 403, 404):
                    raise HTTPException(
                        status_code=404,
                        detail={
                            'code': 'share_not_found',
                            'message': 'Shared file not found or not publicly readable on Google Drive',
                        },
                    )
                if resp.status_code >= 400:
                    raise HTTPException(
                        status_code=502,
                        detail={
                            'code': 'upstream_error',
                            'message': f'Google Drive returned HTTP {resp.status_code}',
                        },
                    )
                for chunk in resp.iter_bytes(chunk_size=16384):
                    total += len(chunk)
                    if total > MAX_PUBLIC_SHARE_BYTES:
                        raise HTTPException(
                            status_code=413,
                            detail={
                                'code': 'payload_too_large',
                                'message': 'Shared file exceeds the 512 KB limit',
                            },
                        )
                    raw_chunks.append(chunk)
    except HTTPException:
        raise
    except httpx.HTTPError as exc:
        raise HTTPException(
            status_code=502,
            detail={
                'code': 'upstream_error',
                'message': f'Google Drive download failed: {exc}',
            },
        ) from exc

    try:
        payload = b''.join(raw_chunks).decode('utf-8').strip()
    except UnicodeDecodeError as exc:
        raise HTTPException(
            status_code=422,
            detail={
                'code': 'invalid_share_payload',
                'message': 'Shared file is not valid UTF-8 Songbook share data',
            },
        ) from exc

    if not payload.startswith(SB1_PREFIX):
        raise HTTPException(
            status_code=404,
            detail={
                'code': 'share_not_found',
                'message': 'Shared file is private, deleted, or not a valid Songbook share',
            },
        )
    return payload


def setup_drive_oauth_endpoints(app: FastAPI):
    """Stateless Google Drive OAuth2 PKCE exchange & refresh proxy.

    Holds GOOGLE_DRIVE_CLIENT_SECRET in process env so Web PWA, Android, and
    Linux clients can obtain durable refresh tokens while storing zero user
    data or tokens on the Songbook server.
    """

    @app.get(
        '/api/v2/drive/oauth/config',
        response_model=DriveOAuthConfigResponse,
        tags=['drive-v2'],
    )
    def _drive_oauth_config() -> DriveOAuthConfigResponse:
        client_id, client_secret = _get_credentials()
        if not client_id or not client_secret:
            return DriveOAuthConfigResponse(enabled=False, client_id=None)
        return DriveOAuthConfigResponse(enabled=True, client_id=client_id)

    @app.post(
        '/api/v2/drive/oauth/exchange',
        response_model=DriveOAuthTokenResponse,
        tags=['drive-v2'],
    )
    def _drive_oauth_exchange(
        payload: DriveOAuthExchangeRequest,
        request: Request,
    ) -> DriveOAuthTokenResponse:
        check_rate_limit(f'drive-oauth-exchange:{get_client_ip(request) or "unknown"}', 30, 600)
        client_id, client_secret = _get_credentials()
        if not client_id or not client_secret:
            raise HTTPException(
                status_code=503,
                detail={'code': 'drive_oauth_unconfigured', 'message': 'Google Drive OAuth is not configured on this server'},
            )
        if not _is_allowed_redirect_uri(payload.redirect_uri):
            raise ValidationError('Redirect URI is not allowed')

        return _post_google_token({
            'client_id': client_id,
            'client_secret': client_secret,
            'code': payload.code.strip(),
            'code_verifier': payload.code_verifier.strip(),
            'redirect_uri': payload.redirect_uri.strip(),
            'grant_type': 'authorization_code',
        })

    @app.post(
        '/api/v2/drive/oauth/refresh',
        response_model=DriveOAuthTokenResponse,
        tags=['drive-v2'],
    )
    def _drive_oauth_refresh(
        payload: DriveOAuthRefreshRequest,
        request: Request,
    ) -> DriveOAuthTokenResponse:
        check_rate_limit(f'drive-oauth-refresh:{get_client_ip(request) or "unknown"}', 60, 600)
        client_id, client_secret = _get_credentials()
        if not client_id or not client_secret:
            raise HTTPException(
                status_code=503,
                detail={'code': 'drive_oauth_unconfigured', 'message': 'Google Drive OAuth is not configured on this server'},
            )

        return _post_google_token({
            'client_id': client_id,
            'client_secret': client_secret,
            'refresh_token': payload.refresh_token.strip(),
            'grant_type': 'refresh_token',
        })

    @app.get(
        '/api/v2/drive/public/{file_id}',
        tags=['drive-v2'],
    )
    def _drive_public_share_relay(file_id: str, request: Request) -> JSONResponse:
        """Stateless Web PWA CORS relay for public Google Drive SB1 share files."""
        check_rate_limit(f'drive-public-relay:{get_client_ip(request) or "unknown"}', 120, 600)
        if not DRIVE_FILE_ID_RE.match(file_id):
            raise ValidationError('Invalid Google Drive file ID')
        payload = _fetch_public_drive_sb1(file_id)
        return JSONResponse(
            content={'file_id': file_id, 'payload': payload},
            headers={'Cache-Control': 'public, max-age=300'},
        )

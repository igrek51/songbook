import hashlib

from fastapi import Request

from crude.module import rate_limits
from crude.module.accounts.models import AdminToken
from crude.server.errors import RateLimitError, UnauthorizedError
from crude.utils.ip import get_client_ip
from crude.utils.rate_limit import clear_rate_limit, is_rate_limited, record_rate_limit_hit
from crude.utils.time import now

ADMIN_AUTH_HEADER = 'X-Auth-Token'


def hash_admin_token(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode('utf-8')).hexdigest()


def require_admin_token(request: Request, scope: str | None = None) -> AdminToken:
    limit, window = rate_limits.ADMIN_AUTH_FAILURES
    rate_limit_key = f'admin-auth:{get_client_ip(request) or "unknown"}'
    if is_rate_limited(rate_limit_key, limit, window):
        raise RateLimitError('Too many failed admin authentication attempts')

    raw_token = (request.headers.get(ADMIN_AUTH_HEADER) or '').strip()
    if not raw_token:
        record_rate_limit_hit(rate_limit_key, window)
        raise UnauthorizedError(f'admin token not found in a header {ADMIN_AUTH_HEADER}')

    token = AdminToken.objects.filter(token_hash=hash_admin_token(raw_token)).first()
    if token is None or not token.is_active():
        record_rate_limit_hit(rate_limit_key, window)
        raise UnauthorizedError('invalid or expired admin token')
    if scope and not token.has_scope(scope):
        raise UnauthorizedError(f'admin token is missing scope {scope}')

    clear_rate_limit(rate_limit_key)
    AdminToken.objects.filter(pk=token.pk).update(last_used_at=now())
    token.last_used_at = now()
    return token

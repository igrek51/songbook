import uuid

from fastapi import Request

from crude.module.accounts.models import Account
from crude.server.errors import UnauthorizedError
from crude.utils.time import now

AUTH_HEADER = 'X-Songbook-Device-Id'


def require_device_id(request: Request) -> str:
    device_id = (request.headers.get(AUTH_HEADER) or '').strip()
    if not device_id:
        raise UnauthorizedError(f'auth token not found in a header {AUTH_HEADER}')
    try:
        uuid.UUID(device_id)
    except ValueError:
        raise UnauthorizedError('auth token is not a valid UUID')
    return device_id


def get_or_create_account(device_id: str) -> Account:
    account, _ = Account.objects.get_or_create(id=device_id)
    Account.objects.filter(pk=device_id).update(last_seen_at=now())
    account.last_seen_at = now()
    return account


def require_account(request: Request) -> Account:
    return get_or_create_account(require_device_id(request))


def get_optional_account(request: Request) -> Account | None:
    if not request.headers.get(AUTH_HEADER):
        return None
    return get_or_create_account(require_device_id(request))

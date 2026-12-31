import uuid

from fastapi import Request

from crude.server.errors import UnauthorizedError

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


def get_optional_device_id(request: Request) -> str | None:
    if not request.headers.get(AUTH_HEADER):
        return None
    return require_device_id(request)

import base64
import json
from typing import Any

from crude.server.errors import ValidationError


def encode_cursor(payload: dict[str, Any]) -> str:
    raw = json.dumps(payload, separators=(',', ':')).encode('utf-8')
    return base64.urlsafe_b64encode(raw).decode('ascii').rstrip('=')


def decode_cursor(cursor: str | None) -> dict[str, Any]:
    if not cursor:
        return {}
    try:
        padding = '=' * (-len(cursor) % 4)
        raw = base64.urlsafe_b64decode(cursor + padding)
        payload = json.loads(raw)
        if not isinstance(payload, dict):
            raise ValueError('cursor payload is not an object')
        return payload
    except (ValueError, TypeError, json.JSONDecodeError):
        raise ValidationError('Invalid cursor')


def get_offset(cursor: str | None) -> int:
    payload = decode_cursor(cursor)
    try:
        offset = int(payload.get('offset', 0))
    except (TypeError, ValueError):
        raise ValidationError('Invalid cursor')
    if offset < 0:
        raise ValidationError('Invalid cursor')
    return offset

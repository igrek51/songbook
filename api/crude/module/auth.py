AUTH_HEADER = 'X-Songbook-Device-Id'


def get_authorizations_methods() -> dict | None:
    if not AUTH_HEADER:
        return None
    return {
        'auth-token': {
            'type': 'apiKey',
            'in': 'header',
            'name': AUTH_HEADER,
        },
    }

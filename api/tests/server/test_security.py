import pytest
from django.core.exceptions import ImproperlyConfigured
from fastapi.testclient import TestClient

from crude.djangoapp import settings as django_settings
from crude.server.fastapi import create_fastapi_app


def test_dump_and_version_bump_routes_are_gone():
    client = TestClient(create_fastapi_app())

    assert client.get('/dump').status_code == 404
    assert client.get('/dump/').status_code == 404
    assert client.get('/songs/up').status_code == 404
    assert client.get('/songs/raw').status_code == 404


def test_django_settings_safe_defaults():
    assert django_settings.DEBUG is False
    assert '*' not in django_settings.ALLOWED_HOSTS
    assert 'songbook.igrek.dev' in django_settings.ALLOWED_HOSTS

    for bad_secret in (None, '', 'dev', 'changeme', 'secret', 'django-insecure-abc'):
        with pytest.raises(ImproperlyConfigured):
            django_settings._resolve_secret_key(False, bad_secret)

    assert django_settings._resolve_secret_key(True, None) == 'dev'
    assert django_settings._resolve_secret_key(False, 'strong-random-key-12345') == 'strong-random-key-12345'

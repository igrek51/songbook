import os
from pathlib import Path
import secrets
import sys
import warnings

from django.core.exceptions import ImproperlyConfigured
from django.utils.deprecation import RemovedInDjango50Warning


warnings.filterwarnings(action='ignore', category=RemovedInDjango50Warning)

BASE_DIR = Path(__file__).resolve().parent.parent

_INSECURE_SECRET_KEYS = {'', 'dev', 'changeme', 'secret', 'django-insecure-dev'}
_DEFAULT_ALLOWED_HOSTS = 'songbook.igrek.dev,localhost,127.0.0.1,testserver'


def _resolve_secret_key(
    debug: bool,
    raw_secret_key: str | None,
    *,
    allow_ephemeral_test_key: bool = False,
) -> str:
    value = (raw_secret_key or '').strip()
    if value and value.lower() not in _INSECURE_SECRET_KEYS and not value.startswith('django-insecure-'):
        return value
    if debug:
        return value or 'dev'
    if allow_ephemeral_test_key:
        # pytest-django imports DJANGO_SETTINGS_MODULE before conftest.py hooks run.
        return secrets.token_urlsafe(48)
    raise ImproperlyConfigured(
        'DJANGO_SECRET_KEY must be set to a strong non-default value when DEBUG is False'
    )


DEBUG = os.environ.get('DEBUG', 'false').lower() in {'true', 'yes', 'y', '1'}

SECRET_KEY = _resolve_secret_key(
    DEBUG,
    os.environ.get('DJANGO_SECRET_KEY'),
    allow_ephemeral_test_key=('pytest' in sys.modules),
)

ALLOWED_HOSTS = [
    host.strip()
    for host in os.environ.get('ALLOWED_HOSTS', _DEFAULT_ALLOWED_HOSTS).split(',')
    if host.strip()
]

CSRF_TRUSTED_ORIGINS = [
    'https://*.igrek.dev',
    'http://*.igrek.dev',
]

INSTALLED_APPS = [
    'crude.djangoapp.apps.DjangoAppConfig',
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',
]

MIDDLEWARE = [
    'django.middleware.security.SecurityMiddleware',
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
]

ROOT_URLCONF = 'crude.djangoapp.urls'

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.debug',
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
            ],
        },
    },
]

DATABASES = {
    'default': {
        'ENGINE': 'django.db.backends.sqlite3',
        'NAME': 'db/crude.sqlite',
    }
}

LANGUAGE_CODE = 'en-us'

TIME_ZONE = 'Europe/Warsaw'
USE_TZ = True

USE_I18N = True
USE_L10N = False

DATETIME_FORMAT = 'Y-m-d H:i:s'
DATE_FORMAT = 'Y-m-d'
TIME_FORMAT = 'H:i:s'
SHORT_DATE_FORMAT = 'Y-m-d'
SHORT_DATETIME_FORMAT = 'Y-m-d H:i:s'

STATIC_URL = '/static/'

LOGIN_URL = '/admin/login/'

if os.environ.get('DJANGO_CSRF_TRUSTED_ORIGIN'):
    CSRF_TRUSTED_ORIGINS = [
        os.environ.get('DJANGO_CSRF_TRUSTED_ORIGIN'),
    ]

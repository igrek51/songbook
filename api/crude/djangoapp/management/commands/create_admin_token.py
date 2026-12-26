import re
import secrets
from datetime import timedelta

from django.core.management.base import BaseCommand, CommandError

from crude.module.accounts.models import AdminToken
from crude.module.admin_api.auth import hash_admin_token
from crude.utils.time import now


def parse_expiry(value: str):
    if value.lower() in {'none', 'never', 'no'}:
        return None
    match = re.fullmatch(r'(\d+)([dh])', value.strip().lower())
    if not match:
        raise CommandError('Use --expires-in like 365d, 30d, 24h, or none')
    amount = int(match.group(1))
    unit = match.group(2)
    if unit == 'd':
        return now() + timedelta(days=amount)
    return now() + timedelta(hours=amount)


class Command(BaseCommand):
    help = 'Create a database-backed admin API token.'

    def add_arguments(self, parser):
        parser.add_argument('--name', required=True, help='Human-readable token name')
        parser.add_argument(
            '--scopes',
            default='',
            help='Comma-separated scopes, e.g. songs:write,artists:write,proposals:review,feedback:reply',
        )
        parser.add_argument(
            '--expires-in',
            default='365d',
            help='Expiry such as 365d, 30d, 24h, or none',
        )

    def handle(self, *args, **options):
        raw_token = secrets.token_urlsafe(32)
        scopes = [scope.strip() for scope in options['scopes'].split(',') if scope.strip()]
        token = AdminToken.objects.create(
            name=options['name'],
            token_hash=hash_admin_token(raw_token),
            token_prefix=raw_token[:8],
            scopes=scopes,
            expires_at=parse_expiry(options['expires_in']),
        )

        self.stdout.write(self.style.SUCCESS(f'Created admin token "{token.name}"'))
        self.stdout.write(f'Token: {raw_token}')
        self.stdout.write('Store it now; it will not be shown again.')

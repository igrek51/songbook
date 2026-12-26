from datetime import timedelta

import pytest

from crude.module.accounts import models
from crude.utils.time import now


@pytest.mark.django_db
def test_device_account_and_admin_token():
    account = models.Account.objects.create(id='0' * 32, display_name='Tester')
    token = models.AdminToken.objects.create(
        name='android-admin',
        token_hash='a' * 64,
        token_prefix='abcdef12',
        scopes=['songs:write', 'proposals:review'],
        expires_at=now() + timedelta(days=30),
    )

    assert account.id == '0' * 32
    assert token.is_active()
    assert token.has_scope('songs:write')
    assert not token.has_scope('feedback:reply')


@pytest.mark.django_db
def test_admin_token_expiry_and_revocation():
    expired = models.AdminToken.objects.create(
        name='expired',
        token_hash='b' * 64,
        token_prefix='bbbbbbbb',
        expires_at=now() - timedelta(seconds=1),
    )
    revoked = models.AdminToken.objects.create(
        name='revoked',
        token_hash='c' * 64,
        token_prefix='cccccccc',
        revoked_at=now(),
    )

    assert not expired.is_active()
    assert not revoked.is_active()


@pytest.mark.django_db
def test_admin_audit_log_links_to_token():
    token = models.AdminToken.objects.create(
        name='android-admin',
        token_hash='d' * 64,
        token_prefix='dddddddd',
    )
    log = models.AdminAuditLog.objects.create(
        token=token,
        action='song.update',
        target_type='song',
        target_id='5b0f',
        ip_address='127.0.0.1',
    )

    assert log.token == token
    assert token.audit_logs.count() == 1

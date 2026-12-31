import uuid

from django.conf import settings
from django.contrib import admin
from django.db import models

from crude.utils.time import now


class AdminToken(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['name']

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    name = models.CharField(max_length=256)
    token_hash = models.CharField(max_length=64, unique=True)
    token_prefix = models.CharField(max_length=16)
    scopes = models.JSONField(default=list, blank=True)
    created_at = models.DateTimeField(default=now)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )
    last_used_at = models.DateTimeField(null=True, blank=True)
    expires_at = models.DateTimeField(null=True, blank=True)
    revoked_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f'{self.name} ({self.token_prefix}...)'

    def is_active(self) -> bool:
        if self.revoked_at is not None:
            return False
        return self.expires_at is None or self.expires_at > now()

    def has_scope(self, scope: str) -> bool:
        return scope in (self.scopes or [])


class AdminAuditLog(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-created_at']

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    token = models.ForeignKey(
        AdminToken,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='audit_logs',
    )
    action = models.CharField(max_length=128)
    target_type = models.CharField(max_length=64, blank=True, default='')
    target_id = models.CharField(max_length=128, blank=True, default='')
    ip_address = models.CharField(max_length=64, blank=True, default='')
    created_at = models.DateTimeField(default=now)

    def __str__(self) -> str:
        return f'{self.created_at}: {self.action}'


class AdminTokenAdmin(admin.ModelAdmin):
    list_display = ('name', 'token_prefix', 'scopes', 'last_used_at', 'expires_at', 'revoked_at')
    search_fields = ['name', 'token_prefix']
    readonly_fields = ('token_hash', 'token_prefix', 'last_used_at')

    def has_add_permission(self, request):
        return False


class AdminAuditLogAdmin(admin.ModelAdmin):
    list_display = ('created_at', 'token', 'action', 'target_type', 'target_id', 'ip_address')
    search_fields = ['action', 'target_type', 'target_id', 'ip_address']
    readonly_fields = ('token', 'action', 'target_type', 'target_id', 'ip_address', 'created_at')

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False


admin.site.register(AdminToken, AdminTokenAdmin)
admin.site.register(AdminAuditLog, AdminAuditLogAdmin)

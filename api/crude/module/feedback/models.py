import uuid

from django.contrib import admin
from django.db import models

from crude.utils.time import now


class FeedbackThread(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-last_message_at']
        indexes = [
            models.Index(fields=['last_message_at']),
            models.Index(fields=['status']),
        ]

    STATUS_CHOICES = (
        ('open', 'open'),
        ('answered', 'answered'),
        ('closed', 'closed'),
    )

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    device_id = models.CharField(max_length=64, db_index=True)
    subject = models.CharField(max_length=256, null=True, blank=True)
    category = models.CharField(max_length=128, null=True, blank=True)
    status = models.CharField(max_length=16, choices=STATUS_CHOICES, default='open')
    metadata = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(default=now)
    updated_at = models.DateTimeField(default=now)
    last_message_at = models.DateTimeField(default=now)
    closed_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return self.subject or f'Feedback {self.id}'


class FeedbackMessage(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['created_at']
        indexes = [
            models.Index(fields=['thread', 'created_at']),
        ]

    AUTHOR_TYPE_CHOICES = (
        ('user', 'user'),
        ('admin', 'admin'),
        ('system', 'system'),
    )

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    thread = models.ForeignKey(
        FeedbackThread,
        on_delete=models.CASCADE,
        related_name='messages',
    )
    author_type = models.CharField(max_length=16, choices=AUTHOR_TYPE_CHOICES, default='user')
    author_device_id = models.CharField(max_length=64, null=True, blank=True)
    author_name = models.CharField(max_length=256, null=True, blank=True)
    body = models.TextField()
    created_at = models.DateTimeField(default=now)
    read_at = models.DateTimeField(null=True, blank=True)

    def save(self, *args, **kwargs):
        adding = self._state.adding
        super().save(*args, **kwargs)
        if adding:
            updates = {
                'last_message_at': self.created_at,
                'updated_at': self.created_at,
            }
            if self.author_type == 'admin':
                updates['status'] = 'answered'
            FeedbackThread.objects.filter(pk=self.thread_id).update(**updates)

    def __str__(self) -> str:
        return f'{self.author_type}: {self.body[:60]}'


class FeedbackThreadAdmin(admin.ModelAdmin):
    list_display = (
        'id',
        'subject',
        'category',
        'app_version',
        'platform',
        'device_id',
        'status',
        'last_message_at',
        'created_at',
    )
    search_fields = ['id', 'subject', 'device_id']
    list_filter = ['status', 'category']

    @admin.display(description='App version')
    def app_version(self, obj: FeedbackThread) -> str:
        if isinstance(obj.metadata, dict):
            return str(obj.metadata.get('app_version') or '')
        return ''

    @admin.display(description='Platform')
    def platform(self, obj: FeedbackThread) -> str:
        if isinstance(obj.metadata, dict):
            return str(obj.metadata.get('platform') or '')
        return ''


class FeedbackMessageAdmin(admin.ModelAdmin):
    list_display = ('id', 'thread', 'author_type', 'author_name', 'created_at', 'read_at')
    search_fields = ['id', 'thread__id', 'author_name', 'body']
    list_filter = ['author_type']
    raw_id_fields = ('thread',)


admin.site.register(FeedbackThread, FeedbackThreadAdmin)
admin.site.register(FeedbackMessage, FeedbackMessageAdmin)

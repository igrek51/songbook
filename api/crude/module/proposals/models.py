import uuid

from django.conf import settings
from django.contrib import admin
from django.db import models

from crude.module.accounts.models import Account
from crude.module.catalog.models import Song
from crude.utils.time import now


class SongProposal(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-submitted_at']
        indexes = [
            models.Index(fields=['status']),
            models.Index(fields=['submitted_at']),
        ]

    STATUS_CHOICES = (
        ('proposed', 'proposed'),
        ('approved', 'approved'),
        ('rejected', 'rejected'),
        ('custom', 'custom'),
        ('abandoned', 'abandoned'),
    )
    SOURCE_CHOICES = (
        ('app', 'app'),
        ('web', 'web'),
        ('import', 'import'),
    )

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    legacy_id = models.IntegerField(null=True, blank=True, unique=True)
    title = models.CharField(max_length=512)
    artist_name = models.CharField(max_length=512, null=True, blank=True)
    content = models.TextField(blank=True, default='')
    language = models.CharField(max_length=8, null=True, blank=True)
    metadata = models.JSONField(default=dict, blank=True)
    original_song = models.ForeignKey(
        Song,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='proposals',
    )
    original_song_legacy_id = models.IntegerField(null=True, blank=True)
    submitted_by = models.ForeignKey(
        Account,
        null=True,
        blank=True,
        on_delete=models.CASCADE,
        related_name='proposals',
    )
    status = models.CharField(max_length=16, choices=STATUS_CHOICES, default='proposed')
    reviewer_note = models.TextField(blank=True, default='')
    submitted_at = models.DateTimeField(default=now)
    updated_at = models.DateTimeField(default=now)
    reviewed_at = models.DateTimeField(null=True, blank=True)
    reviewed_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )
    source = models.CharField(max_length=16, choices=SOURCE_CHOICES, default='app')

    def __str__(self) -> str:
        return self.title


class SongProposalAdmin(admin.ModelAdmin):
    list_display = ('id', 'title', 'artist_name', 'status', 'submitted_by', 'submitted_at')
    search_fields = ['id', 'title', 'artist_name', 'legacy_id']
    list_filter = ['status', 'source', 'language']
    raw_id_fields = ('original_song', 'submitted_by', 'reviewed_by')


class MissingSongRequest(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-request_count', '-last_requested_at']
        constraints = [
            models.UniqueConstraint(
                fields=['normalized_artist', 'normalized_title'],
                name='uniq_missing_song_request_artist_title',
            ),
        ]
        indexes = [
            models.Index(fields=['-request_count', '-last_requested_at']),
            models.Index(fields=['status']),
        ]

    STATUS_CHOICES = (
        ('open', 'open'),
        ('fulfilled', 'fulfilled'),
        ('dismissed', 'dismissed'),
    )

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    title = models.CharField(max_length=512)
    artist_name = models.CharField(max_length=512)
    normalized_title = models.CharField(max_length=512, db_index=True)
    normalized_artist = models.CharField(max_length=512, db_index=True)
    request_count = models.PositiveIntegerField(default=1)
    status = models.CharField(max_length=16, choices=STATUS_CHOICES, default='open')
    created_at = models.DateTimeField(default=now)
    last_requested_at = models.DateTimeField(default=now)

    def __str__(self) -> str:
        return f'{self.artist_name} - {self.title} ({self.request_count})'


class MissingSongRequestVote(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-created_at']
        constraints = [
            models.UniqueConstraint(
                fields=['song_request', 'account'],
                name='uniq_missing_song_request_vote_account',
            ),
        ]

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    song_request = models.ForeignKey(
        MissingSongRequest,
        on_delete=models.CASCADE,
        related_name='votes',
    )
    account = models.ForeignKey(
        Account,
        on_delete=models.CASCADE,
        related_name='song_request_votes',
    )
    created_at = models.DateTimeField(default=now)

    def __str__(self) -> str:
        return f'{self.song_request.title} <- {self.account_id}'


class MissingSongRequestAdmin(admin.ModelAdmin):
    list_display = (
        'title',
        'artist_name',
        'request_count',
        'status',
        'last_requested_at',
        'created_at',
    )
    ordering = ('-request_count', '-last_requested_at')
    search_fields = ['title', 'artist_name', 'normalized_title', 'normalized_artist']
    list_filter = ['status']


admin.site.register(SongProposal, SongProposalAdmin)
admin.site.register(MissingSongRequest, MissingSongRequestAdmin)

import uuid

from django.conf import settings
from django.contrib import admin
from django.db import models

from crude.utils.time import now


class Artist(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['name']

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    legacy_id = models.IntegerField(null=True, blank=True, unique=True)
    name = models.CharField(max_length=512, unique=True)
    created_at = models.DateTimeField(default=now)
    updated_at = models.DateTimeField(default=now)

    def __str__(self) -> str:
        return self.name


class Song(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['title']
        indexes = [
            models.Index(fields=['updated_at']),
            models.Index(fields=['deleted_at']),
        ]

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    legacy_id = models.IntegerField(null=True, blank=True, unique=True)
    title = models.CharField(max_length=512)
    artists = models.ManyToManyField(
        Artist,
        through='SongArtist',
        related_name='songs',
        blank=True,
    )
    rank = models.DecimalField(max_digits=6, decimal_places=3, null=True, blank=True)
    metadata = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(default=now)
    updated_at = models.DateTimeField(default=now)
    deleted_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return self.title

    @property
    def default_version(self):
        return self.versions.filter(is_default=True, deleted_at__isnull=True).first()


class SongArtist(models.Model):
    class Meta:
        app_label = 'djangoapp'
        db_table = 'djangoapp_song_artists'
        ordering = ['position', 'artist__name', 'id']
        constraints = [
            models.UniqueConstraint(
                fields=['song', 'artist'],
                name='catalog_song_artist_unique',
            ),
        ]

    song = models.ForeignKey(
        Song,
        on_delete=models.CASCADE,
        related_name='song_artists',
    )
    artist = models.ForeignKey(
        Artist,
        on_delete=models.CASCADE,
        related_name='song_artists',
    )
    position = models.PositiveIntegerField(default=0)

    def __str__(self) -> str:
        return f'{self.song_id} -> {self.artist_id} ({self.position})'


class SongVersion(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['song', 'version_number']
        constraints = [
            models.UniqueConstraint(
                fields=['song', 'version_number'],
                name='catalog_song_version_unique',
            ),
        ]
        indexes = [
            models.Index(fields=['language']),
            models.Index(fields=['updated_at']),
        ]

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    legacy_id = models.IntegerField(null=True, blank=True, unique=True)
    song = models.ForeignKey(Song, on_delete=models.CASCADE, related_name='versions')
    version_number = models.PositiveIntegerField(default=1)
    is_default = models.BooleanField(default=False)
    language = models.CharField(max_length=8, null=True, blank=True)
    content = models.TextField(blank=True, default='')
    metadata = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(default=now)
    updated_at = models.DateTimeField(default=now)
    deleted_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f'{self.song.title} v{self.version_number}'


class CatalogState(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.PositiveSmallIntegerField(primary_key=True, default=1, editable=False)
    version = models.PositiveIntegerField(default=0)
    schema_version = models.PositiveIntegerField(default=1)
    published_at = models.DateTimeField(default=now)
    published_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )
    notes = models.TextField(blank=True, default='')

    def save(self, *args, **kwargs):
        self.id = 1
        if self._state.adding and CatalogState.objects.filter(pk=1).exists():
            self._state.adding = False
            kwargs.pop('force_insert', None)
        super().save(*args, **kwargs)

    def __str__(self) -> str:
        return f'Catalog v{self.version}'


class CatalogVersion(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-version']

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    version = models.PositiveIntegerField(unique=True)
    published_at = models.DateTimeField(default=now)
    published_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )
    song_count = models.PositiveIntegerField(default=0)
    notes = models.TextField(blank=True, default='')

    def __str__(self) -> str:
        return f'Catalog v{self.version}'


class CatalogChange(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['revision']
        indexes = [
            models.Index(fields=['changed_at']),
        ]

    ENTITY_TYPE_CHOICES = (
        ('song', 'song'),
        ('artist', 'artist'),
        ('catalog', 'catalog'),
    )
    OPERATION_CHOICES = (
        ('upsert', 'upsert'),
        ('delete', 'delete'),
        ('version', 'version'),
    )

    revision = models.BigAutoField(primary_key=True)
    entity_type = models.CharField(max_length=16, choices=ENTITY_TYPE_CHOICES)
    entity_id = models.UUIDField(null=True, blank=True)
    operation = models.CharField(max_length=16, choices=OPERATION_CHOICES)
    changed_at = models.DateTimeField(default=now)
    payload = models.JSONField(default=dict, blank=True)
    actor = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='+',
    )

    def __str__(self) -> str:
        return f'{self.revision}: {self.entity_type} {self.operation}'


class SongUpdateHistory(models.Model):
    class Meta:
        app_label = 'djangoapp'
        ordering = ['-created_at', '-id']
        indexes = [
            models.Index(fields=['song', '-created_at']),
        ]

    ACTION_CHOICES = (
        ('create', 'create'),
        ('update', 'update'),
        ('approve_proposal', 'approve_proposal'),
        ('revert', 'revert'),
    )

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    song = models.ForeignKey(
        Song,
        on_delete=models.CASCADE,
        related_name='update_history',
    )
    action = models.CharField(max_length=32, choices=ACTION_CHOICES, default='update')
    catalog_revision = models.BigIntegerField(null=True, blank=True)
    admin_token = models.ForeignKey(
        'djangoapp.AdminToken',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='song_updates',
    )
    change_note = models.TextField(blank=True, default='')
    before_snapshot = models.JSONField(null=True, blank=True)
    after_snapshot = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(default=now)

    def __str__(self) -> str:
        return f'{self.song_id} ({self.action}) @ rev {self.catalog_revision}'


def publish_catalog_version(user=None, notes: str = ''):
    state = CatalogState.objects.filter(pk=1).first()
    if state is None:
        state = CatalogState.objects.create()
    previous_version = state.version
    new_version = previous_version + 1
    published_at = now()
    song_count = Song.objects.filter(deleted_at__isnull=True).count()

    state.version = new_version
    state.published_at = published_at
    state.published_by = user if getattr(user, 'is_authenticated', False) else None
    state.notes = notes
    state.save()

    CatalogVersion.objects.create(
        version=new_version,
        published_at=published_at,
        published_by=state.published_by,
        song_count=song_count,
        notes=notes,
    )
    CatalogChange.objects.create(
        entity_type='catalog',
        entity_id=None,
        operation='version',
        changed_at=published_at,
        payload={
            'version': new_version,
            'previous_version': previous_version,
            'published_at': published_at.isoformat(),
            'song_count': song_count,
        },
        actor=state.published_by,
    )
    return state


class ArtistAdmin(admin.ModelAdmin):
    list_display = ('id', 'name', 'legacy_id', 'updated_at')
    search_fields = ['id', 'name', 'legacy_id']


class SongArtistInline(admin.TabularInline):
    model = SongArtist
    extra = 1
    raw_id_fields = ('artist',)
    ordering = ('position', 'artist__name')


class SongAdmin(admin.ModelAdmin):
    list_display = ('id', 'title', 'rank', 'updated_at', 'deleted_at')
    search_fields = ['id', 'title', 'legacy_id', 'artists__name']
    list_filter = ['deleted_at']
    inlines = [SongArtistInline]


class SongVersionAdmin(admin.ModelAdmin):
    list_display = ('id', 'song', 'version_number', 'is_default', 'language', 'updated_at')
    search_fields = ['id', 'song__title', 'legacy_id']
    list_filter = ['is_default', 'language']
    raw_id_fields = ('song',)


class CatalogStateAdmin(admin.ModelAdmin):
    list_display = ('version', 'schema_version', 'published_at', 'published_by')
    readonly_fields = ('id', 'version', 'schema_version', 'published_at', 'published_by')
    actions = ['publish_new_version']

    @admin.action(description='Publish new catalog version')
    def publish_new_version(self, request, queryset):
        state = publish_catalog_version(request.user)
        self.message_user(request, f'Published catalog version {state.version}')


class CatalogVersionAdmin(admin.ModelAdmin):
    list_display = ('version', 'published_at', 'published_by', 'song_count')
    search_fields = ['version', 'notes']


class CatalogChangeAdmin(admin.ModelAdmin):
    list_display = ('revision', 'entity_type', 'operation', 'entity_id', 'changed_at')
    list_filter = ['entity_type', 'operation']
    search_fields = ['entity_id']
    readonly_fields = (
        'revision', 'entity_type', 'entity_id', 'operation',
        'changed_at', 'payload', 'actor',
    )

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


class SongUpdateHistoryAdmin(admin.ModelAdmin):
    list_display = ('created_at', 'song', 'action', 'catalog_revision', 'admin_token', 'change_note')
    list_filter = ['action']
    search_fields = ['song__title', 'change_note']
    readonly_fields = (
        'id', 'song', 'action', 'catalog_revision', 'admin_token',
        'change_note', 'before_snapshot', 'after_snapshot', 'created_at',
    )

    def has_add_permission(self, request):
        return False


admin.site.register(Artist, ArtistAdmin)
admin.site.register(Song, SongAdmin)
admin.site.register(SongVersion, SongVersionAdmin)
admin.site.register(CatalogState, CatalogStateAdmin)
admin.site.register(CatalogVersion, CatalogVersionAdmin)
admin.site.register(CatalogChange, CatalogChangeAdmin)
admin.site.register(SongUpdateHistory, SongUpdateHistoryAdmin)

from enum import Enum

from django.db import models
from django.contrib import admin

from crude.utils.time import now
from crude.utils.identity import new_uuid


class CastMemberType(Enum):
    OWNER = 'owner'  # can pick current song, presenter
    GUEST = 'guest'  # read-only spectator


class CastSession(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.CharField(max_length=256, primary_key=True, default=new_uuid)
    short_id = models.CharField(max_length=256, unique=True)
    create_time = models.DateTimeField(default=now)
    update_time = models.DateTimeField(default=now)
    ttl = models.IntegerField(default=0)  # in seconds
    
    # members: iterable[CastMember]

    # current song
    song_id = models.CharField(max_length=256, null=True)
    song_chosen_by = models.CharField(max_length=256, null=True)  # member public ID
    song_title = models.CharField(blank=True, null=True, max_length=256)
    song_artist = models.CharField(blank=True, null=True, max_length=256)
    song_content = models.TextField(blank=True, null=True)
    song_chords_notation_id = models.IntegerField(null=True)
    song_metadata = models.JSONField(null=True, blank=True)

    # current scroll state
    scroll_view_start = models.DecimalField(max_digits=8, decimal_places=3, default=0)
    scroll_view_end = models.DecimalField(max_digits=8, decimal_places=3, default=0)
    scroll_fraction = models.FloatField(null=True, blank=True)
    scroll_visible_text = models.TextField(blank=True, null=True)
    scroll_mode = models.IntegerField(null=True)

    song_transposition = models.IntegerField(null=True)

    playlist = models.JSONField(null=True, blank=True)
    
    # chat_messages: iterable[CastChatMessage]

    def __str__(self) -> str:
        return self.short_id


class CastMember(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.CharField(max_length=256, primary_key=True, default=new_uuid)
    private_device_id = models.CharField(max_length=256)
    public_member_id = models.CharField(max_length=256)
    name = models.CharField(max_length=256)
    type = models.CharField(max_length=32, choices=[(tag.value, tag.value) for tag in CastMemberType])
    create_time = models.DateTimeField(default=now)
    session = models.ForeignKey(CastSession, on_delete=models.CASCADE, related_name='members')

    def __str__(self) -> str:
        return f'{self.name} ({self.type})'


class CastChatMessage(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.CharField(max_length=256, primary_key=True, default=new_uuid)
    create_time = models.DateTimeField(default=now)
    session = models.ForeignKey(CastSession, on_delete=models.CASCADE, related_name='chat_messages')
    author = models.CharField(max_length=256)
    text = models.TextField(blank=True, null=False)


# Register models for Admin Panel

class CastSessionAdmin(admin.ModelAdmin):
    list_display = ('id', 'short_id', 'create_time', 'update_time', 'ttl')
    search_fields = ['id', 'short_id']


class CastMemberAdmin(admin.ModelAdmin):
    list_display = ('id', 'public_member_id', 'name', 'type', 'create_time', 'session')
    search_fields = ['id', 'public_member_id', 'name', 'type']


class CastChatMessageAdmin(admin.ModelAdmin):
    list_display = ('id', 'create_time', 'session', 'author', 'text')
    search_fields = ['id', 'session', 'author', 'text']


admin.site.register(CastSession, CastSessionAdmin)
admin.site.register(CastMember, CastMemberAdmin)
admin.site.register(CastChatMessage, CastChatMessageAdmin)

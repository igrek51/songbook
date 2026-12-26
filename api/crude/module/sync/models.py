from django.db import models
from django.contrib import admin

from crude.utils.time import now
from crude.utils.identity import new_uuid


class EditorSession(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.CharField(max_length=256, primary_key=True, default=new_uuid)
    create_time = models.DateTimeField(default=now)
    update_time = models.DateTimeField(default=now)
    current_hash = models.CharField(max_length=256)
    ttl = models.IntegerField(default=0)  # in seconds


class EditorSong(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.CharField(max_length=256, primary_key=True, default=new_uuid)
    session = models.ForeignKey(EditorSession, on_delete=models.CASCADE, related_name='songs')
    update_time = models.DateTimeField(default=now)
    current_hash = models.CharField(blank=True, null=False, max_length=256)

    title = models.CharField(blank=True, null=False, max_length=256)
    artist = models.CharField(blank=True, null=False, max_length=256)
    content = models.TextField(blank=True, null=False)
    chords_notation_id = models.IntegerField()


class EditorTrashSong(models.Model):
    class Meta:
        app_label = 'djangoapp'

    id = models.CharField(max_length=256, primary_key=True, default=new_uuid)
    session = models.ForeignKey(EditorSession, on_delete=models.CASCADE, related_name='trash')
    delete_time = models.DateTimeField(default=now)

    title = models.CharField(blank=True, null=False, max_length=256)
    artist = models.CharField(blank=True, null=False, max_length=256)


# Register models for Admin Panel

class EditorSessionAdmin(admin.ModelAdmin):
    list_display = ('id', 'create_time', 'update_time', 'ttl', 'current_hash')
    search_fields = ['id', 'current_hash']


class EditorSongAdmin(admin.ModelAdmin):
    list_display = ('id', 'session', 'update_time', 'title', 'artist')
    search_fields = ['id', 'artist', 'title']


class EditorTrashSongAdmin(admin.ModelAdmin):
    list_display = ('id', 'session', 'delete_time', 'title', 'artist')
    search_fields = ['id', 'artist', 'title']


admin.site.register(EditorSession, EditorSessionAdmin)
admin.site.register(EditorSong, EditorSongAdmin)
admin.site.register(EditorTrashSong, EditorTrashSongAdmin)

import pytest
from django.db import IntegrityError, transaction

from crude.module.catalog import models


@pytest.mark.django_db
def test_song_versions_and_default():
    artist = models.Artist.objects.create(name='Pink Floyd', legacy_id=10)
    song = models.Song.objects.create(
        title='Echoes',
        legacy_id=1,
        metadata={'author': 'Pink Floyd', 'tags': 'progressive'},
    )
    song.artists.add(artist)

    version = models.SongVersion.objects.create(
        song=song,
        legacy_id=1,
        version_number=1,
        is_default=True,
        language='en',
        content='[C G] lyrics',
        metadata={'tempo_bpm': 92},
    )

    assert song.id is not None
    assert artist.id is not None
    assert version.id is not None
    assert song.default_version == version
    assert song.metadata['author'] == 'Pink Floyd'
    assert version.metadata['tempo_bpm'] == 92


@pytest.mark.django_db(transaction=True)
def test_song_version_number_is_unique_per_song():
    song = models.Song.objects.create(title='Echoes')
    models.SongVersion.objects.create(song=song, version_number=1, content='one')

    with pytest.raises(IntegrityError):
        with transaction.atomic():
            models.SongVersion.objects.create(song=song, version_number=1, content='two')


@pytest.mark.django_db
def test_catalog_state_is_a_singleton():
    models.CatalogState.objects.create(version=91)
    models.CatalogState.objects.create(id=2, version=92)

    state = models.CatalogState.objects.get()
    assert state.id == 1
    assert state.version == 92
    assert models.CatalogState.objects.count() == 1


@pytest.mark.django_db
def test_catalog_changes_get_monotonic_revisions():
    first = models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=None,
        operation='upsert',
        payload={'id': 'one'},
    )
    second = models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=None,
        operation='delete',
        payload={'id': 'two'},
    )

    assert second.revision > first.revision
    assert list(models.CatalogChange.objects.order_by('revision')) == [first, second]

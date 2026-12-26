import pytest

from crude.module.catalog import models
from crude.utils.time import now


@pytest.mark.django_db
def test_publish_catalog_version():
    state = models.CatalogState.objects.create(version=92, schema_version=5)
    models.Song.objects.create(title='Song One')
    models.Song.objects.create(title='Song Two')
    models.Song.objects.create(title='Deleted Song', deleted_at=now())

    published = models.publish_catalog_version(notes='release')

    assert published.pk == state.pk
    assert published.version == 93
    assert published.notes == 'release'

    version = models.CatalogVersion.objects.get(version=93)
    assert version.song_count == 2

    change = models.CatalogChange.objects.get(
        entity_type='catalog',
        operation='version',
    )
    assert change.payload['version'] == 93
    assert change.payload['previous_version'] == 92
    assert change.payload['song_count'] == 2

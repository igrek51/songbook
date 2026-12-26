import pytest
from fastapi.testclient import TestClient

from crude.module.catalog import converters, models
from crude.server.fastapi import create_fastapi_app


def create_song(
    title: str,
    artist_name: str = 'Artist',
    language: str = 'en',
    tabs: str | None = None,
    rank: float | None = None,
    tags: str | None = 'rock',
):
    artist, _ = models.Artist.objects.get_or_create(name=artist_name)
    song = models.Song.objects.create(
        title=title,
        rank=rank,
        metadata={'tags': tags} if tags else {},
    )
    song.artists.add(artist)
    metadata = {'chords_notation': 1}
    if tabs:
        metadata['tabs'] = tabs
    version = models.SongVersion.objects.create(
        song=song,
        version_number=1,
        is_default=True,
        language=language,
        content='[C] lyrics',
        metadata=metadata,
    )
    return song, artist, version


@pytest.mark.django_db(transaction=True)
def test_catalog_manifest():
    song, artist, version = create_song('Song One')
    models.CatalogState.objects.create(version=92, schema_version=1)
    models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=song.id,
        operation='upsert',
        payload=converters.song_to_schema(song).model_dump(mode='json'),
    )
    models.CatalogChange.objects.create(
        entity_type='artist',
        entity_id=artist.id,
        operation='upsert',
        payload=converters.artist_to_schema(artist).model_dump(mode='json'),
    )

    response = TestClient(create_fastapi_app()).get('/api/v2/catalog/manifest')

    assert response.status_code == 200
    body = response.json()
    assert body['catalog_version'] == 92
    assert body['schema_version'] == 1
    assert body['revision'] == models.CatalogChange.objects.order_by('-revision').first().revision
    assert body['song_count'] == 1
    assert body['version_count'] == 1
    assert body['artist_count'] == 1


@pytest.mark.django_db(transaction=True)
def test_catalog_song_list_pagination_and_filters():
    create_song('Alpha', artist_name='Artist A', language='pl', tabs='e|--0--|')
    create_song('Beta', artist_name='Artist B', language='en', tabs='e|--3--|')
    create_song('Gamma', artist_name='Artist A', language='pl')

    client = TestClient(create_fastapi_app())

    first = client.get('/api/v2/catalog/songs?limit=2').json()
    assert len(first['songs']) == 2
    assert first['has_more'] is True
    assert first['next_cursor'] is not None

    second = client.get(
        f"/api/v2/catalog/songs?limit=2&cursor={first['next_cursor']}"
    ).json()
    assert len(second['songs']) == 1
    assert second['has_more'] is False
    assert {song['id'] for song in first['songs']} != {song['id'] for song in second['songs']}

    polish = client.get('/api/v2/catalog/songs?language=pl').json()
    assert {song['title'] for song in polish['songs']} == {'Alpha', 'Gamma'}

    with_tabs = client.get('/api/v2/catalog/songs?has_tabs=true').json()
    assert {song['title'] for song in with_tabs['songs']} == {'Alpha', 'Beta'}

    by_artist = client.get('/api/v2/catalog/songs?artist=Artist%20A').json()
    assert {song['title'] for song in by_artist['songs']} == {'Alpha', 'Gamma'}

    by_query = client.get('/api/v2/catalog/songs?q=beta').json()
    assert {song['title'] for song in by_query['songs']} == {'Beta'}

    by_tag = client.get('/api/v2/catalog/songs?tag=rock').json()
    assert {song['title'] for song in by_tag['songs']} == {'Alpha', 'Beta', 'Gamma'}

    by_notation = client.get('/api/v2/catalog/songs?chords_notation=1').json()
    assert {song['title'] for song in by_notation['songs']} == {'Alpha', 'Beta', 'Gamma'}


@pytest.mark.django_db(transaction=True)
def test_catalog_song_detail_and_not_found():
    song, _, _ = create_song('Song One')
    client = TestClient(create_fastapi_app())

    response = client.get(f'/api/v2/catalog/songs/{song.id}')
    assert response.status_code == 200
    body = response.json()
    assert body['title'] == 'Song One'
    assert body['default_version_id'] == str(body['versions'][0]['id'])
    assert body['versions'][0]['language'] == 'en'

    missing = client.get('/api/v2/catalog/songs/00000000-0000-0000-0000-000000000000')
    assert missing.status_code == 404


@pytest.mark.django_db(transaction=True)
def test_catalog_changes_and_pagination():
    song, artist, _ = create_song('Song One')
    upsert = models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=song.id,
        operation='upsert',
        payload=converters.song_to_schema(song).model_dump(mode='json'),
    )
    delete = models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=song.id,
        operation='delete',
        payload={'id': str(song.id), 'title': song.title},
    )
    models.CatalogChange.objects.create(
        entity_type='artist',
        entity_id=artist.id,
        operation='upsert',
        payload=converters.artist_to_schema(artist).model_dump(mode='json'),
    )

    client = TestClient(create_fastapi_app())

    first = client.get(f'/api/v2/catalog/changes?since_revision={upsert.revision - 1}&limit=1').json()
    assert len(first['events']) == 1
    assert first['events'][0]['type'] == 'song.upsert'
    assert first['has_more'] is True

    second = client.get(
        f"/api/v2/catalog/changes?since_revision={upsert.revision - 1}&limit=1&cursor={first['next_cursor']}"
    ).json()
    assert len(second['events']) == 1
    assert second['events'][0]['type'] == 'song.delete'

    third = client.get(
        f"/api/v2/catalog/changes?since_revision={upsert.revision - 1}&limit=1&cursor={second['next_cursor']}"
    ).json()
    assert len(third['events']) == 1
    assert third['events'][0]['type'] == 'artist.upsert'
    assert third['has_more'] is False
    assert third['next_revision'] >= delete.revision


@pytest.mark.django_db(transaction=True)
def test_catalog_artists_and_facets():
    create_song('Alpha', artist_name='Artist A', language='pl', tabs='tab')
    create_song('Beta', artist_name='Artist B', language='en')
    create_song('Gamma', artist_name='Artist A', language='pl', tabs='tab')

    client = TestClient(create_fastapi_app())

    artists = client.get('/api/v2/catalog/artists?q=Artist%20A').json()
    assert len(artists['artists']) == 1
    assert artists['artists'][0]['name'] == 'Artist A'

    facets = client.get('/api/v2/catalog/facets').json()
    languages = {facet['code']: facet['count'] for facet in facets['languages']}
    tags = {facet['name']: facet['count'] for facet in facets['tags']}

    assert languages == {'en': 1, 'pl': 2}
    assert len(facets['languages']) == 2
    assert 'keys' not in facets
    assert tags['rock'] == 3
    assert len(facets['artists']) == 2

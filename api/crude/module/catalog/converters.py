from crude.module.catalog import models, schemas


def artist_to_schema(artist: models.Artist) -> schemas.ArtistSchema:
    return schemas.ArtistSchema(
        id=str(artist.id),
        legacy_id=artist.legacy_id,
        name=artist.name,
    )


def version_to_schema(version: models.SongVersion) -> schemas.SongVersionSchema:
    return schemas.SongVersionSchema(
        id=str(version.id),
        legacy_id=version.legacy_id,
        version_number=version.version_number,
        is_default=version.is_default,
        language=version.language,
        content=version.content,
        metadata=version.metadata or {},
        created_at=version.created_at,
        updated_at=version.updated_at,
    )


def ordered_song_artists(song: models.Song) -> list[models.Artist]:
    cache = getattr(song, '_prefetched_objects_cache', None)
    if isinstance(cache, dict) and 'song_artists' in cache:
        links = sorted(
            song.song_artists.all(),
            key=lambda link: (link.position, link.artist.name, link.id or 0),
        )
    else:
        links = list(
            song.song_artists.select_related('artist').order_by(
                'position',
                'artist__name',
                'id',
            )
        )
    return [link.artist for link in links]


def song_to_schema(song: models.Song) -> schemas.SongSchema:
    versions = [version for version in song.versions.all() if version.deleted_at is None]
    versions.sort(key=lambda version: version.version_number)
    artists = ordered_song_artists(song)
    default = next((version for version in versions if version.is_default), None)
    if default is None and versions:
        default = versions[0]

    return schemas.SongSchema(
        id=str(song.id),
        legacy_id=song.legacy_id,
        title=song.title,
        artists=[artist_to_schema(artist) for artist in artists],
        rank=float(song.rank) if song.rank is not None else None,
        metadata=song.metadata or {},
        created_at=song.created_at,
        updated_at=song.updated_at,
        default_version_id=str(default.id) if default is not None else None,
        versions=[version_to_schema(version) for version in versions],
    )

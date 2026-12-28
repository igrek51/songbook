from collections import Counter

from django.core.exceptions import ValidationError as DjangoValidationError
from django.db.models import Count, F, Prefetch, Q

from crude.module.catalog import converters, models, schemas
from crude.server.errors import EntityNotFound, ValidationError
from crude.utils.pagination import decode_cursor, encode_cursor, get_offset
from crude.utils.time import now


def _catalog_state() -> models.CatalogState | None:
    return models.CatalogState.objects.filter(pk=1).first()


def _catalog_version() -> int:
    state = _catalog_state()
    return state.version if state is not None else 0


def current_revision() -> int:
    revision = models.CatalogChange.objects.order_by('-revision').values_list('revision', flat=True).first()
    return revision or 0


def get_manifest() -> schemas.ManifestSchema:
    state = _catalog_state()
    return schemas.ManifestSchema(
        catalog_version=state.version if state is not None else 0,
        schema_version=state.schema_version if state is not None else 1,
        revision=current_revision(),
        song_count=models.Song.objects.filter(deleted_at__isnull=True).count(),
        version_count=models.SongVersion.objects.filter(deleted_at__isnull=True).count(),
        artist_count=models.Artist.objects.count(),
        updated_at=state.published_at if state is not None else None,
    )


def _song_artists_prefetch() -> Prefetch:
    return Prefetch(
        'song_artists',
        queryset=models.SongArtist.objects.select_related('artist').order_by(
            'position',
            'artist__name',
            'id',
        ),
    )


def get_song(song_id: str) -> schemas.SongSchema:
    try:
        song = models.Song.objects.filter(
            id=song_id,
            deleted_at__isnull=True,
        ).prefetch_related('versions', _song_artists_prefetch()).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Song with id "{song_id}" was not found')
    if song is None:
        raise EntityNotFound(f'Song with id "{song_id}" was not found')
    return converters.song_to_schema(song)


def _apply_song_filters(
    queryset,
    language: str | None,
    artist_ids: list[str] | None,
    artist: str | None,
    q: str | None,
    tags: list[str] | None,
    chords_notation: int | None,
    has_tabs: bool | None,
    has_strumming: bool | None,
    tempo_min: int | None,
    tempo_max: int | None,
    rank_min: float | None,
):
    if language:
        queryset = queryset.filter(
            versions__language=language,
            versions__deleted_at__isnull=True,
        )
    if artist_ids:
        try:
            queryset = queryset.filter(artists__id__in=artist_ids)
        except (DjangoValidationError, ValueError):
            raise ValidationError('Invalid artist_id')
    if artist:
        queryset = queryset.filter(artists__name__icontains=artist)
    if q:
        queryset = queryset.filter(
            Q(title__icontains=q) | Q(artists__name__icontains=q)
        )
    if tags:
        tag_query = Q()
        for tag in tags:
            tag_query |= Q(metadata__tags__icontains=tag)
        queryset = queryset.filter(tag_query)
    if chords_notation is not None:
        queryset = queryset.filter(
            versions__metadata__chords_notation=chords_notation,
            versions__deleted_at__isnull=True,
        )
    if has_tabs:
        queryset = queryset.filter(
            versions__metadata__has_key='tabs',
            versions__deleted_at__isnull=True,
        ).exclude(
            versions__metadata__tabs__in=['', None],
        )
    if has_strumming:
        queryset = queryset.filter(
            versions__metadata__has_key='strumming_pattern',
            versions__deleted_at__isnull=True,
        ).exclude(
            versions__metadata__strumming_pattern__in=['', None],
        )
    if tempo_min is not None:
        queryset = queryset.filter(
            versions__metadata__tempo_bpm__gte=tempo_min,
            versions__deleted_at__isnull=True,
        )
    if tempo_max is not None:
        queryset = queryset.filter(
            versions__metadata__tempo_bpm__lte=tempo_max,
            versions__deleted_at__isnull=True,
        )
    if rank_min is not None:
        queryset = queryset.filter(rank__gte=rank_min)
    return queryset


def list_songs(
    language: str | None = None,
    artist_ids: list[str] | None = None,
    artist: str | None = None,
    q: str | None = None,
    tags: list[str] | None = None,
    chords_notation: int | None = None,
    has_tabs: bool | None = None,
    has_strumming: bool | None = None,
    tempo_min: int | None = None,
    tempo_max: int | None = None,
    rank_min: float | None = None,
    sort: str = 'title',
    cursor: str | None = None,
    limit: int = 200,
) -> schemas.SongListSchema:
    queryset = models.Song.objects.filter(deleted_at__isnull=True)
    queryset = _apply_song_filters(
        queryset,
        language=language,
        artist_ids=artist_ids,
        artist=artist,
        q=q,
        tags=tags,
        chords_notation=chords_notation,
        has_tabs=has_tabs,
        has_strumming=has_strumming,
        tempo_min=tempo_min,
        tempo_max=tempo_max,
        rank_min=rank_min,
    )
    queryset = queryset.distinct()

    if sort == 'rank':
        queryset = queryset.order_by(F('rank').asc(nulls_last=True), 'id')
    elif sort == 'updated_at':
        queryset = queryset.order_by('updated_at', 'id')
    elif sort == 'title':
        queryset = queryset.order_by('title', 'id')
    else:
        raise ValidationError('Invalid sort value')

    offset = get_offset(cursor)
    page = list(
        queryset.prefetch_related('versions', _song_artists_prefetch())[offset:offset + limit + 1]
    )
    has_more = len(page) > limit
    page = page[:limit]
    next_cursor = encode_cursor({'offset': offset + limit}) if has_more else None

    return schemas.SongListSchema(
        catalog_version=_catalog_version(),
        revision=current_revision(),
        has_more=has_more,
        next_cursor=next_cursor,
        songs=[converters.song_to_schema(song) for song in page],
    )


def list_artists(
    q: str | None = None,
    cursor: str | None = None,
    limit: int = 200,
) -> schemas.ArtistListSchema:
    queryset = models.Artist.objects.all()
    if q:
        queryset = queryset.filter(name__icontains=q)
    queryset = queryset.order_by('name', 'id')

    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    next_cursor = encode_cursor({'offset': offset + limit}) if has_more else None

    return schemas.ArtistListSchema(
        has_more=has_more,
        next_cursor=next_cursor,
        artists=[converters.artist_to_schema(artist) for artist in page],
    )


def _event_type(change: models.CatalogChange) -> str:
    if change.entity_type == 'catalog':
        return 'catalog.version'
    return f'{change.entity_type}.{change.operation}'


def list_changes(
    since_revision: int = 0,
    cursor: str | None = None,
    limit: int = 500,
) -> schemas.ChangesSchema:
    payload = decode_cursor(cursor)
    try:
        cursor_revision = int(payload.get('revision', 0))
    except (TypeError, ValueError):
        raise ValidationError('Invalid cursor')
    effective_since = max(since_revision, cursor_revision)

    queryset = models.CatalogChange.objects.filter(
        revision__gt=effective_since,
    ).order_by('revision')
    page = list(queryset[:limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    next_revision = page[-1].revision if page else effective_since
    next_cursor = encode_cursor({'revision': next_revision}) if has_more else None

    return schemas.ChangesSchema(
        since_revision=since_revision,
        next_revision=next_revision,
        has_more=has_more,
        next_cursor=next_cursor,
        catalog_version=_catalog_version(),
        server_time=now(),
        events=[
            schemas.CatalogEventSchema(
                revision=change.revision,
                type=_event_type(change),
                changed_at=change.changed_at,
                data=change.payload or {},
            )
            for change in page
        ],
    )


def record_artist_upsert(artist: models.Artist, actor=None) -> models.CatalogChange:
    artist.updated_at = now()
    artist.save(update_fields=['updated_at'])
    return models.CatalogChange.objects.create(
        entity_type='artist',
        entity_id=artist.id,
        operation='upsert',
        changed_at=artist.updated_at,
        payload=converters.artist_to_schema(artist).model_dump(mode='json'),
        actor=actor,
    )


def record_song_upsert(song: models.Song, actor=None) -> models.CatalogChange:
    song.updated_at = now()
    song.save(update_fields=['updated_at'])
    return models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=song.id,
        operation='upsert',
        changed_at=song.updated_at,
        payload=converters.song_to_schema(song).model_dump(mode='json'),
        actor=actor,
    )


def record_song_delete(song: models.Song, actor=None) -> models.CatalogChange:
    payload = converters.song_to_schema(song).model_dump(mode='json')
    deleted_at = now()
    payload['deleted_at'] = deleted_at.isoformat()
    song.deleted_at = deleted_at
    song.save(update_fields=['deleted_at'])
    song.versions.update(deleted_at=deleted_at, is_default=False)
    return models.CatalogChange.objects.create(
        entity_type='song',
        entity_id=song.id,
        operation='delete',
        changed_at=deleted_at,
        payload=payload,
        actor=actor,
    )


def get_facets() -> schemas.FacetsSchema:
    language_codes = list(
        models.SongVersion.objects.filter(
            deleted_at__isnull=True,
            language__isnull=False,
        ).exclude(language='').order_by().values_list('language', flat=True).distinct()
    )
    languages = []
    for code in language_codes:
        count = models.Song.objects.filter(
            deleted_at__isnull=True,
            versions__language=code,
            versions__deleted_at__isnull=True,
        ).distinct().count()
        languages.append(schemas.LanguageFacetSchema(code=code, count=count))
    languages.sort(key=lambda facet: (-facet.count, facet.code))

    artist_rows = models.Artist.objects.annotate(
        song_count=Count('songs', filter=Q(songs__deleted_at__isnull=True)),
    ).filter(song_count__gt=0).order_by('-song_count', 'name')[:20]

    tag_counts = Counter()
    for metadata in models.Song.objects.filter(
        deleted_at__isnull=True,
    ).values_list('metadata', flat=True):
        tags = (metadata or {}).get('tags')
        if not tags:
            continue
        values = tags if isinstance(tags, list) else str(tags).split(',')
        for tag in values:
            tag = str(tag).strip()
            if tag:
                tag_counts[tag] += 1

    return schemas.FacetsSchema(
        languages=languages,
        artists=[
            schemas.ArtistFacetSchema(
                id=str(artist.id),
                name=artist.name,
                count=artist.song_count,
            )
            for artist in artist_rows
        ],
        tags=[
            schemas.TagFacetSchema(name=name, count=count)
            for name, count in tag_counts.most_common(50)
        ],
    )

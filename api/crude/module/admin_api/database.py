import re
import unicodedata
from decimal import Decimal

from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import IntegrityError, transaction

from crude.module.accounts.models import AdminAuditLog, AdminToken
from crude.module.admin_api import schemas
from crude.module.catalog import converters as catalog_converters
from crude.module.catalog import database as catalog_database
from crude.module.catalog import models as catalog_models
from crude.module.feedback import database as feedback_database
from crude.module.feedback import models as feedback_models
from crude.module.feedback import schemas as feedback_schemas
from crude.module.proposals import models as proposal_models
from crude.module.proposals import schemas as proposal_schemas
from crude.server.errors import AlreadyExists, EntityNotFound, ValidationError
from crude.utils.pagination import encode_cursor, get_offset
from crude.utils.time import now

_WHITESPACE_RE = re.compile(r'\s+')
_APOSTROPHE_RE = re.compile(r"['’`]")


def _normalize_name(value: str) -> str:
    cleaned = _WHITESPACE_RE.sub(' ', value.strip()).lower()
    cleaned = _APOSTROPHE_RE.sub('', cleaned)
    cleaned = cleaned.replace('ł', 'l').replace('ß', 'ss').replace('đ', 'd').replace('ø', 'o')
    decomposed = unicodedata.normalize('NFKD', cleaned)
    return ''.join(ch for ch in decomposed if not unicodedata.combining(ch))


def _resolve_or_create_artist_by_name(artist_name: str) -> tuple[catalog_models.Artist, bool]:
    trimmed = _WHITESPACE_RE.sub(' ', artist_name.strip())
    exact = catalog_models.Artist.objects.filter(name__iexact=trimmed).first()
    if exact is not None:
        return exact, False
    norm = _normalize_name(trimmed)
    for existing in catalog_models.Artist.objects.all():
        if _normalize_name(existing.name) == norm:
            return existing, False
    artist = catalog_models.Artist.objects.create(name=trimmed)
    return artist, True


def _record_song_history(
    song: catalog_models.Song,
    *,
    action: str,
    catalog_revision: int | None,
    token: AdminToken,
    change_note: str | None,
    before_snapshot: dict | None,
    after_snapshot: dict,
) -> catalog_models.SongUpdateHistory:
    return catalog_models.SongUpdateHistory.objects.create(
        song=song,
        action=action,
        catalog_revision=catalog_revision,
        admin_token=token,
        change_note=(change_note or '').strip(),
        before_snapshot=before_snapshot,
        after_snapshot=after_snapshot,
    )

SONG_METADATA_KEYS = {'author', 'comment', 'tags'}
VERSION_METADATA_KEYS = {
    'chords_notation',
    'key',
    'capo',
    'tabs',
    'tempo_bpm',
    'strumming_pattern',
    'metre',
    'scroll_speed',
    'initial_delay',
}


def validate_music_metadata(metadata: dict | None) -> dict:
    cleaned = dict(metadata or {})
    if 'key' in cleaned:
        raw_key = cleaned['key']
        if raw_key is None:
            cleaned.pop('key')
        elif isinstance(raw_key, bool) or not isinstance(raw_key, int) or not (0 <= raw_key <= 11):
            raise ValidationError('metadata.key must be an integer between 0 and 11')
    if 'capo' in cleaned:
        raw_capo = cleaned['capo']
        if raw_capo is None or (not isinstance(raw_capo, bool) and raw_capo == 0):
            cleaned.pop('capo')
        elif isinstance(raw_capo, bool) or not isinstance(raw_capo, int) or not (1 <= raw_capo <= 12):
            raise ValidationError('metadata.capo must be an integer between 1 and 12')
    return cleaned


def _log(
    token: AdminToken,
    ip_address: str,
    action: str,
    target_type: str,
    target_id,
):
    AdminAuditLog.objects.create(
        token=token,
        action=action,
        target_type=target_type,
        target_id=str(target_id),
        ip_address=ip_address or '',
    )


def _get_song(song_id: str) -> catalog_models.Song:
    try:
        song = catalog_models.Song.objects.filter(
            id=song_id,
            deleted_at__isnull=True,
        ).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Song with id "{song_id}" was not found')
    if song is None:
        raise EntityNotFound(f'Song with id "{song_id}" was not found')
    return song


def _get_artist(artist_id: str) -> catalog_models.Artist:
    try:
        artist = catalog_models.Artist.objects.filter(id=artist_id).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Artist with id "{artist_id}" was not found')
    if artist is None:
        raise EntityNotFound(f'Artist with id "{artist_id}" was not found')
    return artist


def _load_artists(artist_ids: list[str] | None) -> list[catalog_models.Artist]:
    if not artist_ids:
        return []
    unique_ids = list(dict.fromkeys(artist_ids))
    try:
        artists = list(catalog_models.Artist.objects.filter(id__in=unique_ids))
    except (DjangoValidationError, ValueError):
        raise ValidationError('Invalid artist id')
    if len(artists) != len(unique_ids):
        raise EntityNotFound('One or more artists were not found')
    by_id = {str(artist.id): artist for artist in artists}
    return [by_id[artist_id] for artist_id in unique_ids]


def _set_song_artists(
    song: catalog_models.Song,
    artists: list[catalog_models.Artist],
) -> None:
    catalog_models.SongArtist.objects.filter(song=song).delete()
    unique_artists: list[catalog_models.Artist] = []
    seen_ids = set()
    for artist in artists:
        if artist.id not in seen_ids:
            seen_ids.add(artist.id)
            unique_artists.append(artist)
    if unique_artists:
        catalog_models.SongArtist.objects.bulk_create([
            catalog_models.SongArtist(song=song, artist=artist, position=idx)
            for idx, artist in enumerate(unique_artists)
        ])
    cache = getattr(song, '_prefetched_objects_cache', None)
    if isinstance(cache, dict):
        cache.pop('song_artists', None)
        cache.pop('artists', None)


def _normalize_version_numbers(versions: list[schemas.AdminSongVersionInput]):
    used = set()
    next_number = 1
    for version in versions:
        if version.version_number is None:
            while next_number in used:
                next_number += 1
            version.version_number = next_number
        if version.version_number in used:
            raise ValidationError(f'Duplicate version_number {version.version_number}')
        used.add(version.version_number)


def _ensure_one_default(versions: list[schemas.AdminSongVersionInput]):
    if not versions:
        raise ValidationError('At least one version is required')
    defaults = [version for version in versions if version.is_default]
    if len(defaults) > 1:
        raise ValidationError('Only one version can be the default')
    if not defaults:
        versions[0].is_default = True


def _version_from_input(song, version_input, existing=None):
    version = existing or catalog_models.SongVersion(song=song)
    version.version_number = version_input.version_number
    version.is_default = version_input.is_default
    version.language = version_input.language
    version.content = version_input.content
    version.metadata = validate_music_metadata(version_input.metadata)
    version.deleted_at = None
    version.save()
    return version


def create_song(
    payload: schemas.AdminSongCreate,
    token: AdminToken,
    ip_address: str,
) -> catalog_models.Song:
    artists = _load_artists(payload.artist_ids)
    versions = list(payload.versions)
    _normalize_version_numbers(versions)
    _ensure_one_default(versions)

    song_metadata = validate_music_metadata(payload.metadata)
    with transaction.atomic():
        song = catalog_models.Song.objects.create(
            title=payload.title,
            rank=Decimal(str(payload.rank)) if payload.rank is not None else None,
            metadata=song_metadata,
        )
        _set_song_artists(song, artists)
        for version_input in versions:
            _version_from_input(song, version_input)
        change = catalog_database.record_song_upsert(song)
        _record_song_history(
            song,
            action='create',
            catalog_revision=change.revision,
            token=token,
            change_note=payload.change_note,
            before_snapshot=None,
            after_snapshot=change.payload,
        )
        if payload.fulfill_request_id:
            try:
                proposal_models.MissingSongRequest.objects.filter(
                    id=payload.fulfill_request_id,
                ).update(status='fulfilled')
            except (DjangoValidationError, ValueError):
                pass
        _log(token, ip_address, 'song.create', 'song', song.id)
    return song


def _replace_versions(song, versions: list[schemas.AdminSongVersionInput]):
    if not versions:
        raise ValidationError('At least one version is required')
    existing_versions = list(song.versions.all())
    existing_by_id = {str(version.id): version for version in existing_versions}
    input_ids = {version_input.id for version_input in versions if version_input.id}

    for version_input in versions:
        if version_input.id and version_input.id not in existing_by_id:
            raise EntityNotFound(f'Version with id "{version_input.id}" was not found')
        if version_input.version_number is None:
            if version_input.id:
                version_input.version_number = existing_by_id[version_input.id].version_number
            else:
                version_input.version_number = max(
                    [version.version_number for version in existing_versions] + [0]
                ) + 1

    _normalize_version_numbers(versions)
    _ensure_one_default(versions)

    for version_input in versions:
        existing = existing_by_id.get(version_input.id) if version_input.id else None
        _version_from_input(song, version_input, existing=existing)

    deleted_at = now()
    for version in existing_versions:
        if str(version.id) not in input_ids:
            version.deleted_at = deleted_at
            version.is_default = False
            version.save(update_fields=['deleted_at', 'is_default'])


def update_song(
    song_id: str,
    payload: schemas.AdminSongUpdate,
    token: AdminToken,
    ip_address: str,
) -> catalog_models.Song:
    song = _get_song(song_id)
    before_snapshot = catalog_converters.song_to_schema(song).model_dump(mode='json')
    with transaction.atomic():
        if 'title' in payload.model_fields_set and payload.title is not None:
            song.title = payload.title
        if 'rank' in payload.model_fields_set:
            song.rank = Decimal(str(payload.rank)) if payload.rank is not None else None
        if 'metadata' in payload.model_fields_set and payload.metadata is not None:
            song.metadata = validate_music_metadata(payload.metadata)
        if 'artist_ids' in payload.model_fields_set and payload.artist_ids is not None:
            _set_song_artists(song, _load_artists(payload.artist_ids))
        song.save()
        if payload.versions is not None:
            try:
                _replace_versions(song, list(payload.versions))
            except IntegrityError:
                raise ValidationError('Duplicate version_number for this song')
        change = catalog_database.record_song_upsert(song)
        _record_song_history(
            song,
            action='update',
            catalog_revision=change.revision,
            token=token,
            change_note=payload.change_note,
            before_snapshot=before_snapshot,
            after_snapshot=change.payload,
        )
        _log(token, ip_address, 'song.update', 'song', song.id)
    return song


def _history_to_schema(entry: catalog_models.SongUpdateHistory) -> schemas.SongUpdateHistorySchema:
    return schemas.SongUpdateHistorySchema(
        id=str(entry.id),
        song_id=str(entry.song_id),
        action=entry.action,
        catalog_revision=entry.catalog_revision,
        admin_token_name=entry.admin_token.name if entry.admin_token else None,
        change_note=entry.change_note or '',
        before_snapshot=entry.before_snapshot,
        after_snapshot=entry.after_snapshot or {},
        created_at=entry.created_at,
    )


def list_song_history(song_id: str, limit: int = 30) -> schemas.SongUpdateHistoryListSchema:
    song = _get_song(song_id)
    entries = list(
        catalog_models.SongUpdateHistory.objects.filter(song=song)
        .select_related('admin_token')
        .order_by('-created_at', '-id')[:limit]
    )
    return schemas.SongUpdateHistoryListSchema(
        entries=[_history_to_schema(entry) for entry in entries],
    )


def revert_song_history(
    song_id: str,
    history_id: str,
    payload: schemas.AdminSongRevertInput | None,
    token: AdminToken,
    ip_address: str,
) -> catalog_models.Song:
    song = _get_song(song_id)
    try:
        entry = catalog_models.SongUpdateHistory.objects.filter(
            id=history_id,
            song=song,
        ).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'History entry "{history_id}" was not found')
    if entry is None:
        raise EntityNotFound(f'History entry "{history_id}" was not found')

    opts = payload or schemas.AdminSongRevertInput()
    snapshot = entry.before_snapshot if opts.target == 'before' else entry.after_snapshot
    if not snapshot or not isinstance(snapshot, dict):
        raise ValidationError(f'History entry has no "{opts.target}" snapshot to restore')

    before_snapshot = catalog_converters.song_to_schema(song).model_dump(mode='json')
    raw_versions = snapshot.get('versions') or []
    if not raw_versions:
        raise ValidationError('Snapshot contains no song versions to restore')

    with transaction.atomic():
        restored_title = (snapshot.get('title') or song.title).strip()
        if restored_title:
            song.title = restored_title
        snap_rank = snapshot.get('rank')
        song.rank = Decimal(str(snap_rank)) if snap_rank is not None else None
        song.metadata = validate_music_metadata(snapshot.get('metadata') or {})

        snap_artists = snapshot.get('artists') or []
        restored_artists = []
        for item in snap_artists:
            if not isinstance(item, dict):
                continue
            artist_obj = None
            raw_id = item.get('id')
            if raw_id:
                try:
                    artist_obj = catalog_models.Artist.objects.filter(id=raw_id).first()
                except (DjangoValidationError, ValueError):
                    artist_obj = None
            if artist_obj is None and item.get('name'):
                artist_obj, created = _resolve_or_create_artist_by_name(str(item['name']))
                if created:
                    catalog_database.record_artist_upsert(artist_obj)
            if artist_obj is not None:
                restored_artists.append(artist_obj)
        _set_song_artists(song, restored_artists)
        song.save()

        existing_ids = {str(v.id) for v in song.versions.all()}
        default_ver_id = snapshot.get('default_version_id')
        version_inputs = []
        for idx, v in enumerate(raw_versions):
            if not isinstance(v, dict):
                continue
            vid = str(v['id']) if v.get('id') and str(v['id']) in existing_ids else None
            is_default = (
                bool(v.get('is_default'))
                or (default_ver_id is not None and str(v.get('id')) == str(default_ver_id))
                or (idx == 0 and default_ver_id is None)
            )
            version_inputs.append(
                schemas.AdminSongVersionInput(
                    id=vid,
                    version_number=v.get('version_number'),
                    is_default=is_default,
                    language=v.get('language'),
                    content=v.get('content') or '',
                    metadata=v.get('metadata') or {},
                )
            )
        _replace_versions(song, version_inputs)
        change = catalog_database.record_song_upsert(song)
        default_note = (
            f'Reverted to {opts.target} snapshot of rev {entry.catalog_revision}'
            if entry.catalog_revision is not None
            else f'Reverted to {opts.target} snapshot'
        )
        _record_song_history(
            song,
            action='revert',
            catalog_revision=change.revision,
            token=token,
            change_note=opts.change_note or default_note,
            before_snapshot=before_snapshot,
            after_snapshot=change.payload,
        )
        _log(token, ip_address, 'song.revert', 'song', song.id)
    return song


def delete_song(song_id: str, token: AdminToken, ip_address: str):
    song = _get_song(song_id)
    with transaction.atomic():
        catalog_database.record_song_delete(song)
        _log(token, ip_address, 'song.delete', 'song', song.id)


def create_artist(
    payload: schemas.AdminArtistInput,
    token: AdminToken,
    ip_address: str,
) -> catalog_models.Artist:
    if catalog_models.Artist.objects.filter(name=payload.name).exists():
        raise AlreadyExists(f'Artist "{payload.name}" already exists')
    with transaction.atomic():
        artist = catalog_models.Artist.objects.create(name=payload.name)
        catalog_database.record_artist_upsert(artist)
        _log(token, ip_address, 'artist.create', 'artist', artist.id)
    return artist


def update_artist(
    artist_id: str,
    payload: schemas.AdminArtistInput,
    token: AdminToken,
    ip_address: str,
) -> catalog_models.Artist:
    artist = _get_artist(artist_id)
    if catalog_models.Artist.objects.filter(name=payload.name).exclude(pk=artist.pk).exists():
        raise AlreadyExists(f'Artist "{payload.name}" already exists')
    with transaction.atomic():
        artist.name = payload.name
        artist.save()
        catalog_database.record_artist_upsert(artist)
        for song in artist.songs.filter(deleted_at__isnull=True):
            catalog_database.record_song_upsert(song)
        _log(token, ip_address, 'artist.update', 'artist', artist.id)
    return artist


def _proposal_to_schema(proposal: proposal_models.SongProposal) -> schemas.AdminProposalSchema:
    return schemas.AdminProposalSchema(
        id=str(proposal.id),
        title=proposal.title,
        artist=proposal.artist_name,
        content=proposal.content,
        language=proposal.language,
        metadata=proposal.metadata or {},
        status=proposal.status,
        reviewer_note=proposal.reviewer_note or None,
        source=proposal.source,
        submitted_by=proposal.submitted_by_device_id,
        submitted_at=proposal.submitted_at,
        updated_at=proposal.updated_at,
        reviewed_at=proposal.reviewed_at,
        original_song_id=str(proposal.original_song_id) if proposal.original_song_id else None,
    )


def _get_proposal(proposal_id: str) -> proposal_models.SongProposal:
    try:
        proposal = proposal_models.SongProposal.objects.filter(id=proposal_id).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Proposal with id "{proposal_id}" was not found')
    if proposal is None:
        raise EntityNotFound(f'Proposal with id "{proposal_id}" was not found')
    return proposal


def list_proposals(
    status: str | None = None,
    cursor: str | None = None,
    limit: int = 50,
) -> schemas.AdminProposalListSchema:
    queryset = proposal_models.SongProposal.objects.all()
    if status:
        queryset = queryset.filter(status=status)
    queryset = queryset.order_by('-submitted_at', '-id')
    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    return schemas.AdminProposalListSchema(
        proposals=[_proposal_to_schema(proposal) for proposal in page],
        has_more=has_more,
        next_cursor=encode_cursor({'offset': offset + limit}) if has_more else None,
    )


def get_proposal(proposal_id: str) -> schemas.AdminProposalSchema:
    return _proposal_to_schema(_get_proposal(proposal_id))


def _split_metadata(metadata: dict) -> tuple[dict, dict]:
    song_metadata = {
        key: value for key, value in (metadata or {}).items()
        if key in SONG_METADATA_KEYS
    }
    version_metadata = {
        key: value for key, value in (metadata or {}).items()
        if key in VERSION_METADATA_KEYS
    }
    return song_metadata, version_metadata


def _append_proposal_version(
    song: catalog_models.Song,
    content: str,
    language: str | None,
    version_metadata: dict,
):
    next_number = max(
        [version.version_number for version in song.versions.all()] + [0]
    ) + 1
    song.versions.update(is_default=False)
    return catalog_models.SongVersion.objects.create(
        song=song,
        version_number=next_number,
        is_default=True,
        language=language,
        content=content,
        metadata=version_metadata,
    )


def _replace_default_proposal_version(
    song: catalog_models.Song,
    content: str,
    language: str | None,
    version_metadata: dict,
):
    default_ver = song.versions.filter(is_default=True, deleted_at__isnull=True).first()
    if default_ver is None:
        default_ver = song.versions.filter(deleted_at__isnull=True).order_by('version_number').first()
    if default_ver is None:
        return _append_proposal_version(song, content, language, version_metadata)
    default_ver.content = content
    if language is not None:
        default_ver.language = language
    default_ver.metadata = {**(default_ver.metadata or {}), **version_metadata}
    default_ver.is_default = True
    default_ver.updated_at = now()
    default_ver.save()
    return default_ver


def update_proposal(
    proposal_id: str,
    payload: schemas.AdminProposalUpdate,
    token: AdminToken,
    ip_address: str,
) -> schemas.AdminProposalSchema:
    proposal = _get_proposal(proposal_id)
    with transaction.atomic():
        if 'title' in payload.model_fields_set and payload.title is not None:
            proposal.title = payload.title.strip()
        if 'artist' in payload.model_fields_set:
            proposal.artist_name = payload.artist.strip() if payload.artist else None
        if 'content' in payload.model_fields_set and payload.content is not None:
            proposal.content = payload.content
        if 'language' in payload.model_fields_set:
            proposal.language = payload.language.strip().lower() if payload.language else None
        if 'metadata' in payload.model_fields_set and payload.metadata is not None:
            proposal.metadata = validate_music_metadata(payload.metadata)
        if 'reviewer_note' in payload.model_fields_set:
            proposal.reviewer_note = (payload.reviewer_note or '').strip()
        if 'original_song_id' in payload.model_fields_set:
            if payload.original_song_id:
                proposal.original_song = _get_song(payload.original_song_id)
            else:
                proposal.original_song = None
        proposal.updated_at = now()
        proposal.save()
        _log(token, ip_address, 'proposal.update', 'proposal', proposal.id)
    return _proposal_to_schema(proposal)


def approve_proposal(
    proposal_id: str,
    overrides: schemas.AdminProposalApprove | None,
    token: AdminToken,
    ip_address: str,
) -> schemas.AdminProposalSchema:
    proposal = _get_proposal(proposal_id)
    if proposal.status == 'approved':
        raise ValidationError('Proposal is already approved')

    overrides = overrides or schemas.AdminProposalApprove()
    title = (overrides.title or proposal.title).strip()
    artist_name = overrides.artist if overrides.artist is not None else proposal.artist_name
    content = overrides.content if overrides.content is not None else proposal.content
    language = overrides.language if overrides.language is not None else proposal.language
    reviewer_note = (
        overrides.reviewer_note.strip()
        if overrides.reviewer_note is not None
        else (proposal.reviewer_note or '')
    )
    merged_metadata = validate_music_metadata({
        **(proposal.metadata or {}),
        **(overrides.metadata or {}),
    })
    song_metadata, version_metadata = _split_metadata(merged_metadata)

    target_song = None
    if overrides.target_song_id:
        target_song = _get_song(overrides.target_song_id)
    elif proposal.original_song is not None and proposal.original_song.deleted_at is None:
        target_song = proposal.original_song

    with transaction.atomic():
        resolved_artists: list[catalog_models.Artist] | None = None
        if overrides.artist_ids is not None:
            resolved_artists = _load_artists(overrides.artist_ids)
        elif artist_name and artist_name.strip():
            artist, artist_created = _resolve_or_create_artist_by_name(artist_name)
            if artist_created:
                catalog_database.record_artist_upsert(artist)
            resolved_artists = [artist]

        before_snapshot = (
            catalog_converters.song_to_schema(target_song).model_dump(mode='json')
            if target_song is not None
            else None
        )

        if target_song is not None:
            song = target_song
            song.title = title
            if overrides.rank is not None:
                song.rank = Decimal(str(overrides.rank))
            song.metadata = {**(song.metadata or {}), **song_metadata}
            if resolved_artists is not None:
                _set_song_artists(song, resolved_artists)
            song.save()
            if overrides.version_mode == 'replace_default':
                _replace_default_proposal_version(song, content, language, version_metadata)
            else:
                _append_proposal_version(song, content, language, version_metadata)
        else:
            song = catalog_models.Song.objects.create(
                title=title,
                rank=Decimal(str(overrides.rank)) if overrides.rank is not None else None,
                metadata=song_metadata,
            )
            if resolved_artists:
                _set_song_artists(song, resolved_artists)
            catalog_models.SongVersion.objects.create(
                song=song,
                version_number=1,
                is_default=True,
                language=language,
                content=content,
                metadata=version_metadata,
            )

        change = catalog_database.record_song_upsert(song)
        _record_song_history(
            song,
            action='approve_proposal',
            catalog_revision=change.revision,
            token=token,
            change_note=reviewer_note or f'Approved proposal {proposal.id}',
            before_snapshot=before_snapshot,
            after_snapshot=change.payload,
        )

        proposal.title = title
        if resolved_artists is not None:
            proposal.artist_name = ', '.join(a.name for a in resolved_artists) or None
        elif artist_name is not None:
            proposal.artist_name = artist_name.strip() or None
        proposal.content = content
        proposal.language = language
        proposal.metadata = merged_metadata
        proposal.original_song = song
        proposal.reviewer_note = reviewer_note
        proposal.status = 'approved'
        proposal.reviewed_at = now()
        proposal.updated_at = now()
        proposal.save()
        _log(token, ip_address, 'proposal.approve', 'proposal', proposal.id)
    return _proposal_to_schema(proposal)


def reject_proposal(
    proposal_id: str,
    token: AdminToken,
    ip_address: str,
    reviewer_note: str | None = None,
) -> schemas.AdminProposalSchema:
    proposal = _get_proposal(proposal_id)
    with transaction.atomic():
        proposal.status = 'rejected'
        if reviewer_note is not None:
            proposal.reviewer_note = reviewer_note.strip()
        proposal.reviewed_at = now()
        proposal.updated_at = now()
        proposal.save(update_fields=['status', 'reviewer_note', 'reviewed_at', 'updated_at'])
        _log(token, ip_address, 'proposal.reject', 'proposal', proposal.id)
    return _proposal_to_schema(proposal)


def delete_proposal(proposal_id: str, token: AdminToken, ip_address: str):
    proposal = _get_proposal(proposal_id)
    with transaction.atomic():
        proposal.delete()
        _log(token, ip_address, 'proposal.delete', 'proposal', proposal_id)


def _get_feedback_thread(thread_id: str) -> feedback_models.FeedbackThread:
    try:
        thread = feedback_models.FeedbackThread.objects.filter(id=thread_id).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Feedback thread with id "{thread_id}" was not found')
    if thread is None:
        raise EntityNotFound(f'Feedback thread with id "{thread_id}" was not found')
    return thread


def _feedback_thread_schema(thread: feedback_models.FeedbackThread) -> schemas.AdminFeedbackThreadSchema:
    return schemas.AdminFeedbackThreadSchema(
        id=str(thread.id),
        account_id=thread.device_id,
        subject=thread.subject,
        category=thread.category,
        status=thread.status,
        metadata=thread.metadata or {},
        created_at=thread.created_at,
        updated_at=thread.updated_at,
        messages=[
            feedback_schemas.FeedbackMessageSchema(
                id=str(message.id),
                author_type=message.author_type,
                author_name=message.author_name,
                body=message.body,
                created_at=message.created_at,
                read_at=message.read_at,
            )
            for message in thread.messages.order_by('created_at')
        ],
    )


def list_feedback_threads(
    status: str | None = None,
    cursor: str | None = None,
    limit: int = 50,
) -> schemas.AdminFeedbackThreadListSchema:
    queryset = feedback_models.FeedbackThread.objects.all()
    if status:
        queryset = queryset.filter(status=status)
    queryset = queryset.order_by('-last_message_at', '-id')
    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]

    summaries = []
    for thread in page:
        last_message = thread.messages.order_by('-created_at').first()
        preview = last_message.body.replace('\n', ' ')[:120] if last_message else ''
        summaries.append(schemas.AdminFeedbackThreadSummarySchema(
            id=str(thread.id),
            account_id=thread.device_id,
            subject=thread.subject,
            category=thread.category,
            status=thread.status,
            last_message_at=thread.last_message_at,
            unread_count=thread.messages.filter(
                author_type='admin',
                read_at__isnull=True,
            ).count(),
            last_message_preview=preview,
            metadata=thread.metadata or {},
        ))

    unread_total = feedback_models.FeedbackMessage.objects.filter(
        author_type='admin',
        read_at__isnull=True,
    ).count()

    return schemas.AdminFeedbackThreadListSchema(
        threads=summaries,
        has_more=has_more,
        next_cursor=encode_cursor({'offset': offset + limit}) if has_more else None,
        unread_total=unread_total,
    )


def get_feedback_thread(thread_id: str) -> schemas.AdminFeedbackThreadSchema:
    return _feedback_thread_schema(_get_feedback_thread(thread_id))


def reply_to_feedback_thread(
    thread_id: str,
    body: str,
    token: AdminToken,
    ip_address: str,
) -> feedback_schemas.FeedbackMessageSchema:
    thread = _get_feedback_thread(thread_id)
    with transaction.atomic():
        message = feedback_models.FeedbackMessage.objects.create(
            thread=thread,
            author_type='admin',
            author_name=token.name,
            body=body,
        )
        _log(token, ip_address, 'feedback.reply', 'feedback_thread', thread.id)
    return feedback_schemas.FeedbackMessageSchema(
        id=str(message.id),
        author_type=message.author_type,
        author_name=message.author_name,
        body=message.body,
        created_at=message.created_at,
        read_at=message.read_at,
    )


def close_feedback_thread(
    thread_id: str,
    token: AdminToken,
    ip_address: str,
) -> schemas.AdminFeedbackThreadSchema:
    thread = _get_feedback_thread(thread_id)
    with transaction.atomic():
        thread.status = 'closed'
        thread.closed_at = now()
        thread.updated_at = now()
        thread.save(update_fields=['status', 'closed_at', 'updated_at'])
        _log(token, ip_address, 'feedback.close', 'feedback_thread', thread.id)
    return _feedback_thread_schema(thread)

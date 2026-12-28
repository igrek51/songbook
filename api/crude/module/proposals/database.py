import re
import unicodedata

from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction
from django.db.models import F

from crude.module.accounts.models import Account
from crude.module.admin_api.database import validate_music_metadata
from crude.module.catalog import converters as catalog_converters
from crude.module.catalog.models import Song
from crude.module.proposals import models, schemas
from crude.server.errors import AlreadyExists, EntityNotFound, ValidationError
from crude.utils.pagination import encode_cursor, get_offset
from crude.utils.time import now

_APOSTROPHE_RE = re.compile(r"['’`]")
_WHITESPACE_RE = re.compile(r'\s+')


def normalize_song_key(value: str) -> str:
    cleaned = _WHITESPACE_RE.sub(' ', value.strip()).lower()
    cleaned = _APOSTROPHE_RE.sub('', cleaned)
    cleaned = cleaned.replace('ł', 'l').replace('ß', 'ss').replace('đ', 'd').replace('ø', 'o')
    decomposed = unicodedata.normalize('NFKD', cleaned)
    return ''.join(ch for ch in decomposed if not unicodedata.combining(ch))


def find_existing_catalog_song(title: str, artist: str) -> Song | None:
    norm_title = normalize_song_key(title)
    norm_artist = normalize_song_key(artist)
    if not norm_title or not norm_artist:
        return None
    for song in Song.objects.filter(deleted_at__isnull=True).prefetch_related('song_artists__artist'):
        if normalize_song_key(song.title) != norm_title:
            continue
        artists = catalog_converters.ordered_song_artists(song)
        if not artists:
            continue
        artist_names = [a.name for a in artists]
        joined = ', '.join(artist_names)
        if normalize_song_key(joined) == norm_artist or any(
            normalize_song_key(name) == norm_artist for name in artist_names
        ):
            return song
    return None


def _ensure_original_song(original_song_id: str | None) -> Song | None:
    if not original_song_id:
        return None
    try:
        song = Song.objects.filter(
            id=original_song_id,
            deleted_at__isnull=True,
        ).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Original song with id "{original_song_id}" was not found')
    if song is None:
        raise EntityNotFound(f'Original song with id "{original_song_id}" was not found')
    return song


def proposal_to_schema(proposal: models.SongProposal) -> schemas.ProposalSchema:
    return schemas.ProposalSchema(
        id=str(proposal.id),
        title=proposal.title,
        artist=proposal.artist_name,
        content=proposal.content,
        language=proposal.language,
        metadata=proposal.metadata or {},
        status=proposal.status,
        reviewer_note=proposal.reviewer_note or None,
        original_song_id=str(proposal.original_song_id) if proposal.original_song_id else None,
        submitted_at=proposal.submitted_at,
        updated_at=proposal.updated_at,
    )


def create_proposal(account: Account, payload: schemas.ProposalCreate) -> schemas.ProposalSchema:
    original_song = _ensure_original_song(payload.original_song_id)
    metadata = validate_music_metadata(payload.metadata)
    if payload.app_version:
        metadata['app_version'] = payload.app_version
    proposal = models.SongProposal.objects.create(
        title=payload.title,
        artist_name=payload.artist,
        content=payload.content or '',
        language=payload.language,
        metadata=metadata,
        original_song=original_song,
        original_song_legacy_id=None,
        submitted_by=account,
        status='proposed',
        source='app',
    )
    return proposal_to_schema(proposal)


def get_own_proposal(account: Account, proposal_id: str) -> schemas.ProposalSchema:
    try:
        proposal = models.SongProposal.objects.filter(
            id=proposal_id,
            submitted_by=account,
        ).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Proposal with id "{proposal_id}" was not found')
    if proposal is None:
        raise EntityNotFound(f'Proposal with id "{proposal_id}" was not found')
    return proposal_to_schema(proposal)


def list_own_proposals(
    account: Account,
    cursor: str | None = None,
    limit: int = 50,
) -> schemas.ProposalListSchema:
    queryset = models.SongProposal.objects.filter(
        submitted_by=account,
    ).order_by('-submitted_at', '-id')
    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    return schemas.ProposalListSchema(
        proposals=[proposal_to_schema(proposal) for proposal in page],
        has_more=has_more,
        next_cursor=encode_cursor({'offset': offset + limit}) if has_more else None,
    )


def song_request_to_schema(
    req: models.MissingSongRequest,
    *,
    requested_at=None,
) -> schemas.SongRequestSchema:
    return schemas.SongRequestSchema(
        id=str(req.id),
        title=req.title,
        artist=req.artist_name,
        status=req.status,
        request_count=req.request_count,
        requested_at=requested_at or req.created_at,
        last_requested_at=req.last_requested_at,
    )


def create_song_request(
    account: Account,
    payload: schemas.SongRequestCreate,
) -> schemas.SongRequestSchema:
    title = payload.title.strip()
    artist = payload.artist.strip()
    if not title:
        raise ValidationError('Title cannot be empty.')
    if not artist:
        raise ValidationError('Artist cannot be empty.')

    existing_song = find_existing_catalog_song(title, artist)
    if existing_song is not None:
        artist_display = ', '.join(
            a.name for a in catalog_converters.ordered_song_artists(existing_song)
        )
        raise AlreadyExists(
            f'Song "{existing_song.title}" by {artist_display} is already in the official catalog.',
        )

    norm_title = normalize_song_key(title)
    norm_artist = normalize_song_key(artist)
    ts = now()

    with transaction.atomic():
        req, created = models.MissingSongRequest.objects.get_or_create(
            normalized_artist=norm_artist,
            normalized_title=norm_title,
            defaults={
                'title': title,
                'artist_name': artist,
                'request_count': 1,
                'status': 'open',
                'created_at': ts,
                'last_requested_at': ts,
            },
        )
        vote, vote_created = models.MissingSongRequestVote.objects.get_or_create(
            song_request=req,
            account=account,
            defaults={'created_at': ts},
        )
        if not created and vote_created:
            models.MissingSongRequest.objects.filter(id=req.id).update(
                request_count=F('request_count') + 1,
                last_requested_at=ts,
            )
            req.refresh_from_db()
        elif not created:
            models.MissingSongRequest.objects.filter(id=req.id).update(
                last_requested_at=ts,
            )
            req.refresh_from_db()

    return song_request_to_schema(req, requested_at=vote.created_at)


def list_own_song_requests(
    account: Account,
    cursor: str | None = None,
    limit: int = 50,
) -> schemas.SongRequestListSchema:
    queryset = (
        models.MissingSongRequestVote.objects.filter(account=account)
        .select_related('song_request')
        .order_by('-created_at', '-id')
    )
    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    return schemas.SongRequestListSchema(
        requests=[
            song_request_to_schema(vote.song_request, requested_at=vote.created_at)
            for vote in page
        ],
        has_more=has_more,
        next_cursor=encode_cursor({'offset': offset + limit}) if has_more else None,
    )


def list_all_song_requests(
    status: str | None = None,
    cursor: str | None = None,
    limit: int = 50,
) -> schemas.SongRequestListSchema:
    queryset = models.MissingSongRequest.objects.all()
    if status:
        queryset = queryset.filter(status=status)
    queryset = queryset.order_by('-request_count', '-last_requested_at', '-id')
    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    return schemas.SongRequestListSchema(
        requests=[song_request_to_schema(req) for req in page],
        has_more=has_more,
        next_cursor=encode_cursor({'offset': offset + limit}) if has_more else None,
    )


def update_song_request_status(request_id: str, status: str) -> schemas.SongRequestSchema:
    if status not in ('open', 'fulfilled', 'dismissed'):
        raise ValidationError('Status must be one of: open, fulfilled, dismissed')
    try:
        req = models.MissingSongRequest.objects.filter(id=request_id).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Song request with id "{request_id}" was not found')
    if req is None:
        raise EntityNotFound(f'Song request with id "{request_id}" was not found')
    req.status = status
    req.save(update_fields=['status'])
    return song_request_to_schema(req)

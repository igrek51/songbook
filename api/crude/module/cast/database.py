import secrets

from django.db import IntegrityError
from nuclear.sublog import log

from crude.module.cast import schemas, models
from crude.module.cast.events import (
    CastMembersUpdatedEvent,
    ChatMessageReceivedEvent,
    PlaylistClearedEvent,
    PlaylistPositionChangedEvent,
    PlaylistSelectedEvent,
    SongDeselectedEvent,
    SongScrolledEvent,
    SongSelectedEvent,
    SongTransposedEvent,
)
from crude.server.errors import EntityNotFound, UnauthorizedError, ValidationError
from crude.server.cache import Cache
from crude.utils.identity import new_uuid
from crude.utils.time import datetime_to_timestamp, now
from crude.module.metrics import metric_cast_session_created, metric_cast_member_joined, metric_cast_session_data_updated, metric_cast_chat_messages_sent


def create_or_rejoin_session(device_id: str, member_name: str, client_ip: str | None) -> schemas.CastSessionJoined:
    your_members = list(models.CastMember.objects.filter(private_device_id=device_id))
    your_members = [m for m in your_members if m.type == models.CastMemberType.OWNER.value] # only Owners

    if your_members:  # rejoin
        if len(your_members) > 1:
            log.warning('found multiple sessions for device', members=len(your_members))
        member: models.CastMember = your_members[0]
        session: models.CastSession = member.session
        session.update_time = now()
        session.save()
        log.info('member rejoined a Cast Session.', member_name=member.name, session=session.short_id, client_ip=client_ip)
        metric_cast_member_joined.inc()
        metric_cast_session_data_updated.inc()
        return schemas.CastSessionJoined(
            short_id=member.session.short_id,
            public_member_id=member.public_member_id,
            member_name=member.name,
            rejoined=True,
        )

    session, owner = create_session(device_id, member_name)
    log.info('new Cast Session created.', member_name=owner.name, session=session.short_id, client_ip=client_ip)
    metric_cast_member_joined.inc()
    return schemas.CastSessionJoined(
        short_id=session.short_id,
        public_member_id=owner.public_member_id,
        member_name=owner.name,
        rejoined=False,
    )


MAX_SHORT_ID_ATTEMPTS = 20


def generate_short_id() -> str:
    return f'{secrets.randbelow(1_000_000):06d}'


def create_session(device_id: str, member_name: str) -> tuple[models.CastSession, models.CastMember]:
    id = new_uuid()
    session_model: models.CastSession | None = None
    short_id = ''
    for _ in range(MAX_SHORT_ID_ATTEMPTS):
        short_id = generate_short_id()
        candidate = models.CastSession(
            id=id,
            short_id=short_id,
            create_time=now(),
            update_time=now(),
            ttl=3600,
        )
        try:
            candidate.save(force_insert=True)
            session_model = candidate
            break
        except IntegrityError:
            continue
    if session_model is None:
        raise RuntimeError('Unable to allocate unique Cast session short_id')

    member_model = create_member(device_id, member_name, models.CastMemberType.OWNER, session_model)
    Cache.get_cast_streamer().broadcast_event(short_id, CastMembersUpdatedEvent())
    metric_cast_session_data_updated.inc()
    metric_cast_session_created.inc()
    return session_model, member_model
    

def create_member(device_id: str, name: str, type: models.CastMemberType, session: models.CastSession) -> models.CastMember:
    member_model = models.CastMember(
        id=new_uuid(),
        private_device_id=device_id,
        public_member_id=new_uuid(),
        name=name,
        type=type.value,
        create_time=now(),
        session=session,
    )
    member_model.save()
    session.update_time = now()
    session.save()
    return member_model


def get_session_by_short_id(short_id: str) -> models.CastSession:
    try:
        return models.CastSession.objects.get(short_id=short_id)
    except models.CastSession.DoesNotExist:
        raise EntityNotFound(f'Cast Session with short_id "{short_id}" was not found')


def find_member_by_device_id(device_id: str, short_id: str) -> models.CastMember:
    try:
        return models.CastMember.objects.get(private_device_id=device_id, session__short_id=short_id)
    except models.CastMember.DoesNotExist:
        raise EntityNotFound(f'Device is not a member of Cast Session "{short_id}"')


def find_member_by_public_id(public_id: str, short_id: str) -> models.CastMember:
    try:
        return models.CastMember.objects.get(public_member_id=public_id, session__short_id=short_id)
    except models.CastMember.DoesNotExist:
        raise EntityNotFound(f'No member found with public id: "{public_id}" in Cast Session "{short_id}"')


def ensure_a_member(device_id: str, short_id: str) -> models.CastMember:
    try:
        return find_member_by_device_id(device_id, short_id)
    except EntityNotFound:
        raise UnauthorizedError(f"You're not a member of Cast Session #{short_id}")


def ensure_a_owner(device_id: str, short_id: str) -> models.CastMember:
    try:
        member = find_member_by_device_id(device_id, short_id)
    except EntityNotFound:
        raise UnauthorizedError(f"You're not a member of Cast Session #{short_id}")
    if member.type != models.CastMemberType.OWNER.value:
        raise UnauthorizedError(f"You're not an owner of Cast Session #{short_id}")
    return member


def get_session_owners(session: models.CastSession) -> list[models.CastMember]:
    return list(models.CastMember.objects.filter(session=session, type=models.CastMemberType.OWNER.value))


def join_session(device_id: str, member_name: str, short_id: str, client_ip: str | None) -> schemas.CastSessionJoined:
    session = get_session_by_short_id(short_id)
    
    existing_members = list(models.CastMember.objects.filter(private_device_id=device_id))
    if existing_members:  # rejoin
        member: models.CastMember = existing_members[0]
        session.update_time = now()
        session.save()  
        log.info('Guest rejoined a Cast Session', member_name=member_name, session=short_id, client_ip=client_ip)
        Cache.get_cast_streamer().broadcast_event(session.short_id, CastMembersUpdatedEvent())
        metric_cast_member_joined.inc()
        metric_cast_session_data_updated.inc()
        return schemas.CastSessionJoined(
            short_id=short_id,
            public_member_id=member.public_member_id,
            member_name=member.name,
            rejoined=True,
        )

    member = create_member(device_id, member_name, models.CastMemberType.GUEST, session)
    log.info('Guest joined a Cast Session', member_name=member.name, session=session.short_id, client_ip=client_ip)
    Cache.get_cast_streamer().broadcast_event(session.short_id, CastMembersUpdatedEvent())
    metric_cast_member_joined.inc()
    metric_cast_session_data_updated.inc()
    return schemas.CastSessionJoined(
        short_id=session.short_id,
        public_member_id=member.public_member_id,
        member_name=member.name,
        rejoined=False,
    )


def rejoin_session(device_id: str, client_ip: str | None) -> schemas.CastSessionJoined:
    existing_members = list(models.CastMember.objects.filter(private_device_id=device_id))
    if not existing_members:
        raise EntityNotFound('You are not a member of any Cast Session')

    if len(existing_members) > 1:
        log.warning('found multiple sessions for device', members=len(existing_members))
    member: models.CastMember = existing_members[0]
    session: models.CastSession = member.session
    session.update_time = now()
    session.save()
    log.info('member rejoined a Cast Session.', member_name=member.name, session=session.short_id, client_ip=client_ip)
    metric_cast_member_joined.inc()
    metric_cast_session_data_updated.inc()
    return schemas.CastSessionJoined(
        short_id=member.session.short_id,
        public_member_id=member.public_member_id,
        member_name=member.name,
        rejoined=True,
    )


def drop_from_session(device_id: str, short_id: str):
    session = get_session_by_short_id(short_id)
    member = find_member_by_device_id(device_id, short_id)
    member.delete()
    log.info('Member dropped from a Cast Session', member_name=member.name, session=session.short_id)

    # make other members owners if there are no owners left
    owners = get_session_owners(session)
    if not owners:
        members = list(models.CastMember.objects.filter(session=session))
        if members:
            for member in members:
                member.type = models.CastMemberType.OWNER.value
                member.save()
            log.info('No owners left in the Cast session, other members are now owners', members=len(members), session=session.short_id)
        else:
            log.info('No members left in the Cast session, deleting it', session=session.short_id)
            session.delete()

    metric_cast_session_data_updated.inc()
    metric_cast_session_data_updated.inc()
    Cache.get_cast_streamer().broadcast_event(session.short_id, CastMembersUpdatedEvent())


def promote_member(member_public_id: str, session: models.CastSession, owner: models.CastMember):
    member: models.CastMember = find_member_by_public_id(member_public_id, session.short_id)
    member.type = models.CastMemberType.OWNER.value
    member.save()
    session.update_time = now()
    session.save()
    log.info('Member promoted to Presenter', session=session.short_id, member=member.name, promoted_by=owner.name)
    metric_cast_session_data_updated.inc()
    Cache.get_cast_streamer().broadcast_event(session.short_id, CastMembersUpdatedEvent())


def select_cast_song(session: models.CastSession, member: models.CastMember, payload: schemas.CastSongSelected):
    session.song_id = payload.id
    session.song_chosen_by = member.public_member_id
    session.song_title = payload.title
    session.song_artist = payload.artist
    session.song_content = payload.content
    session.song_chords_notation_id = payload.chords_notation_id
    session.song_metadata = payload.metadata or {}
    session.song_transposition = payload.song_transposition
    session.scroll_view_start = 0
    session.scroll_view_end = 0
    session.scroll_fraction = None
    session.scroll_visible_text = None
    session.scroll_mode = None
    session.update_time = now()
    session.save()

    Cache.get_cast_streamer().broadcast_event(session.short_id, SongSelectedEvent(
        id=payload.id,
        title=payload.title,
        artist=payload.artist,
        chords_notation_id=payload.chords_notation_id,
        chosen_by=member.public_member_id,
        song_transposition=payload.song_transposition,
    ))
    metric_cast_session_data_updated.inc()
    log.info('Cast Song selected', song_title=payload.title, song_artist=payload.artist, member=member.name, session=session.short_id)


def deselect_cast_song(session: models.CastSession, member: models.CastMember):
    session.song_id = None
    session.song_chosen_by = None
    session.song_title = None
    session.song_artist = None
    session.song_content = None
    session.song_chords_notation_id = None
    session.song_metadata = None
    session.song_transposition = None
    session.scroll_view_start = 0
    session.scroll_view_end = 0
    session.scroll_fraction = None
    session.scroll_visible_text = None
    session.scroll_mode = None
    session.update_time = now()
    session.save()

    Cache.get_cast_streamer().broadcast_event(session.short_id, SongDeselectedEvent())
    metric_cast_session_data_updated.inc()
    log.info('Cast song cleared out', member=member.name, session=session.short_id)


def scroll_cast_song(session: models.CastSession, member: models.CastMember, payload: schemas.CastScroll):
    session.scroll_view_start = payload.view_start
    session.scroll_view_end = payload.view_end
    session.scroll_fraction = payload.scroll_fraction
    session.scroll_visible_text = payload.visible_text
    session.scroll_mode = payload.mode
    session.update_time = now()
    session.save()

    Cache.get_cast_streamer().broadcast_event(session.short_id, SongScrolledEvent(
        view_start=payload.view_start,
        view_end=payload.view_end,
        visible_text=payload.visible_text,
        mode=payload.mode,
        scroll_fraction=payload.scroll_fraction,
    ))
    metric_cast_session_data_updated.inc()
    log.debug('Cast Song scrolled', view_start=payload.view_start, view_end=payload.view_end, member=member.name, session=session.short_id)


def transpose_cast_song(session: models.CastSession, member: models.CastMember, payload: schemas.CastTranspose):
    session.song_transposition = payload.transposed_by
    session.update_time = now()
    session.save()

    Cache.get_cast_streamer().broadcast_event(session.short_id, SongTransposedEvent(
        transposed_by=payload.transposed_by,
    ))
    metric_cast_session_data_updated.inc()
    log.debug('Cast Song transposed', transposed_by=payload.transposed_by, member=member.name, session=session.short_id)


def set_playlist(session: models.CastSession, member: models.CastMember, payload: schemas.CastPlaylistSelected):
    if not payload.songs:
        raise ValidationError('Playlist is empty')
    playlist = schemas.CastPlaylist(
        name=payload.name or 'Playlist',
        playlist_short_id=payload.playlist_short_id,
        current_index=0,
        songs=payload.songs,
    )

    session.playlist = playlist.model_dump()
    session.update_time = now()
    session.save()

    Cache.get_cast_streamer().broadcast_event(session.short_id, PlaylistSelectedEvent(
        session=session.short_id,
        timestamp=datetime_to_timestamp(session.update_time),
        playlist_short_id=playlist.playlist_short_id,
        current_index=playlist.current_index,
    ))
    metric_cast_session_data_updated.inc()
    log.info(
        'Cast Playlist selected',
        playlist_name=playlist.name,
        songs=len(playlist.songs),
        member=member.name,
        session=session.short_id,
    )
    return playlist


def get_playlist(session: models.CastSession) -> schemas.CastPlaylist | None:
    if session.playlist is None:
        return None
    return schemas.CastPlaylist.model_validate(session.playlist)


def clear_playlist(session: models.CastSession, member: models.CastMember) -> None:
    session.playlist = None
    session.update_time = now()
    session.save()

    Cache.get_cast_streamer().broadcast_event(
        session.short_id,
        PlaylistClearedEvent(
            session=session.short_id,
            timestamp=datetime_to_timestamp(session.update_time),
        ),
    )
    metric_cast_session_data_updated.inc()
    log.info('Cast Playlist cleared', member=member.name, session=session.short_id)


def select_playlist_item(
    session: models.CastSession,
    member: models.CastMember,
    payload: schemas.CastPlaylistSelect,
) -> schemas.CastPlaylist:
    playlist = get_playlist(session)
    if playlist is None:
        raise ValidationError('Cast session has no playlist')

    index = payload.index
    if payload.song_id is not None:
        index = next(
            (item_index for item_index, song in enumerate(playlist.songs) if song.id == payload.song_id),
            None,
        )
        if index is None:
            raise EntityNotFound(f'Playlist song "{payload.song_id}" was not found')
    if index is None:
        raise ValidationError('Either index or song_id is required')
    if index < 0 or index >= len(playlist.songs):
        raise ValidationError('Playlist index is out of range')

    song = playlist.songs[index]
    select_cast_song(session, member, schemas.CastSongSelected(
        id=song.id,
        title=song.title,
        artist=song.artist,
        content=song.content,
        chords_notation_id=song.chords_notation_id,
        song_transposition=None,
        metadata=song.metadata,
    ))

    playlist.current_index = index
    session.playlist = playlist.model_dump()
    session.save(update_fields=['playlist'])
    Cache.get_cast_streamer().broadcast_event(session.short_id, PlaylistPositionChangedEvent(
        playlist_short_id=playlist.playlist_short_id,
        current_index=index,
        song_id=song.id,
    ))
    metric_cast_session_data_updated.inc()
    log.info(
        'Cast Playlist position changed',
        playlist_name=playlist.name,
        index=index,
        song_id=song.id,
        session=session.short_id,
    )
    return playlist


def move_playlist_item(
    session: models.CastSession,
    member: models.CastMember,
    delta: int,
) -> schemas.CastPlaylist:
    playlist = get_playlist(session)
    if playlist is None:
        raise ValidationError('Cast session has no playlist')
    target_index = playlist.current_index + delta
    if target_index < 0 or target_index >= len(playlist.songs):
        raise ValidationError('Playlist index is out of range')
    return select_playlist_item(
        session,
        member,
        schemas.CastPlaylistSelect(index=target_index),
    )


def create_chat_message(session: models.CastSession, member: models.CastMember, text: str):
    message = models.CastChatMessage(
        id=new_uuid(),
        create_time=now(),
        session=session,
        author=member.name,
        text=text,
    )
    message.save()

    Cache.get_cast_streamer().broadcast_event(session.short_id, ChatMessageReceivedEvent(
        timestamp=datetime_to_timestamp(message.create_time),
        author=member.name,
        text=text,
    ))
    metric_cast_session_data_updated.inc()
    metric_cast_chat_messages_sent.inc()
    log.info('Cast Chat message sent', member=member.name, msg=text, session=session.short_id)

from crude.module.cast import schemas
from crude.module.cast import models
from crude.utils.time import datetime_to_timestamp


def session_to_schema(model: models.CastSession) -> schemas.CastSession:
    member_models = model.members.all().order_by('create_time')
    members = [member_to_schema(model) for model in member_models]

    chat_message_models = model.chat_messages.all().order_by('create_time')
    chat_messages = [chat_message_to_schema(model) for model in chat_message_models]
    song = session_to_song_schema(model)
    scroll = session_to_scroll_schema(model)
    playlist = session_to_playlist_schema(model)

    return schemas.CastSession(
        short_id=model.short_id,
        create_timestamp=datetime_to_timestamp(model.create_time),
        update_timestamp=datetime_to_timestamp(model.update_time),
        ttl=model.ttl,
        members=members,
        song=song,
        playlist=playlist,
        scroll=scroll,
        chat_messages=chat_messages,
        song_transposition=model.song_transposition,
    )


def session_to_playlist_schema(model: models.CastSession) -> schemas.CastPlaylist | None:
    if model.playlist is None:
        return None
    return schemas.CastPlaylist.model_validate(model.playlist)


def member_to_schema(model: models.CastMember) -> schemas.CastMember:
    return schemas.CastMember(
        public_member_id=model.public_member_id,
        name=model.name,
        type=model.type,
    )


def session_to_song_schema(model: models.CastSession) -> schemas.CastSong | None:
    if model.song_id is None:
        return None
    return schemas.CastSong(
        id=model.song_id,
        chosen_by=model.song_chosen_by,
        title=model.song_title,
        artist=model.song_artist,
        content=model.song_content,
        chords_notation_id=model.song_chords_notation_id,
        metadata=model.song_metadata or {},
    )


def session_to_scroll_schema(model: models.CastSession) -> schemas.CastScroll | None:
    return schemas.CastScroll(
        view_start=model.scroll_view_start,
        view_end=model.scroll_view_end,
        visible_text=model.scroll_visible_text,
        mode=model.scroll_mode,
        scroll_fraction=model.scroll_fraction,
    )


def chat_message_to_schema(model: models.CastChatMessage) -> schemas.CastChatMessage:
    return schemas.CastChatMessage(
        timestamp=datetime_to_timestamp(model.create_time),
        author=model.author,
        text=model.text,
    )

import json
import hashlib

from crude.module.sync import models


def hash_editor_session_model(session_id: str, songs: list[models.EditorSong]) -> str:
    songs.sort(key=lambda song: song.id)
    buffer: str = json.dumps({
        'id': session_id,
        'songs': [{
            'id': song.id,
            'title': song.title,
            'artist': song.artist,
            'content': song.content,
            'chords_notation_id': song.chords_notation_id,
        } for song in songs]
    })
    return hashlib.sha256(buffer.encode('utf-8')).hexdigest()


def hash_editor_song_model(song: models.EditorSong) -> str:
    """Generate STD Song Content hash"""
    buffer = '\n'.join([
        song.title,
        song.artist or '',
        song.content,
        str(song.chords_notation_id),
    ])
    return hashlib.sha256(buffer.encode('utf-8')).hexdigest()


def short_hash(h: str) -> str:
    return h[:8]

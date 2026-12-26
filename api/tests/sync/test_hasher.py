

from crude.module.sync import models
from crude.module.sync.hasher import hash_editor_song_model


def test_std_song_content_hash():
    hush = hash_editor_song_model(models.EditorSong(
        title='Echoes',
        artist='Pink Floyd',
        content='[c# A c# A]\n[c# A E H C]\nążśźęćół',
        chords_notation_id=1,
    ))
    assert hush == '4c15db58214cd2b66fd99f53587d470d0185fe92cc4a1c82d998a201a017808c'

    hush = hash_editor_song_model(models.EditorSong(
        title='Echoes',
        artist=None,
        content='[c# A c# A]\n[c# A E H C]\nążśźęćół',
        chords_notation_id=1,
    ))
    assert hush == '48e0dd6326f61fcc08412c47be7293f7ec797e73080f2c3c531749a3d7c237da'

import sqlite3
from datetime import datetime, timedelta
from io import StringIO
from pathlib import Path

import pytest
from django.core.management import call_command

from crude.module.catalog.models import (
    Artist,
    CatalogChange,
    CatalogState,
    CatalogVersion,
    Song,
    SongVersion,
)
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.proposals.models import SongProposal


def create_catalog_db(path: Path):
    connection = sqlite3.connect(path)
    connection.executescript(
        '''
        CREATE TABLE songs_category (
            id integer PRIMARY KEY,
            type_id integer NOT NULL,
            name varchar(512)
        );
        CREATE TABLE songs_song (
            id integer PRIMARY KEY,
            title varchar(512) NOT NULL,
            content text,
            version_number integer NOT NULL,
            create_time datetime NOT NULL,
            update_time datetime NOT NULL,
            comment text,
            preferred_key varchar(128),
            is_locked bool NOT NULL,
            lock_password varchar(512),
            author varchar(512),
            language varchar(8),
            metre varchar(128),
            rank decimal,
            initial_delay decimal,
            scroll_speed decimal,
            chords_notation integer,
            tags varchar(512),
            state integer NOT NULL
        );
        CREATE TABLE songs_song_categories (
            id integer PRIMARY KEY,
            song_id integer NOT NULL,
            category_id integer NOT NULL
        );
        CREATE TABLE songs_info (
            id integer PRIMARY KEY,
            name varchar(512) NOT NULL,
            value varchar(512)
        );
        '''
    )
    connection.executemany(
        'INSERT INTO songs_category (id, type_id, name) VALUES (?, ?, ?)',
        [
            (1, 3, 'Artist A'),
            (2, 3, 'Artist B'),
            (3, 2, 'OTHERS'),
        ],
    )
    connection.executemany(
        '''
        INSERT INTO songs_song (
            id, title, content, version_number, create_time, update_time,
            comment, preferred_key, is_locked, lock_password, author, language,
            metre, rank, initial_delay, scroll_speed, chords_notation, tags, state
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [
            (
                1, 'Song One', '[C] one', 1,
                '2024-01-01 10:00:00', '2024-01-02 11:00:00',
                'comment', 'C', 0, None, 'Author', 'en', '4/4', 4.5,
                1.5, 0.5, 1, 'rock', 1,
            ),
            (
                2, 'Locked Song', '[D] two', 1,
                '2024-01-01 10:00:00', '2024-01-02 11:00:00',
                None, 'D', 1, 'secret', None, 'en', None, None,
                None, None, 1, None, 1,
            ),
            (
                3, 'Other Song', '[E] three', 1,
                '2024-01-01 10:00:00', '2024-01-02 11:00:00',
                None, None, 0, None, None, 'pl', None, None,
                None, None, 1, None, 1,
            ),
        ],
    )
    connection.executemany(
        'INSERT INTO songs_song_categories (id, song_id, category_id) VALUES (?, ?, ?)',
        [
            (1, 1, 1),
            (2, 1, 2),
            (3, 2, 1),
            (4, 3, 3),
        ],
    )
    connection.executemany(
        'INSERT INTO songs_info (id, name, value) VALUES (?, ?, ?)',
        [
            (1, 'version_number', '91'),
            (2, 'schema_version', '5'),
            (3, 'version_date', '2024-04-19'),
        ],
    )
    connection.commit()
    connection.close()


def create_proposals_db(path: Path):
    connection = sqlite3.connect(path)
    connection.executescript(
        '''
        CREATE TABLE songs_song (
            id integer PRIMARY KEY,
            title varchar(512) NOT NULL,
            category_name varchar(512),
            content text,
            version_number integer,
            create_time datetime NOT NULL,
            update_time datetime NOT NULL,
            comment text,
            preferred_key varchar(128),
            metre varchar(128),
            author varchar(512),
            language varchar(8),
            scroll_speed decimal,
            initial_delay decimal,
            chords_notation integer,
            original_song_id integer,
            status integer NOT NULL
        );
        '''
    )
    connection.executemany(
        '''
        INSERT INTO songs_song (
            id, title, category_name, content, version_number, create_time,
            update_time, comment, preferred_key, metre, author, language,
            scroll_speed, initial_delay, chords_notation, original_song_id, status
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [
            (
                446, 'Shenandoah', 'Szanty', 'lyrics', 1,
                '2020-06-08 15:13:24', '2020-08-08 11:26:06',
                'proposal comment', 'C', '4/4', None, 'pl', None, None, 1, 1, 2,
            ),
            (
                458, 'Stary Bryg', 'Szanty', 'lyrics', 1,
                '2020-06-08 15:15:00', '2020-06-08 15:15:00',
                None, None, None, None, 'pl', None, None, 1, None, 3,
            ),
        ],
    )
    connection.commit()
    connection.close()


def create_feedback_db(path: Path):
    connection = sqlite3.connect(path)
    connection.executescript(
        '''
        CREATE TABLE contact_contactmessage (
            id integer PRIMARY KEY,
            message text NOT NULL,
            author text,
            datetime datetime NOT NULL,
            application_id integer,
            ip_address text,
            subject text,
            category text,
            hash text,
            origin_id integer,
            title text
        );
        '''
    )
    recent = (datetime.now() - timedelta(days=1)).strftime('%Y-%m-%d %H:%M:%S')
    old = (datetime.now() - timedelta(days=100)).strftime('%Y-%m-%d %H:%M:%S')
    connection.executemany(
        '''
        INSERT INTO contact_contactmessage (
            id, message, author, datetime, application_id, ip_address,
            subject, category, hash, origin_id, title
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [
            (1, 'Recent feedback', 'Alice', recent, 1, '127.0.0.1', 'Subject', 'Wrong chords', 'abc', 1, 'Song'),
            (2, 'Old feedback', 'Bob', old, 1, '127.0.0.1', 'Old', 'Other', 'def', 1, 'Old'),
        ],
    )
    connection.commit()
    connection.close()


@pytest.mark.django_db(transaction=True)
def test_import_legacy_is_idempotent(tmp_path):
    catalog = tmp_path / 'songs.sqlite'
    proposals = tmp_path / 'proposals.sqlite'
    feedback = tmp_path / 'feedback.sqlite'
    create_catalog_db(catalog)
    create_proposals_db(proposals)
    create_feedback_db(feedback)

    output = StringIO()
    call_command(
        'import_legacy',
        catalog=str(catalog),
        proposals=str(proposals),
        feedback=str(feedback),
        stdout=output,
    )

    assert Artist.objects.count() == 2
    assert Song.objects.count() == 2
    assert SongVersion.objects.count() == 2
    assert not Song.objects.filter(legacy_id=2).exists()
    song = Song.objects.get(legacy_id=1)
    assert song.artists.count() == 2
    assert song.metadata['author'] == 'Author'
    version = song.versions.get()
    assert version.is_default
    assert version.language == 'en'
    assert version.metadata['chords_notation'] == 1
    assert CatalogState.objects.get(pk=1).version == 91
    assert CatalogVersion.objects.get(version=91).song_count == 2
    assert SongProposal.objects.count() == 2
    assert SongProposal.objects.get(legacy_id=446).status == 'proposed'
    assert SongProposal.objects.get(legacy_id=446).original_song == song
    assert FeedbackThread.objects.count() == 1
    assert FeedbackMessage.objects.count() == 1
    assert FeedbackThread.objects.get().metadata['application_id'] == 1
    assert CatalogChange.objects.count() == 4

    first_counts = (
        Artist.objects.count(),
        Song.objects.count(),
        SongVersion.objects.count(),
        SongProposal.objects.count(),
        FeedbackThread.objects.count(),
        FeedbackMessage.objects.count(),
        CatalogChange.objects.count(),
    )
    call_command(
        'import_legacy',
        catalog=str(catalog),
        proposals=str(proposals),
        feedback=str(feedback),
        stdout=StringIO(),
    )
    second_counts = (
        Artist.objects.count(),
        Song.objects.count(),
        SongVersion.objects.count(),
        SongProposal.objects.count(),
        FeedbackThread.objects.count(),
        FeedbackMessage.objects.count(),
        CatalogChange.objects.count(),
    )
    assert second_counts == first_counts


@pytest.mark.django_db(transaction=True)
def test_import_legacy_does_not_downgrade_catalog_version(tmp_path):
    catalog = tmp_path / 'songs.sqlite'
    create_catalog_db(catalog)

    call_command('import_legacy', catalog=str(catalog), stdout=StringIO())
    CatalogState.objects.filter(pk=1).update(version=999)

    call_command('import_legacy', catalog=str(catalog), stdout=StringIO())

    assert CatalogState.objects.get(pk=1).version == 999


@pytest.mark.django_db(transaction=True)
def test_import_legacy_dry_run_writes_nothing(tmp_path):
    catalog = tmp_path / 'songs.sqlite'
    proposals = tmp_path / 'proposals.sqlite'
    feedback = tmp_path / 'feedback.sqlite'
    create_catalog_db(catalog)
    create_proposals_db(proposals)
    create_feedback_db(feedback)

    output = StringIO()
    call_command(
        'import_legacy',
        catalog=str(catalog),
        proposals=str(proposals),
        feedback=str(feedback),
        dry_run=True,
        stdout=output,
    )

    assert Artist.objects.count() == 0
    assert Song.objects.count() == 0
    assert SongVersion.objects.count() == 0
    assert SongProposal.objects.count() == 0
    assert FeedbackThread.objects.count() == 0
    assert CatalogChange.objects.count() == 0
    assert 'Dry run' in output.getvalue()

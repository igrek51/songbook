import sqlite3
import uuid
from contextlib import nullcontext
from datetime import datetime, time, timedelta, timezone as datetime_timezone
from decimal import Decimal
from pathlib import Path

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone
from django.utils.dateparse import parse_date, parse_datetime

from crude.module.accounts.models import Account
from crude.module.catalog.converters import artist_to_schema, song_to_schema
from crude.module.catalog.models import (
    Artist,
    CatalogChange,
    CatalogState,
    CatalogVersion,
    Song,
    SongArtist,
    SongVersion,
)
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.proposals.models import SongProposal
from crude.utils.time import now

LEGACY_NAMESPACE = uuid.uuid5(uuid.NAMESPACE_URL, 'https://songbook.igrek.dev/legacy')
DEFAULT_FEEDBACK_RETENTION_DAYS = 90
LEGACY_FEEDBACK_ACCOUNT_ID = 'legacy-import'


def legacy_uuid(kind: str, old_id) -> uuid.UUID:
    return uuid.uuid5(LEGACY_NAMESPACE, f'{kind}:{old_id}')


def parse_dt(value) -> datetime:
    if isinstance(value, datetime):
        dt = value
    else:
        dt = parse_datetime(str(value)) if value else None
    if dt is None:
        return now()
    if timezone.is_naive(dt):
        dt = timezone.make_aware(dt, timezone.get_current_timezone())
    return dt.astimezone(datetime_timezone.utc)


def parse_date_value(value) -> datetime | None:
    if not value:
        return None
    if isinstance(value, datetime):
        return parse_dt(value)
    date = parse_date(str(value))
    if date is None:
        return parse_dt(value)
    return timezone.make_aware(
        datetime.combine(date, time.min),
        timezone.get_current_timezone(),
    ).astimezone(datetime_timezone.utc)


def decimal_or_none(value):
    if value is None or value == '':
        return None
    return Decimal(str(value))


def float_or_none(value):
    if value is None or value == '':
        return None
    return float(value)


def int_or_none(value):
    if value is None or value == '':
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def compact(**values):
    return {key: value for key, value in values.items() if value is not None and value != ''}


class Command(BaseCommand):
    help = 'Import legacy django_chords, chords_antechamber, and feedback_gateway data.'

    def add_arguments(self, parser):
        parser.add_argument('--catalog', type=str, help='Path to the legacy django_chords songs.sqlite')
        parser.add_argument('--proposals', type=str, help='Path to the legacy chords_antechamber songs.sqlite')
        parser.add_argument('--feedback', type=str, help='Path to the legacy feedback_gateway db.sqlite')
        parser.add_argument('--dry-run', action='store_true', help='Read and validate without writing')
        parser.add_argument(
            '--feedback-retention-days',
            type=int,
            default=DEFAULT_FEEDBACK_RETENTION_DAYS,
            help='Skip feedback older than this many days',
        )

    def handle(self, *args, **options):
        self.dry_run = options['dry_run']
        self.feedback_retention_days = options['feedback_retention_days']
        self.summary = {}
        paths = {
            'catalog': options.get('catalog'),
            'proposals': options.get('proposals'),
            'feedback': options.get('feedback'),
        }
        if not any(paths.values()):
            raise CommandError('Provide at least one of --catalog, --proposals, or --feedback')

        if self.dry_run:
            self.stdout.write(self.style.WARNING('Dry run: no database writes will be made'))
            context = nullcontext()
        else:
            context = transaction.atomic()

        with context:
            if paths['catalog']:
                self._import_catalog(self._connect(paths['catalog']))
            if paths['proposals']:
                self._import_proposals(self._connect(paths['proposals']))
            if paths['feedback']:
                self._import_feedback(self._connect(paths['feedback']))

            if not self.dry_run and any(paths.values()):
                self._seed_changes_if_empty()

        self._print_summary()

    def _connect(self, path: str) -> sqlite3.Connection:
        source = Path(path).expanduser()
        if not source.exists():
            raise CommandError(f'Legacy database not found: {source}')
        connection = sqlite3.connect(f'{source.resolve().as_uri()}?mode=ro', uri=True)
        connection.row_factory = sqlite3.Row
        return connection

    def _increment(self, key: str, amount: int = 1):
        self.summary[key] = self.summary.get(key, 0) + amount

    def _require_table(self, connection: sqlite3.Connection, table: str, source: str):
        row = connection.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
            (table,),
        ).fetchone()
        if row is None:
            raise CommandError(f'Table {table} not found in {source}')

    def _import_catalog(self, connection: sqlite3.Connection):
        self._require_table(connection, 'songs_category', 'catalog database')
        self._require_table(connection, 'songs_song', 'catalog database')
        self._require_table(connection, 'songs_song_categories', 'catalog database')

        artists_by_legacy_id = {}
        categories = connection.execute('SELECT id, type_id, name FROM songs_category').fetchall()
        for category in categories:
            if category['type_id'] != 3 or not category['name']:
                self._increment('catalog_categories_skipped')
                continue
            artist = self._upsert_artist(category['id'], category['name'])
            if artist is not None:
                artists_by_legacy_id[category['id']] = artist

        songs = connection.execute('SELECT * FROM songs_song').fetchall()
        for row in songs:
            if row['is_locked']:
                self._increment('catalog_songs_locked_skipped')
                self.stdout.write(self.style.WARNING(f"Skipping locked song legacy_id={row['id']}"))
                continue
            if row['state'] != 1:
                self._increment('catalog_songs_unpublished_skipped')
                continue
            if self.dry_run:
                self._increment('catalog_songs_would_import')
                continue

            song = self._upsert_song(row)
            if song is None:
                continue
            category_ids = [
                relation['category_id']
                for relation in connection.execute(
                    'SELECT category_id FROM songs_song_categories WHERE song_id = ?',
                    (row['id'],),
                ).fetchall()
            ]
            ordered_artists = [
                artists_by_legacy_id[category_id]
                for category_id in category_ids
                if category_id in artists_by_legacy_id
            ]
            SongArtist.objects.filter(song=song).delete()
            if ordered_artists:
                unique_artists = []
                seen = set()
                for artist in ordered_artists:
                    if artist.id not in seen:
                        seen.add(artist.id)
                        unique_artists.append(artist)
                SongArtist.objects.bulk_create([
                    SongArtist(song=song, artist=artist, position=idx)
                    for idx, artist in enumerate(unique_artists)
                ])
            self._upsert_version(song, row)

        if not self.dry_run:
            self._upsert_catalog_state(connection)

    def _upsert_artist(self, legacy_id: int, name: str) -> Artist | None:
        if self.dry_run:
            return None
        artist = Artist.objects.filter(legacy_id=legacy_id).first()
        if artist is not None:
            artist.name = name
            artist.updated_at = now()
            artist.save()
            self._increment('catalog_artists_updated')
            return artist
        artist = Artist.objects.filter(name=name).first()
        if artist is not None:
            if artist.legacy_id is None:
                artist.legacy_id = legacy_id
                artist.updated_at = now()
                artist.save()
            self._increment('catalog_artists_reused')
            return artist
        artist = Artist.objects.create(
            id=legacy_uuid('artist', legacy_id),
            legacy_id=legacy_id,
            name=name,
        )
        self._increment('catalog_artists_created')
        return artist

    def _upsert_song(self, row) -> Song | None:
        existing = Song.objects.filter(legacy_id=row['id']).first()
        metadata = compact(
            author=row['author'],
            comment=row['comment'],
            tags=row['tags'],
        )
        defaults = {
            'title': row['title'],
            'rank': decimal_or_none(row['rank']),
            'metadata': metadata,
            'created_at': parse_dt(row['create_time']),
            'updated_at': parse_dt(row['update_time']),
            'deleted_at': None,
        }
        if existing is not None:
            for key, value in defaults.items():
                setattr(existing, key, value)
            existing.save()
            self._increment('catalog_songs_updated')
            return existing
        song = Song.objects.create(
            id=legacy_uuid('song', row['id']),
            legacy_id=row['id'],
            **defaults,
        )
        self._increment('catalog_songs_created')
        return song

    def _upsert_version(self, song: Song, row):
        version_number = row['version_number'] or 1
        metadata = compact(
            chords_notation=row['chords_notation'],
            metre=row['metre'],
            scroll_speed=float_or_none(row['scroll_speed']),
            initial_delay=float_or_none(row['initial_delay']),
        )
        defaults = {
            'song': song,
            'version_number': version_number,
            'is_default': True,
            'language': row['language'] or None,
            'content': row['content'] or '',
            'metadata': metadata,
            'created_at': parse_dt(row['create_time']),
            'updated_at': parse_dt(row['update_time']),
            'deleted_at': None,
        }
        version = SongVersion.objects.filter(legacy_id=row['id']).first()
        if version is not None:
            for key, value in defaults.items():
                setattr(version, key, value)
            version.save()
            self._increment('catalog_versions_updated')
            return version
        version = SongVersion.objects.create(
            id=legacy_uuid('song_version', row['id']),
            legacy_id=row['id'],
            **defaults,
        )
        self._increment('catalog_versions_created')
        return version

    def _upsert_catalog_state(self, connection: sqlite3.Connection):
        self._require_table(connection, 'songs_info', 'catalog database')
        info = {
            row['name']: row['value']
            for row in connection.execute('SELECT name, value FROM songs_info').fetchall()
        }
        version = int_or_none(info.get('version_number')) or 0
        schema_version = int_or_none(info.get('schema_version')) or 1
        published_at = parse_date_value(info.get('version_date')) or now()
        song_count = Song.objects.filter(deleted_at__isnull=True).count()

        current_state = CatalogState.objects.filter(pk=1).first()
        if current_state is not None and current_state.version > version:
            self.stdout.write(self.style.WARNING(
                f'Existing catalog version {current_state.version} is newer than imported {version}; keeping it'
            ))
            return

        CatalogState.objects.update_or_create(
            pk=1,
            defaults={
                'version': version,
                'schema_version': schema_version,
                'published_at': published_at,
                'notes': 'Imported from django_chords',
            },
        )
        CatalogVersion.objects.update_or_create(
            version=version,
            defaults={
                'published_at': published_at,
                'song_count': song_count,
                'notes': 'Imported from django_chords',
            },
        )
        self._increment('catalog_state_imported')
        self.stdout.write(f'Catalog state: version={version}, schema={schema_version}')

    def _seed_changes_if_empty(self):
        if CatalogChange.objects.exists():
            self.stdout.write(self.style.WARNING('Catalog changes already exist; skipping change seeding'))
            return
        changes = []
        for artist in Artist.objects.all().order_by('name'):
            changes.append(CatalogChange(
                entity_type='artist',
                entity_id=artist.id,
                operation='upsert',
                changed_at=artist.updated_at,
                payload=artist_to_schema(artist).model_dump(mode='json'),
            ))
        for song in Song.objects.prefetch_related('versions', 'artists').order_by('title'):
            changes.append(CatalogChange(
                entity_type='song',
                entity_id=song.id,
                operation='upsert',
                changed_at=song.updated_at,
                payload=song_to_schema(song).model_dump(mode='json'),
            ))
        CatalogChange.objects.bulk_create(changes)
        self._increment('catalog_changes_seeded', len(changes))

    def _import_proposals(self, connection: sqlite3.Connection):
        self._require_table(connection, 'songs_song', 'proposals database')
        status_map = {
            1: 'approved',
            2: 'proposed',
            3: 'custom',
            4: 'approved',
            5: 'abandoned',
        }
        rows = connection.execute('SELECT * FROM songs_song').fetchall()
        for row in rows:
            if self.dry_run:
                self._increment('proposals_would_import')
                continue
            original_song = None
            original_legacy_id = int_or_none(row['original_song_id'])
            if original_legacy_id is not None:
                original_song = Song.objects.filter(legacy_id=original_legacy_id).first()
            metadata = compact(
                chords_notation=row['chords_notation'],
                metre=row['metre'],
                author=row['author'],
                comment=row['comment'],
                scroll_speed=float_or_none(row['scroll_speed']),
                initial_delay=float_or_none(row['initial_delay']),
                original_song_id=original_legacy_id,
            )
            defaults = {
                'title': row['title'],
                'artist_name': row['category_name'] or None,
                'content': row['content'] or '',
                'language': row['language'] or None,
                'metadata': metadata,
                'original_song': original_song,
                'original_song_legacy_id': original_legacy_id,
                'submitted_by': None,
                'status': status_map.get(row['status'], 'proposed'),
                'submitted_at': parse_dt(row['create_time']),
                'updated_at': parse_dt(row['update_time']),
                'source': 'import',
            }
            proposal = SongProposal.objects.filter(legacy_id=row['id']).first()
            if proposal is not None:
                for key, value in defaults.items():
                    setattr(proposal, key, value)
                proposal.save()
                self._increment('proposals_updated')
            else:
                SongProposal.objects.create(
                    id=legacy_uuid('proposal', row['id']),
                    legacy_id=row['id'],
                    **defaults,
                )
                self._increment('proposals_created')

    def _import_feedback(self, connection: sqlite3.Connection):
        self._require_table(connection, 'contact_contactmessage', 'feedback database')
        cutoff = now() - timedelta(days=self.feedback_retention_days)
        legacy_account = None
        if not self.dry_run:
            legacy_account, _ = Account.objects.get_or_create(
                id=LEGACY_FEEDBACK_ACCOUNT_ID,
                defaults={'display_name': 'Imported legacy feedback'},
            )

        rows = connection.execute('SELECT * FROM contact_contactmessage').fetchall()
        for row in rows:
            created_at = parse_dt(row['datetime'])
            if created_at < cutoff:
                self._increment('feedback_threads_skipped_old')
                continue
            if self.dry_run:
                self._increment('feedback_threads_would_import')
                continue

            thread_metadata = compact(
                application_id=row['application_id'],
                origin_id=row['origin_id'],
                ip_address=row['ip_address'],
                hash=row['hash'],
                title=row['title'],
            )
            thread_defaults = {
                'account': legacy_account,
                'subject': row['subject'] or None,
                'category': row['category'] or None,
                'status': 'closed',
                'metadata': thread_metadata,
                'created_at': created_at,
                'updated_at': created_at,
                'last_message_at': created_at,
                'closed_at': created_at,
            }
            thread_id = legacy_uuid('feedback_thread', row['id'])
            thread = FeedbackThread.objects.filter(id=thread_id).first()
            if thread is not None:
                for key, value in thread_defaults.items():
                    setattr(thread, key, value)
                thread.save()
                self._increment('feedback_threads_updated')
            else:
                thread = FeedbackThread.objects.create(id=thread_id, **thread_defaults)
                self._increment('feedback_threads_created')

            message_id = legacy_uuid('feedback_message', row['id'])
            message_defaults = {
                'thread': thread,
                'author_type': 'user',
                'author_account': legacy_account,
                'author_name': row['author'] or None,
                'body': row['message'],
                'created_at': created_at,
                'read_at': created_at,
            }
            message = FeedbackMessage.objects.filter(id=message_id).first()
            if message is not None:
                for key, value in message_defaults.items():
                    setattr(message, key, value)
                message.save()
            else:
                FeedbackMessage.objects.create(id=message_id, **message_defaults)

    def _print_summary(self):
        self.stdout.write('')
        self.stdout.write(self.style.SUCCESS('Legacy import summary'))
        if not self.summary:
            self.stdout.write('  nothing to do')
            return
        for key in sorted(self.summary):
            self.stdout.write(f'  {key}: {self.summary[key]}')

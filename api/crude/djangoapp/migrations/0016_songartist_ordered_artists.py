from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):

    dependencies = [
        ('djangoapp', '0015_drop_shares_tables'),
    ]

    operations = [
        migrations.SeparateDatabaseAndState(
            database_operations=[
                migrations.RunSQL(
                    sql='ALTER TABLE djangoapp_song_artists ADD COLUMN position integer NOT NULL DEFAULT 0;',
                    reverse_sql='ALTER TABLE djangoapp_song_artists DROP COLUMN position;',
                ),
            ],
            state_operations=[
                migrations.CreateModel(
                    name='SongArtist',
                    fields=[
                        (
                            'id',
                            models.AutoField(
                                auto_created=True,
                                primary_key=True,
                                serialize=False,
                                verbose_name='ID',
                            ),
                        ),
                        ('position', models.PositiveIntegerField(default=0)),
                        (
                            'artist',
                            models.ForeignKey(
                                on_delete=django.db.models.deletion.CASCADE,
                                related_name='song_artists',
                                to='djangoapp.artist',
                            ),
                        ),
                        (
                            'song',
                            models.ForeignKey(
                                on_delete=django.db.models.deletion.CASCADE,
                                related_name='song_artists',
                                to='djangoapp.song',
                            ),
                        ),
                    ],
                    options={
                        'db_table': 'djangoapp_song_artists',
                        'ordering': ['position', 'artist__name', 'id'],
                    },
                ),
                migrations.AddConstraint(
                    model_name='songartist',
                    constraint=models.UniqueConstraint(
                        fields=('song', 'artist'),
                        name='catalog_song_artist_unique',
                    ),
                ),
                migrations.AlterField(
                    model_name='song',
                    name='artists',
                    field=models.ManyToManyField(
                        blank=True,
                        related_name='songs',
                        through='djangoapp.SongArtist',
                        to='djangoapp.artist',
                    ),
                ),
            ],
        ),
    ]

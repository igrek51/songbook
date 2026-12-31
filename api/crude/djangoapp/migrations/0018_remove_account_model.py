from django.db import migrations, models


def copy_account_ids_to_device_ids(apps, schema_editor):
    FeedbackThread = apps.get_model('djangoapp', 'FeedbackThread')
    for row in FeedbackThread.objects.all().only('id', 'account_id'):
        if row.account_id:
            FeedbackThread.objects.filter(pk=row.pk).update(device_id=row.account_id)

    FeedbackMessage = apps.get_model('djangoapp', 'FeedbackMessage')
    for row in FeedbackMessage.objects.exclude(author_account_id__isnull=True).only(
        'id', 'author_account_id'
    ):
        FeedbackMessage.objects.filter(pk=row.pk).update(author_device_id=row.author_account_id)

    SongProposal = apps.get_model('djangoapp', 'SongProposal')
    for row in SongProposal.objects.exclude(submitted_by_id__isnull=True).only(
        'id', 'submitted_by_id'
    ):
        SongProposal.objects.filter(pk=row.pk).update(submitted_by_device_id=row.submitted_by_id)

    MissingSongRequestVote = apps.get_model('djangoapp', 'MissingSongRequestVote')
    for row in MissingSongRequestVote.objects.all().only('id', 'account_id'):
        if row.account_id:
            MissingSongRequestVote.objects.filter(pk=row.pk).update(device_id=row.account_id)


class Migration(migrations.Migration):

    dependencies = [
        ('djangoapp', '0017_castsession_scroll_fraction'),
    ]

    operations = [
        migrations.AddField(
            model_name='feedbackthread',
            name='device_id',
            field=models.CharField(db_index=True, default='', max_length=64),
        ),
        migrations.AddField(
            model_name='feedbackmessage',
            name='author_device_id',
            field=models.CharField(blank=True, max_length=64, null=True),
        ),
        migrations.AddField(
            model_name='songproposal',
            name='submitted_by_device_id',
            field=models.CharField(blank=True, db_index=True, max_length=64, null=True),
        ),
        migrations.AddField(
            model_name='missingsongrequestvote',
            name='device_id',
            field=models.CharField(db_index=True, default='', max_length=64),
        ),
        migrations.RunPython(copy_account_ids_to_device_ids, migrations.RunPython.noop),
        migrations.RemoveConstraint(
            model_name='missingsongrequestvote',
            name='uniq_missing_song_request_vote_account',
        ),
        migrations.RemoveField(
            model_name='feedbackthread',
            name='account',
        ),
        migrations.RemoveField(
            model_name='feedbackmessage',
            name='author_account',
        ),
        migrations.RemoveField(
            model_name='songproposal',
            name='submitted_by',
        ),
        migrations.RemoveField(
            model_name='missingsongrequestvote',
            name='account',
        ),
        migrations.AlterField(
            model_name='feedbackthread',
            name='device_id',
            field=models.CharField(db_index=True, max_length=64),
        ),
        migrations.AlterField(
            model_name='missingsongrequestvote',
            name='device_id',
            field=models.CharField(db_index=True, max_length=64),
        ),
        migrations.AddConstraint(
            model_name='missingsongrequestvote',
            constraint=models.UniqueConstraint(
                fields=('song_request', 'device_id'),
                name='uniq_missing_song_request_vote_device',
            ),
        ),
        migrations.DeleteModel(
            name='Account',
        ),
    ]

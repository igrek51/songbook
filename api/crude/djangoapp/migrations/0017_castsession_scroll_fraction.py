from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('djangoapp', '0016_songartist_ordered_artists'),
    ]

    operations = [
        migrations.AddField(
            model_name='castsession',
            name='scroll_fraction',
            field=models.FloatField(blank=True, null=True),
        ),
    ]

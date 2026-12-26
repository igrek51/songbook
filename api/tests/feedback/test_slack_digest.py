from io import StringIO
from unittest.mock import patch

import pytest
import schedule
from django.core.management import call_command

from crude.module.accounts.models import Account
from crude.module.config import Config
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.feedback.slack_digest import (
    build_slack_digest,
    run_scheduled_slack_digest,
)
from crude.module.proposals.models import SongProposal
from crude.module.scheduler import _schedule_tasks


@pytest.mark.django_db
def test_slack_digest_skips_when_empty():
    text, counts = build_slack_digest(since_hours=24)
    assert text is None
    assert counts['new_feedback_threads'] == 0
    assert counts['new_proposals'] == 0

    out = StringIO()
    call_command('send_slack_digest', stdout=out)
    assert 'skipping Slack digest' in out.getvalue()


@pytest.mark.django_db
def test_slack_digest_formats_feedback_and_proposals():
    account = Account.objects.create(id='c5' * 16, display_name='Tester')
    thread = FeedbackThread.objects.create(
        account=account,
        subject='Missing Beatles song',
        category='missing_song',
        metadata={'app_version': '2.0.0', 'platform': 'web iOS'},
    )
    FeedbackMessage.objects.create(
        thread=thread,
        author_type='user',
        author_account=account,
        body='Could you add Blackbird with fingerpicking tabs?',
    )
    proposal = SongProposal.objects.create(
        title='Blackbird',
        artist_name='The Beatles',
        content='[G]Blackbird singing in the dead of night',
        submitted_by=account,
        status='proposed',
    )
    SongProposal.objects.create(
        title='Already Approved',
        artist_name='Someone',
        content='[C]Done',
        submitted_by=account,
        status='approved',
    )

    text, counts = build_slack_digest(
        since_hours=24,
        admin_base_url='https://songbook.igrek.dev/admin/',
    )
    assert text is not None
    assert counts['new_feedback_threads'] == 1
    assert counts['new_proposals'] == 1
    assert 'Missing Beatles song' in text
    assert '[web iOS · v2.0.0]' in text
    assert f'/djangoapp/feedbackthread/{thread.id}/change/' in text
    assert 'Blackbird - The Beatles' in text
    assert f'/djangoapp/songproposal/{proposal.id}/change/' in text
    assert 'Already Approved' not in text


@pytest.mark.django_db
def test_send_slack_digest_command_dry_run_and_post():
    account = Account.objects.create(id='d6' * 16)
    thread = FeedbackThread.objects.create(account=account, subject='Autoscroll idea')
    FeedbackMessage.objects.create(
        thread=thread,
        author_type='user',
        author_account=account,
        body='Please allow finer speed increments.',
    )

    dry_out = StringIO()
    call_command('send_slack_digest', '--dry-run', stdout=dry_out)
    assert 'Autoscroll idea' in dry_out.getvalue()

    post_out = StringIO()
    with patch(
        'crude.djangoapp.management.commands.send_slack_digest.send_slack_digest',
        return_value=200,
    ) as mock_send:
        call_command(
            'send_slack_digest',
            '--webhook-url',
            'https://hooks.slack.com/services/T00/B00/XXX',
            stdout=post_out,
        )
        assert mock_send.call_count == 1
        called_url, called_text = mock_send.call_args.args
        assert called_url == 'https://hooks.slack.com/services/T00/B00/XXX'
        assert 'Autoscroll idea' in called_text
    assert 'Sent Slack digest (HTTP 200)' in post_out.getvalue()


@pytest.mark.django_db
def test_run_scheduled_slack_digest_and_scheduler_registration(monkeypatch):
    # Skips quietly when SLACK_DIGEST_WEBHOOK_URL is not configured.
    monkeypatch.delenv('SLACK_DIGEST_WEBHOOK_URL', raising=False)
    assert run_scheduled_slack_digest(force=True) is False

    # Posts when webhook is configured and new items exist.
    account = Account.objects.create(id='e7' * 16)
    SongProposal.objects.create(
        title='Wish You Were Here',
        artist_name='Pink Floyd',
        content='[Em7]So, so you think you can [G]tell',
        submitted_by=account,
        status='proposed',
    )
    monkeypatch.setenv(
        'SLACK_DIGEST_WEBHOOK_URL',
        'https://hooks.slack.com/services/T00/B00/ZZZ',
    )
    with patch(
        'crude.module.feedback.slack_digest.send_slack_digest',
        return_value=200,
    ) as mock_send:
        assert run_scheduled_slack_digest(since_hours=24) is True
        assert mock_send.call_count == 1
        called_url, called_text = mock_send.call_args.args
        assert called_url == 'https://hooks.slack.com/services/T00/B00/ZZZ'
        assert 'Wish You Were Here - Pink Floyd' in called_text

    # Verify built-in scheduler registers daily 20:00 job cleanly.
    schedule.clear()
    try:
        monkeypatch.delenv('SLACK_DIGEST_TIME', raising=False)
        _schedule_tasks(Config())
        digest_jobs = [
            job for job in schedule.jobs
            if job.job_func.func is run_scheduled_slack_digest
        ]
        assert len(digest_jobs) == 1
        assert digest_jobs[0].at_time.hour == 20
        assert digest_jobs[0].at_time.minute == 0
    finally:
        schedule.clear()

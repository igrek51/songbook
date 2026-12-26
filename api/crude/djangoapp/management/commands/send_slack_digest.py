import os

from django.core.management.base import BaseCommand, CommandError

from crude.module.feedback.slack_digest import (
    DEFAULT_ADMIN_BASE_URL,
    build_slack_digest,
    send_slack_digest,
)


class Command(BaseCommand):
    help = 'Send a daily Slack digest of new user feedback threads and pending song proposals.'

    def add_arguments(self, parser):
        parser.add_argument(
            '--since-hours',
            type=int,
            default=24,
            help='Lookback window in hours (default: 24).',
        )
        parser.add_argument(
            '--webhook-url',
            type=str,
            default=None,
            help='Slack Incoming Webhook URL (defaults to SLACK_DIGEST_WEBHOOK_URL env var).',
        )
        parser.add_argument(
            '--admin-url',
            type=str,
            default=None,
            help='Base URL for admin links (defaults to SONGBOOK_ADMIN_BASE_URL).',
        )
        parser.add_argument(
            '--dry-run',
            action='store_true',
            help='Print the formatted digest to stdout without posting to Slack.',
        )
        parser.add_argument(
            '--force',
            action='store_true',
            help='Send digest even when there are no new items in the lookback window.',
        )

    def handle(self, *args, **options):
        since_hours = options['since_hours']
        admin_url = (
            options['admin_url']
            or os.environ.get('SONGBOOK_ADMIN_BASE_URL')
            or DEFAULT_ADMIN_BASE_URL
        )
        dry_run = bool(options['dry_run'])
        force = bool(options['force'])

        text, counts = build_slack_digest(
            since_hours=since_hours,
            admin_base_url=admin_url,
            force=force,
        )
        if text is None:
            self.stdout.write(
                f'No new feedback or proposals in the last {since_hours}h; skipping Slack digest.'
            )
            return

        if dry_run:
            self.stdout.write(text)
            return

        webhook_url = (
            options['webhook_url']
            or os.environ.get('SLACK_DIGEST_WEBHOOK_URL')
            or ''
        ).strip()
        if not webhook_url:
            raise CommandError(
                'Missing Slack webhook URL. Set SLACK_DIGEST_WEBHOOK_URL or pass --webhook-url.'
            )

        status = send_slack_digest(webhook_url, text)
        self.stdout.write(
            self.style.SUCCESS(
                f'Sent Slack digest (HTTP {status}): '
                f'{counts["new_feedback_threads"]} feedback, '
                f'{counts["new_proposals"]} proposals.'
            )
        )

from __future__ import annotations

import json
import os
import urllib.request
from datetime import timedelta

from nuclear.sublog import logger

from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.proposals.models import MissingSongRequest, SongProposal
from crude.utils.time import now

DEFAULT_ADMIN_BASE_URL = 'https://songbook.igrek.dev/admin/'


def build_slack_digest(
    *,
    since_hours: int = 24,
    admin_base_url: str = DEFAULT_ADMIN_BASE_URL,
    force: bool = False,
) -> tuple[str | None, dict[str, int]]:
    base = admin_base_url.rstrip('/')
    cutoff = now() - timedelta(hours=since_hours)

    new_user_messages = list(
        FeedbackMessage.objects.filter(
            author_type='user',
            created_at__gte=cutoff,
        )
        .select_related('thread')
        .order_by('-created_at')
    )
    threads_by_id: dict[str, tuple[FeedbackThread, str]] = {}
    for msg in new_user_messages:
        tid = str(msg.thread_id)
        if tid not in threads_by_id:
            threads_by_id[tid] = (msg.thread, msg.body.strip())

    new_proposals = list(
        SongProposal.objects.filter(
            status='proposed',
            submitted_at__gte=cutoff,
        ).order_by('-submitted_at')
    )

    new_song_requests = list(
        MissingSongRequest.objects.filter(
            status='open',
            last_requested_at__gte=cutoff,
        ).order_by('-request_count', '-last_requested_at')
    )

    total_open_threads = FeedbackThread.objects.filter(status='open').count()
    total_pending_proposals = SongProposal.objects.filter(status='proposed').count()
    total_open_song_requests = MissingSongRequest.objects.filter(status='open').count()

    counts = {
        'new_feedback_threads': len(threads_by_id),
        'new_proposals': len(new_proposals),
        'new_song_requests': len(new_song_requests),
        'open_feedback_threads': total_open_threads,
        'pending_proposals': total_pending_proposals,
        'open_song_requests': total_open_song_requests,
    }

    if not force and not threads_by_id and not new_proposals and not new_song_requests:
        return None, counts

    lines: list[str] = [
        f'*Songbook Daily Digest* (last {since_hours}h)',
        (
            f'New feedback threads: *{len(threads_by_id)}* '
            f'(total open: {total_open_threads}) | '
            f'New proposals: *{len(new_proposals)}* '
            f'(total pending: {total_pending_proposals}) | '
            f'Missing song requests: *{len(new_song_requests)}* '
            f'(total open: {total_open_song_requests})'
        ),
    ]

    if threads_by_id:
        lines.append('')
        lines.append('*Feedback*')
        for tid, (thread, preview) in list(threads_by_id.items())[:15]:
            subject = thread.subject or f'Thread {tid[:8]}'
            snippet = preview.replace('\n', ' ')
            if len(snippet) > 90:
                snippet = snippet[:87] + '...'
            meta = thread.metadata if isinstance(thread.metadata, dict) else {}
            env_parts = []
            if meta.get('platform'):
                env_parts.append(str(meta['platform']))
            if meta.get('app_version'):
                env_parts.append(f"v{meta['app_version']}")
            env_tag = f" [{' · '.join(env_parts)}]" if env_parts else ''
            link = f'{base}/djangoapp/feedbackthread/{tid}/change/'
            lines.append(f'- <{link}|{subject}>{env_tag}: {snippet}')

    if new_proposals:
        lines.append('')
        lines.append('*Song Proposals*')
        for prop in new_proposals[:15]:
            label = f'{prop.title} - {prop.artist_name}' if prop.artist_name else prop.title
            tag = ' (update)' if prop.original_song_id else ''
            link = f'{base}/djangoapp/songproposal/{prop.id}/change/'
            lines.append(f'- <{link}|{label}>{tag}')

    if new_song_requests:
        lines.append('')
        lines.append('*Missing Song Requests*')
        for req in new_song_requests[:15]:
            link = f'{base}/djangoapp/missingsongrequest/{req.id}/change/'
            lines.append(f'- <{link}|{req.artist_name} - {req.title}> (x{req.request_count})')

    lines.append('')
    lines.append(f'Admin panel: {base}/')

    return '\n'.join(lines), counts


def send_slack_digest(
    webhook_url: str,
    text: str,
    *,
    timeout: float = 10.0,
) -> int:
    payload = json.dumps({'text': text}).encode('utf-8')
    req = urllib.request.Request(
        webhook_url,
        data=payload,
        headers={'Content-Type': 'application/json; charset=utf-8'},
        method='POST',
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return int(resp.status)


def run_scheduled_slack_digest(
    *,
    since_hours: int = 24,
    force: bool = False,
) -> bool:
    webhook_url = os.environ.get('SLACK_DIGEST_WEBHOOK_URL', '').strip()
    if not webhook_url:
        return False

    admin_url = (
        os.environ.get('SONGBOOK_ADMIN_BASE_URL', '').strip()
        or DEFAULT_ADMIN_BASE_URL
    )
    text, counts = build_slack_digest(
        since_hours=since_hours,
        admin_base_url=admin_url,
        force=force,
    )
    if text is None:
        logger.info(
            f'Slack digest: no new feedback or proposals in last {since_hours}h; skipped',
        )
        return False

    status = send_slack_digest(webhook_url, text)
    logger.info(
        f'Slack digest sent (HTTP {status}): '
        f'{counts["new_feedback_threads"]} feedback, {counts["new_proposals"]} proposals',
    )
    return True

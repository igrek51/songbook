from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction

from crude.module.accounts.models import Account
from crude.module.feedback import models, schemas
from crude.server.errors import EntityNotFound
from crude.utils.pagination import encode_cursor, get_offset
from crude.utils.time import now


def message_to_schema(message: models.FeedbackMessage) -> schemas.FeedbackMessageSchema:
    return schemas.FeedbackMessageSchema(
        id=str(message.id),
        author_type=message.author_type,
        author_name=message.author_name,
        body=message.body,
        created_at=message.created_at,
        read_at=message.read_at,
    )


def _unread_count(thread: models.FeedbackThread) -> int:
    return thread.messages.filter(
        author_type='admin',
        read_at__isnull=True,
    ).count()


def thread_to_schema(thread: models.FeedbackThread) -> schemas.FeedbackThreadSchema:
    messages = thread.messages.order_by('created_at')
    return schemas.FeedbackThreadSchema(
        id=str(thread.id),
        subject=thread.subject,
        category=thread.category,
        status=thread.status,
        created_at=thread.created_at,
        updated_at=thread.updated_at,
        unread_count=_unread_count(thread),
        messages=[message_to_schema(message) for message in messages],
    )


def create_thread(
    account: Account,
    payload: schemas.FeedbackThreadCreate,
) -> schemas.FeedbackThreadCreatedSchema:
    created_at = now()
    with transaction.atomic():
        thread = models.FeedbackThread.objects.create(
            account=account,
            subject=payload.subject,
            category=payload.category,
            status='open',
            metadata=payload.metadata or {},
            created_at=created_at,
            updated_at=created_at,
            last_message_at=created_at,
        )
        models.FeedbackMessage.objects.create(
            thread=thread,
            author_type='user',
            author_account=account,
            author_name=account.display_name,
            body=payload.message,
            created_at=created_at,
        )
    return schemas.FeedbackThreadCreatedSchema(
        id=str(thread.id),
        status=thread.status,
        created_at=thread.created_at,
        unread_count=0,
    )


def _get_own_thread(account: Account, thread_id: str) -> models.FeedbackThread:
    try:
        thread = models.FeedbackThread.objects.filter(
            id=thread_id,
            account=account,
        ).first()
    except (DjangoValidationError, ValueError):
        raise EntityNotFound(f'Feedback thread with id "{thread_id}" was not found')
    if thread is None:
        raise EntityNotFound(f'Feedback thread with id "{thread_id}" was not found')
    return thread


def get_thread(account: Account, thread_id: str) -> schemas.FeedbackThreadSchema:
    return thread_to_schema(_get_own_thread(account, thread_id))


def list_threads(
    account: Account,
    status: str | None = None,
    cursor: str | None = None,
    limit: int = 50,
) -> schemas.FeedbackThreadListSchema:
    queryset = models.FeedbackThread.objects.filter(account=account)
    if status:
        queryset = queryset.filter(status=status)
    queryset = queryset.order_by('-last_message_at', '-id')

    offset = get_offset(cursor)
    page = list(queryset[offset:offset + limit + 1])
    has_more = len(page) > limit
    page = page[:limit]
    next_cursor = encode_cursor({'offset': offset + limit}) if has_more else None

    summaries = []
    for thread in page:
        last_message = thread.messages.order_by('-created_at').first()
        preview = ''
        if last_message is not None:
            preview = last_message.body.replace('\n', ' ')[:120]
        summaries.append(schemas.FeedbackThreadSummarySchema(
            id=str(thread.id),
            subject=thread.subject,
            status=thread.status,
            last_message_at=thread.last_message_at,
            unread_count=_unread_count(thread),
            last_message_preview=preview,
        ))

    unread_total = models.FeedbackMessage.objects.filter(
        thread__account=account,
        author_type='admin',
        read_at__isnull=True,
    ).count()

    return schemas.FeedbackThreadListSchema(
        threads=summaries,
        next_cursor=next_cursor,
        has_more=has_more,
        unread_total=unread_total,
    )


def add_message(
    account: Account,
    thread_id: str,
    payload: schemas.FeedbackMessageCreate,
) -> schemas.FeedbackMessageSchema:
    thread = _get_own_thread(account, thread_id)
    created_at = now()
    with transaction.atomic():
        message = models.FeedbackMessage.objects.create(
            thread=thread,
            author_type='user',
            author_account=account,
            author_name=account.display_name,
            body=payload.body,
            created_at=created_at,
        )
        thread.status = 'open'
        thread.updated_at = created_at
        thread.last_message_at = created_at
        thread.save(update_fields=['status', 'updated_at', 'last_message_at'])
    return message_to_schema(message)


def mark_read(account: Account, thread_id: str) -> schemas.FeedbackReadSchema:
    thread = _get_own_thread(account, thread_id)
    updated = thread.messages.filter(
        author_type='admin',
        read_at__isnull=True,
    ).update(read_at=now())
    return schemas.FeedbackReadSchema(updated=updated)


def delete_thread(account: Account, thread_id: str):
    thread = _get_own_thread(account, thread_id)
    thread.delete()

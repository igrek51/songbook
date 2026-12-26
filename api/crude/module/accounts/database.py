from crude.module.accounts import models, schemas
from crude.module.feedback.database import list_threads as list_feedback_threads
from crude.module.feedback.models import FeedbackMessage
from crude.module.proposals.database import (
    list_own_proposals,
    list_own_song_requests,
)
from crude.module.proposals.schemas import ProposalListSchema, SongRequestListSchema


def account_to_schema(account: models.Account) -> schemas.AccountSchema:
    unread_feedback_count = FeedbackMessage.objects.filter(
        thread__account=account,
        author_type='admin',
        read_at__isnull=True,
    ).count()
    return schemas.AccountSchema(
        id=account.id,
        display_name=account.display_name,
        created_at=account.created_at,
        last_seen_at=account.last_seen_at,
        proposal_count=account.proposals.count(),
        share_count=0,
        unread_feedback_count=unread_feedback_count,
    )


def update_account(account: models.Account, payload: schemas.AccountUpdate) -> schemas.AccountSchema:
    if 'display_name' in payload.model_fields_set:
        account.display_name = payload.display_name
        account.save(update_fields=['display_name'])
    return account_to_schema(account)


def delete_account(account: models.Account):
    account.delete()


def list_own_proposals_page(
    account: models.Account,
    cursor: str | None = None,
    limit: int = 50,
) -> ProposalListSchema:
    return list_own_proposals(account, cursor=cursor, limit=limit)


def list_own_song_requests_page(
    account: models.Account,
    cursor: str | None = None,
    limit: int = 50,
) -> SongRequestListSchema:
    return list_own_song_requests(account, cursor=cursor, limit=limit)


def list_own_feedback(
    account: models.Account,
    status: str | None = None,
    cursor: str | None = None,
    limit: int = 50,
):
    return list_feedback_threads(
        account,
        status=status,
        cursor=cursor,
        limit=limit,
    )

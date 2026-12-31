from django.db import transaction

from crude.module.cast.models import CastMember
from crude.module.feedback.database import list_threads as list_feedback_threads
from crude.module.feedback.models import FeedbackMessage, FeedbackThread
from crude.module.proposals.database import (
    list_own_proposals,
    list_own_song_requests,
)
from crude.module.proposals.models import MissingSongRequestVote, SongProposal
from crude.module.proposals.schemas import ProposalListSchema, SongRequestListSchema
from crude.module.sync.models import EditorSession


def delete_device_data(device_id: str):
    """Deletes all server-side rows associated with the given device ID."""
    with transaction.atomic():
        FeedbackThread.objects.filter(device_id=device_id).delete()
        FeedbackMessage.objects.filter(author_device_id=device_id).update(author_device_id=None)
        SongProposal.objects.filter(submitted_by_device_id=device_id).delete()
        MissingSongRequestVote.objects.filter(device_id=device_id).delete()
        CastMember.objects.filter(private_device_id=device_id).delete()
        EditorSession.objects.filter(id=device_id).delete()


def list_own_proposals_page(
    device_id: str,
    cursor: str | None = None,
    limit: int = 50,
) -> ProposalListSchema:
    return list_own_proposals(device_id, cursor=cursor, limit=limit)


def list_own_song_requests_page(
    device_id: str,
    cursor: str | None = None,
    limit: int = 50,
) -> SongRequestListSchema:
    return list_own_song_requests(device_id, cursor=cursor, limit=limit)


def list_own_feedback(
    device_id: str,
    status: str | None = None,
    cursor: str | None = None,
    limit: int = 50,
):
    return list_feedback_threads(
        device_id,
        status=status,
        cursor=cursor,
        limit=limit,
    )

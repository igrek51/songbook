from fastapi import FastAPI, Query, Request

from crude.module.accounts import database
from crude.module.accounts.auth import require_device_id
from crude.module.feedback.schemas import FeedbackThreadListSchema
from crude.module.proposals.schemas import ProposalListSchema, SongRequestListSchema


def setup_account_endpoints(app: FastAPI):

    @app.delete('/api/v2/accounts/me', status_code=204, tags=['accounts-v2'])
    def _delete_device_data(request: Request):
        device_id = require_device_id(request)
        database.delete_device_data(device_id)

    @app.get(
        '/api/v2/accounts/me/proposals',
        response_model=ProposalListSchema,
        tags=['accounts-v2'],
    )
    def _list_device_proposals(
        request: Request,
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> ProposalListSchema:
        device_id = require_device_id(request)
        return database.list_own_proposals_page(device_id, cursor=cursor, limit=limit)

    @app.get(
        '/api/v2/accounts/me/song-requests',
        response_model=SongRequestListSchema,
        tags=['accounts-v2'],
    )
    def _list_device_song_requests(
        request: Request,
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> SongRequestListSchema:
        device_id = require_device_id(request)
        return database.list_own_song_requests_page(device_id, cursor=cursor, limit=limit)

    @app.get(
        '/api/v2/accounts/me/feedback',
        response_model=FeedbackThreadListSchema,
        tags=['accounts-v2'],
    )
    def _list_device_feedback(
        request: Request,
        status: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> FeedbackThreadListSchema:
        device_id = require_device_id(request)
        return database.list_own_feedback(
            device_id,
            status=status,
            cursor=cursor,
            limit=limit,
        )

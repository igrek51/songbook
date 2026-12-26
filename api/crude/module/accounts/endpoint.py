from fastapi import FastAPI, Query, Request

from crude.module.accounts import database, schemas
from crude.module.accounts.auth import require_account
from crude.module.feedback.schemas import FeedbackThreadListSchema
from crude.module.proposals.schemas import ProposalListSchema, SongRequestListSchema


def setup_account_endpoints(app: FastAPI):

    @app.post('/api/v2/accounts', response_model=schemas.AccountSchema, tags=['accounts-v2'])
    def _create_or_get_account(request: Request) -> schemas.AccountSchema:
        account = require_account(request)
        return database.account_to_schema(account)

    @app.get('/api/v2/accounts/me', response_model=schemas.AccountSchema, tags=['accounts-v2'])
    def _get_account(request: Request) -> schemas.AccountSchema:
        account = require_account(request)
        return database.account_to_schema(account)

    @app.patch('/api/v2/accounts/me', response_model=schemas.AccountSchema, tags=['accounts-v2'])
    def _update_account(payload: schemas.AccountUpdate, request: Request) -> schemas.AccountSchema:
        account = require_account(request)
        return database.update_account(account, payload)

    @app.delete('/api/v2/accounts/me', status_code=204, tags=['accounts-v2'])
    def _delete_account(request: Request):
        account = require_account(request)
        database.delete_account(account)

    @app.get(
        '/api/v2/accounts/me/proposals',
        response_model=ProposalListSchema,
        tags=['accounts-v2'],
    )
    def _list_account_proposals(
        request: Request,
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> ProposalListSchema:
        account = require_account(request)
        return database.list_own_proposals_page(account, cursor=cursor, limit=limit)

    @app.get(
        '/api/v2/accounts/me/song-requests',
        response_model=SongRequestListSchema,
        tags=['accounts-v2'],
    )
    def _list_account_song_requests(
        request: Request,
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> SongRequestListSchema:
        account = require_account(request)
        return database.list_own_song_requests_page(account, cursor=cursor, limit=limit)

    @app.get(
        '/api/v2/accounts/me/feedback',
        response_model=FeedbackThreadListSchema,
        tags=['accounts-v2'],
    )
    def _list_account_feedback(
        request: Request,
        status: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> FeedbackThreadListSchema:
        account = require_account(request)
        return database.list_own_feedback(
            account,
            status=status,
            cursor=cursor,
            limit=limit,
        )

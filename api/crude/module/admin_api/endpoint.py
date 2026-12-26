from fastapi import Body, FastAPI, Query, Request

from crude.module.admin_api import database, schemas
from crude.module.admin_api.auth import require_admin_token
from crude.module.catalog import converters as catalog_converters
from crude.module.catalog import schemas as catalog_schemas
from crude.module.feedback.schemas import FeedbackMessageSchema
from crude.module.proposals import database as proposals_database
from crude.module.proposals.schemas import SongRequestListSchema, SongRequestSchema
from crude.utils.ip import get_client_ip


def _ip(request: Request) -> str:
    return get_client_ip(request) or ''


def setup_admin_api_endpoints(app: FastAPI):

    @app.get('/api/v2/admin/me', response_model=schemas.AdminTokenSchema, tags=['admin-v2'])
    def _admin_me(request: Request) -> schemas.AdminTokenSchema:
        token = require_admin_token(request)
        return schemas.token_to_schema(token)

    @app.post(
        '/api/v2/admin/songs',
        response_model=catalog_schemas.SongSchema,
        status_code=201,
        tags=['admin-v2'],
    )
    def _admin_create_song(payload: schemas.AdminSongCreate, request: Request) -> catalog_schemas.SongSchema:
        token = require_admin_token(request, 'songs:write')
        song = database.create_song(payload, token, _ip(request))
        return catalog_converters.song_to_schema(song)

    @app.put(
        '/api/v2/admin/songs/{song_id}',
        response_model=catalog_schemas.SongSchema,
        tags=['admin-v2'],
    )
    def _admin_update_song(
        song_id: str,
        payload: schemas.AdminSongUpdate,
        request: Request,
    ) -> catalog_schemas.SongSchema:
        token = require_admin_token(request, 'songs:write')
        song = database.update_song(song_id, payload, token, _ip(request))
        return catalog_converters.song_to_schema(song)

    @app.delete('/api/v2/admin/songs/{song_id}', status_code=204, tags=['admin-v2'])
    def _admin_delete_song(song_id: str, request: Request):
        token = require_admin_token(request, 'songs:write')
        database.delete_song(song_id, token, _ip(request))

    @app.get(
        '/api/v2/admin/songs/{song_id}/history',
        response_model=schemas.SongUpdateHistoryListSchema,
        tags=['admin-v2'],
    )
    def _admin_song_history(
        song_id: str,
        request: Request,
        limit: int = Query(30, ge=1, le=100),
    ) -> schemas.SongUpdateHistoryListSchema:
        require_admin_token(request, 'songs:write')
        return database.list_song_history(song_id, limit=limit)

    @app.post(
        '/api/v2/admin/songs/{song_id}/revert/{history_id}',
        response_model=catalog_schemas.SongSchema,
        tags=['admin-v2'],
    )
    def _admin_revert_song(
        song_id: str,
        history_id: str,
        request: Request,
        payload: schemas.AdminSongRevertInput | None = Body(None),
    ) -> catalog_schemas.SongSchema:
        token = require_admin_token(request, 'songs:write')
        song = database.revert_song_history(song_id, history_id, payload, token, _ip(request))
        return catalog_converters.song_to_schema(song)

    @app.post(
        '/api/v2/admin/artists',
        response_model=catalog_schemas.ArtistSchema,
        status_code=201,
        tags=['admin-v2'],
    )
    def _admin_create_artist(
        payload: schemas.AdminArtistInput,
        request: Request,
    ) -> catalog_schemas.ArtistSchema:
        token = require_admin_token(request, 'artists:write')
        artist = database.create_artist(payload, token, _ip(request))
        return catalog_converters.artist_to_schema(artist)

    @app.put(
        '/api/v2/admin/artists/{artist_id}',
        response_model=catalog_schemas.ArtistSchema,
        tags=['admin-v2'],
    )
    def _admin_update_artist(
        artist_id: str,
        payload: schemas.AdminArtistInput,
        request: Request,
    ) -> catalog_schemas.ArtistSchema:
        token = require_admin_token(request, 'artists:write')
        artist = database.update_artist(artist_id, payload, token, _ip(request))
        return catalog_converters.artist_to_schema(artist)

    @app.get(
        '/api/v2/admin/proposals',
        response_model=schemas.AdminProposalListSchema,
        tags=['admin-v2'],
    )
    def _admin_list_proposals(
        request: Request,
        status: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> schemas.AdminProposalListSchema:
        require_admin_token(request, 'proposals:review')
        return database.list_proposals(status=status, cursor=cursor, limit=limit)

    @app.get(
        '/api/v2/admin/proposals/{proposal_id}',
        response_model=schemas.AdminProposalSchema,
        tags=['admin-v2'],
    )
    def _admin_get_proposal(
        proposal_id: str,
        request: Request,
    ) -> schemas.AdminProposalSchema:
        require_admin_token(request, 'proposals:review')
        return database.get_proposal(proposal_id)

    @app.put(
        '/api/v2/admin/proposals/{proposal_id}',
        response_model=schemas.AdminProposalSchema,
        tags=['admin-v2'],
    )
    def _admin_update_proposal(
        proposal_id: str,
        payload: schemas.AdminProposalUpdate,
        request: Request,
    ) -> schemas.AdminProposalSchema:
        token = require_admin_token(request, 'proposals:review')
        return database.update_proposal(proposal_id, payload, token, _ip(request))

    @app.post(
        '/api/v2/admin/proposals/{proposal_id}/approve',
        response_model=schemas.AdminProposalSchema,
        tags=['admin-v2'],
    )
    def _admin_approve_proposal(
        proposal_id: str,
        request: Request,
        payload: schemas.AdminProposalApprove | None = Body(None),
    ) -> schemas.AdminProposalSchema:
        token = require_admin_token(request, 'proposals:review')
        return database.approve_proposal(proposal_id, payload, token, _ip(request))

    @app.post(
        '/api/v2/admin/proposals/{proposal_id}/reject',
        response_model=schemas.AdminProposalSchema,
        tags=['admin-v2'],
    )
    def _admin_reject_proposal(
        proposal_id: str,
        request: Request,
        payload: schemas.AdminProposalReject | None = Body(None),
    ) -> schemas.AdminProposalSchema:
        token = require_admin_token(request, 'proposals:review')
        return database.reject_proposal(
            proposal_id,
            token,
            _ip(request),
            reviewer_note=payload.reviewer_note if payload else None,
        )

    @app.delete('/api/v2/admin/proposals/{proposal_id}', status_code=204, tags=['admin-v2'])
    def _admin_delete_proposal(proposal_id: str, request: Request):
        token = require_admin_token(request, 'proposals:review')
        database.delete_proposal(proposal_id, token, _ip(request))

    @app.get(
        '/api/v2/admin/song-requests',
        response_model=SongRequestListSchema,
        tags=['admin-v2'],
    )
    def _admin_list_song_requests(
        request: Request,
        status: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> SongRequestListSchema:
        require_admin_token(request, 'proposals:review')
        return proposals_database.list_all_song_requests(
            status=status,
            cursor=cursor,
            limit=limit,
        )

    @app.put(
        '/api/v2/admin/song-requests/{request_id}',
        response_model=SongRequestSchema,
        tags=['admin-v2'],
    )
    def _admin_update_song_request(
        request_id: str,
        payload: schemas.AdminSongRequestUpdate,
        request: Request,
    ) -> SongRequestSchema:
        token = require_admin_token(request, 'proposals:review')
        updated = proposals_database.update_song_request_status(request_id, payload.status)
        database._log(token, _ip(request), f'song_request.{payload.status}', 'song_request', request_id)
        return updated

    @app.get(
        '/api/v2/admin/feedback/threads',
        response_model=schemas.AdminFeedbackThreadListSchema,
        tags=['admin-v2'],
    )
    def _admin_list_feedback(
        request: Request,
        status: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> schemas.AdminFeedbackThreadListSchema:
        require_admin_token(request, 'feedback:reply')
        return database.list_feedback_threads(status=status, cursor=cursor, limit=limit)

    @app.get(
        '/api/v2/admin/feedback/threads/{thread_id}',
        response_model=schemas.AdminFeedbackThreadSchema,
        tags=['admin-v2'],
    )
    def _admin_get_feedback(
        thread_id: str,
        request: Request,
    ) -> schemas.AdminFeedbackThreadSchema:
        require_admin_token(request, 'feedback:reply')
        return database.get_feedback_thread(thread_id)

    @app.post(
        '/api/v2/admin/feedback/{thread_id}/messages',
        response_model=FeedbackMessageSchema,
        status_code=201,
        tags=['admin-v2'],
    )
    def _admin_reply_feedback(
        thread_id: str,
        payload: schemas.AdminFeedbackReply,
        request: Request,
    ) -> FeedbackMessageSchema:
        token = require_admin_token(request, 'feedback:reply')
        return database.reply_to_feedback_thread(
            thread_id,
            payload.body,
            token,
            _ip(request),
        )

    @app.post(
        '/api/v2/admin/feedback/{thread_id}/close',
        response_model=schemas.AdminFeedbackThreadSchema,
        tags=['admin-v2'],
    )
    def _admin_close_feedback(
        thread_id: str,
        request: Request,
    ) -> schemas.AdminFeedbackThreadSchema:
        token = require_admin_token(request, 'feedback:reply')
        return database.close_feedback_thread(thread_id, token, _ip(request))

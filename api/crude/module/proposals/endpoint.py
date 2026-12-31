from fastapi import FastAPI, Request

from crude.module import rate_limits
from crude.module.accounts.auth import require_device_id
from crude.module.proposals import database, schemas
from crude.utils.ip import get_client_ip
from crude.utils.rate_limit import check_rate_limit


def setup_proposal_endpoints(app: FastAPI):

    @app.post('/api/v2/proposals', response_model=schemas.ProposalSchema, status_code=201, tags=['proposals-v2'])
    def _create_proposal(payload: schemas.ProposalCreate, request: Request) -> schemas.ProposalSchema:
        device_id = require_device_id(request)
        client_ip = get_client_ip(request) or 'unknown'
        check_rate_limit(f'proposal:{device_id}', *rate_limits.PROPOSALS)
        check_rate_limit(f'proposal-ip:{client_ip}', *rate_limits.PROPOSALS_PER_IP)
        return database.create_proposal(device_id, payload)

    @app.get('/api/v2/proposals/{proposal_id}', response_model=schemas.ProposalSchema, tags=['proposals-v2'])
    def _get_proposal(proposal_id: str, request: Request) -> schemas.ProposalSchema:
        device_id = require_device_id(request)
        return database.get_own_proposal(device_id, proposal_id)

    @app.post(
        '/api/v2/song-requests',
        response_model=schemas.SongRequestSchema,
        status_code=201,
        tags=['proposals-v2'],
    )
    def _create_song_request(
        payload: schemas.SongRequestCreate,
        request: Request,
    ) -> schemas.SongRequestSchema:
        device_id = require_device_id(request)
        client_ip = get_client_ip(request) or 'unknown'
        check_rate_limit(f'song_request:{device_id}', *rate_limits.SONG_REQUESTS)
        check_rate_limit(f'song_request-ip:{client_ip}', *rate_limits.SONG_REQUESTS_PER_IP)
        return database.create_song_request(device_id, payload)

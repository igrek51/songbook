from fastapi import FastAPI, Query, Request

from crude.module import rate_limits
from crude.module.accounts.auth import require_account
from crude.module.feedback import database, schemas
from crude.utils.ip import get_client_ip
from crude.utils.rate_limit import check_rate_limit


def setup_feedback_endpoints(app: FastAPI):

    @app.post(
        '/api/v2/feedback/threads',
        response_model=schemas.FeedbackThreadCreatedSchema,
        status_code=201,
        tags=['feedback-v2'],
    )
    def _create_feedback_thread(
        payload: schemas.FeedbackThreadCreate,
        request: Request,
    ) -> schemas.FeedbackThreadCreatedSchema:
        account = require_account(request)
        client_ip = get_client_ip(request) or 'unknown'
        check_rate_limit(f'feedback-thread:{account.id}', *rate_limits.FEEDBACK_THREADS)
        check_rate_limit(f'feedback-thread-ip:{client_ip}', *rate_limits.FEEDBACK_THREADS_PER_IP)
        return database.create_thread(account, payload)

    @app.get(
        '/api/v2/feedback/threads',
        response_model=schemas.FeedbackThreadListSchema,
        tags=['feedback-v2'],
    )
    def _list_feedback_threads(
        request: Request,
        status: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(50, ge=1, le=100),
    ) -> schemas.FeedbackThreadListSchema:
        account = require_account(request)
        return database.list_threads(
            account,
            status=status,
            cursor=cursor,
            limit=limit,
        )

    @app.get(
        '/api/v2/feedback/threads/{thread_id}',
        response_model=schemas.FeedbackThreadSchema,
        tags=['feedback-v2'],
    )
    def _get_feedback_thread(thread_id: str, request: Request) -> schemas.FeedbackThreadSchema:
        account = require_account(request)
        return database.get_thread(account, thread_id)

    @app.post(
        '/api/v2/feedback/threads/{thread_id}/messages',
        response_model=schemas.FeedbackMessageSchema,
        status_code=201,
        tags=['feedback-v2'],
    )
    def _add_feedback_message(
        thread_id: str,
        payload: schemas.FeedbackMessageCreate,
        request: Request,
    ) -> schemas.FeedbackMessageSchema:
        account = require_account(request)
        client_ip = get_client_ip(request) or 'unknown'
        check_rate_limit(f'feedback-message:{account.id}', *rate_limits.FEEDBACK_MESSAGES)
        check_rate_limit(f'feedback-message-ip:{client_ip}', *rate_limits.FEEDBACK_MESSAGES_PER_IP)
        return database.add_message(account, thread_id, payload)

    @app.post(
        '/api/v2/feedback/threads/{thread_id}/read',
        response_model=schemas.FeedbackReadSchema,
        tags=['feedback-v2'],
    )
    def _mark_feedback_read(thread_id: str, request: Request) -> schemas.FeedbackReadSchema:
        account = require_account(request)
        return database.mark_read(account, thread_id)

    @app.delete(
        '/api/v2/feedback/threads/{thread_id}',
        status_code=204,
        tags=['feedback-v2'],
    )
    def _delete_feedback_thread(thread_id: str, request: Request):
        account = require_account(request)
        database.delete_thread(account, thread_id)

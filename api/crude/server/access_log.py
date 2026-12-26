import time

from fastapi import FastAPI, Request, Response
from nuclear.sublog import logger
from starlette.types import ASGIApp, Receive, Scope, Send, Message
import anyio

from crude.server.metrics import metric_response_status

HIDDEN_REQUEST_LOGS = {
    'GET /live',
    'GET /live/',
    'GET /ready',
    'GET /ready/',
    'GET /health',
    'GET /health/',
    'GET /metrics',
    'GET /metrics/',
}
HIDDEN_ACCESS_LOGS = {
    'GET /live 200',
    'GET /live/ 200',
    'GET /ready 200',
    'GET /ready/ 200',
    'GET /health 200',
    'GET /health/ 200',
    'GET /metrics 200',
    'GET /metrics/ 200',
}


def enable_request_access_log(app: FastAPI):
    app.add_middleware(RequestAccessLogMiddleware)


def enable_response_access_log(app: FastAPI):
    app.add_middleware(ResponseAccessLogMiddleware)


class RequestAccessLogMiddleware:
    def __init__(self, app: ASGIApp) -> None:
        self.app: ASGIApp = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            return await self.app(scope, receive, send)

        request = Request(scope=scope)
        uri = request.url.replace(scheme='', netloc='')
        message = f'{request.method} {uri}'
        if message not in HIDDEN_REQUEST_LOGS:
            logger.debug(f'Request: {message}')

        await self.app(scope, receive, send)


class ResponseAccessLogMiddleware:
    def __init__(self, app: ASGIApp) -> None:
        self.app: ASGIApp = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            return await self.app(scope, receive, send)

        request = Request(scope=scope)
        method = request.method
        uri = str(request.url.replace(scheme='', netloc=''))
        start_time = time.time()

        async def send_extra(message: Message):
            if message["type"] == "http.response.start":
                if await is_request_disconnected(receive):
                    return await self.end_cancelled_request(scope, receive, send, request, method, uri, start_time)

                response_code: int = message['status']
                log_line = f'{method} {uri} {response_code}'

                if log_line not in HIDDEN_ACCESS_LOGS:
                    logger.info(log_line)
                metric_response_status.labels(status_code=response_code).inc()

            await send(message)

        try:
            await self.app(scope, receive, send_extra)

        except RuntimeError as exc:
            if str(exc) == 'No response returned.':
                if await is_request_disconnected(receive):
                    return await self.end_cancelled_request(scope, receive, send, request, method, uri, start_time)
            raise

    async def end_cancelled_request(self, scope: Scope, receive: Receive, send: Send,
                                    request: Request, method: str, uri: str, start_time: float):
        duration = time.time() - start_time
        logger.warning(f"Request cancelled by the client: {method} {uri}, {duration:.3f}s")
        response = Response(status_code=204)  # No Content
        return await response(scope, receive, send)


async def is_request_disconnected(receive: Receive) -> bool:
    # If message isn't immediately available, move on
    with anyio.CancelScope() as cs:
        cs.cancel()
        message = await receive()
        if message.get("type") == "http.disconnect":
            return True
    return False

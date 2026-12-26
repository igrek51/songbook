import anyio
import asyncio
import contextlib
import logging
import os
import signal
import threading
import time
from typing import Awaitable, Callable, Optional

from starlette.types import ASGIApp, Receive, Scope, Send
from nuclear import logger, log_exception
import uvicorn
from uvicorn.config import LOGGING_CONFIG
from uvicorn.logging import DefaultFormatter, AccessFormatter

import django
django.setup()

from crude.module.config import Config
from crude.module.scheduler import schedule_tasks_async
from crude.module.cast.cast_streamer import CastStreamer
from crude.server.access_log import HIDDEN_ACCESS_LOGS
from crude.server.error_handler import log_exception_group
from crude.server.cache import Cache
from crude.server.logs import configure_logs
from crude.server.metrics import create_metrics_app, metric_internal_server_errors, metric_request_duration, metric_requests_done, metric_requests_started
from crude.server.fastapi import create_fastapi_app
from crude.djangoapp.asgi import application as django_app
from crude.server.logs import ColoredFormatter, has_colorful_logs

UVICORN_DEBUG_LOGS = False


def run_server(http_port: int = 8000):
    dispatcher = _setup_server()
    serve_asgi_app(dispatcher, http_port=http_port, access_log=False)


def run_server_in_background(http_port: int = 8000):
    dispatcher = _setup_server()
    return serve_asgi_in_background(dispatcher, http_port=http_port, access_log=False)


def _setup_server() -> 'AsgiDispatcher':
    configure_logs()

    config = Config()
    schedule_tasks_async(config)

    fastapi_app = create_fastapi_app(request_access_log=True, response_access_log=True)

    cast_streamer: CastStreamer = Cache.get_cast_streamer()
    cast_streamer.setup()

    async def on_startup() -> None:
        cast_streamer.set_event_loop(asyncio.get_running_loop())
        if config.http_worker_thread_pool:
            logger.debug(f'Setting HTTP thread pool to {config.http_worker_thread_pool} threads')
            limiter = anyio.to_thread.current_default_thread_limiter()
            limiter.total_tokens = config.http_worker_thread_pool

    return AsgiDispatcher({
        '/admin': django_app,
        '/static/admin': django_app,
        '/metrics': create_metrics_app(),
        '/socket.io/cast': cast_streamer.asgi_app,
    }, default=fastapi_app, on_startup=on_startup)


def serve_asgi_app(
    app: ASGIApp,
    http_port: int,
    http_addr: str = '0.0.0.0',
    access_log: bool = False,
    on_shutdown: Optional[Callable[[], None]] = None
):
    logger.info(f'Running ASGI server on http://{http_addr}:{http_port}')
    _setup_uvicorn_logs(access_log)

    config = uvicorn.Config(
        app=app,
        host=http_addr,
        port=http_port,
        log_level="debug",
        timeout_graceful_shutdown=3,
    )
    server = ManagableServer(config)

    def shutdown_signal_handler(sig, frame):
        logger.info(f'received signal {sig}, shutting down…')

        if on_shutdown is not None:
            try:
                on_shutdown()
            except BaseException as e:
                log_exception(e)

        threading.Thread(target=terminate_server, args=(server,), daemon=True, name="server_terminator").start()

    signal.signal(signal.SIGTERM, shutdown_signal_handler)
    signal.signal(signal.SIGINT, shutdown_signal_handler)

    server.run()

def terminate_server(server: 'ManagableServer'):
    server.should_exit = True

    start_time = time.time()
    while time.time() - start_time < 1:
        if not has_blocking_threads():
            return
        time.sleep(0.05)
    
    logger.info('forcing exit…')
    server.force_exit = True

    while time.time() - start_time < 2:
        if not has_blocking_threads():
            return
        time.sleep(0.05)

    logger.warning('Forceful termination…')
    os._exit(1)


def has_blocking_threads() -> bool:
    for thread in threading.enumerate(): 
        if thread.is_alive() and not thread.daemon and thread.name != "server_terminator":
            return True
    return False


def serve_asgi_in_background(
    app: ASGIApp,
    http_port: int,
    http_addr: str = '0.0.0.0',
    access_log: bool = False,
) -> contextlib.AbstractContextManager:
    logger.info(f'Running ASGI server in background on http://{http_addr}:{http_port}')
    _setup_uvicorn_logs(access_log)
    config = uvicorn.Config(
        app=app,
        host=http_addr,
        port=http_port,
        log_level="debug",
        timeout_graceful_shutdown=3,
    )
    return BackgroundServer(config=config).run_in_thread()


def _setup_uvicorn_logs(access_log: bool):
    if has_colorful_logs():
        LOGGING_CONFIG["formatters"]["default"]["fmt"] = "\033[2m[%(asctime)s]\033[0m %(levelname)s %(message)s"
    else:
        LOGGING_CONFIG["formatters"]["default"]["fmt"] = "[%(asctime)s] %(levelname)s %(message)s"
    LOGGING_CONFIG["formatters"]["default"]["datefmt"] = "%Y-%m-%d %H:%M:%S"
    LOGGING_CONFIG["formatters"]["default"]["()"] = "crude.server.server.ColoredDefaultFormatter"

    if has_colorful_logs():
        LOGGING_CONFIG["formatters"]["access"]["fmt"] = "\033[2m[%(asctime)s]\033[0m %(levelname)s %(request_line)s %(status_code)s"
    else:
        LOGGING_CONFIG["formatters"]["access"]["fmt"] = "[%(asctime)s] %(levelname)s %(request_line)s %(status_code)s"
    LOGGING_CONFIG["formatters"]["access"]["datefmt"] = "%Y-%m-%d %H:%M:%S"
    LOGGING_CONFIG["formatters"]["access"]["()"] = "crude.server.server.ColoredAccessFormatter"

    LOGGING_CONFIG["handlers"]["default"]["stream"] = 'ext://sys.stdout'
    LOGGING_CONFIG["handlers"]["default"]["level"] = 'INFO'
    LOGGING_CONFIG["handlers"]["access"]["stream"] = 'ext://sys.stdout'
    LOGGING_CONFIG["handlers"]["access"]["level"] = 'INFO'
    LOGGING_CONFIG["handlers"]["access"]["filters"] = ['needless_requests']

    LOGGING_CONFIG["filters"] = {
        "needless_requests": {
            "()": 'crude.server.server.NeedlessRequestsFilter',
        },
    }

    LOGGING_CONFIG["loggers"]["uvicorn"]["propagate"] = False
    LOGGING_CONFIG["loggers"]["uvicorn"]["level"] = 'INFO'
    LOGGING_CONFIG["loggers"]["uvicorn"]["handlers"] = ['default']
    LOGGING_CONFIG["loggers"]["uvicorn.error"]["propagate"] = False
    LOGGING_CONFIG["loggers"]["uvicorn.error"]["level"] = 'ERROR'
    LOGGING_CONFIG["loggers"]["uvicorn.error"]["handlers"] = ['default']
    if UVICORN_DEBUG_LOGS:
        LOGGING_CONFIG["loggers"]["uvicorn"]["level"] = 'DEBUG'
        LOGGING_CONFIG["loggers"]["uvicorn.error"]["level"] = 'DEBUG'
        LOGGING_CONFIG["handlers"]["default"]["level"] = 'DEBUG'
        LOGGING_CONFIG["handlers"]["access"]["level"] = 'DEBUG'

    if not access_log:
        LOGGING_CONFIG["loggers"]["uvicorn.access"]["level"] = 'CRITICAL'
        LOGGING_CONFIG["loggers"]["uvicorn.access"]["handlers"] = []


class AsgiDispatcher:
    def __init__(self, patterns: dict[str, ASGIApp], default: ASGIApp, on_startup: Callable[[], Awaitable[None]] | None = None):
        self.patterns = patterns
        self.default_app = default
        self.on_startup = on_startup

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        metric_requests_started.inc()
        start_time = time.time()
        try:
            if scope['type'] == 'lifespan' and self.on_startup is not None:
                message = await receive()
                if message['type'] == 'lifespan.startup':
                    await self.on_startup()
                    await send({'type': 'lifespan.startup.complete'})
                    return
                if message['type'] == 'lifespan.shutdown':
                    logger.debug('ASGI shutdown event')
                    
            app = None
            if 'path' in scope:
                request_path = scope['path']
                for pattern_prefix, pattern_app in self.patterns.items():
                    if request_path.startswith(pattern_prefix):
                        if scope['type'] in {'http', 'websocket'}:
                            app = pattern_app
                            break

            if app is None:
                app = self.default_app
            await app(scope, receive, send)
            
        except BaseException as e:
            metric_internal_server_errors.inc()
            log_exception_group(e)
        finally:
            metric_request_duration.observe(time.time() - start_time)
            metric_requests_done.inc()


class ManagableServer(uvicorn.Server):
    def __init__(self, *args):
        super().__init__(*args)

    def install_signal_handlers(self):
        pass


class NeedlessRequestsFilter(logging.Filter):
    def filter(self, record: logging.LogRecord):
        args: tuple = record.args  # type: ignore
        if len(args) < 5:
            return False
        method: str = args[1]
        uri: str = args[2]
        response_code: int = args[4]
        log_line = f'{method} {uri} {response_code}'
        if log_line in HIDDEN_ACCESS_LOGS:
            return False
        return True


class BackgroundServer(uvicorn.Server):
    def install_signal_handlers(self):
        pass

    @contextlib.contextmanager
    def run_in_thread(self):
        thread = threading.Thread(target=self.run)
        thread.start()
        try:
            while not self.started:
                time.sleep(1e-3)
            yield
        finally:
            self.should_exit = True
            thread.join()


class ColoredDefaultFormatter(logging.Formatter):
    def __init__(self, **kwargs):
        logging.Formatter.__init__(self)
        self.colored_formatter = ColoredFormatter(DefaultFormatter(**kwargs))

    def format(self, record: logging.LogRecord):
        return self.colored_formatter.format(record)


class ColoredAccessFormatter(logging.Formatter):
    def __init__(self, **kwargs):
        logging.Formatter.__init__(self)
        self.colored_formatter = ColoredFormatter(AccessFormatter(**kwargs))

    def format(self, record: logging.LogRecord):
        return self.colored_formatter.format(record)

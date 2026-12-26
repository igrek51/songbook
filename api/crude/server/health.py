import os
import time

from fastapi import FastAPI


def setup_health_endpoints(app: FastAPI):
    start_time = time.time()

    @app.get("/health", tags=['root'])
    def _health():
        return {
            'live': True,
            'ready': True,
            'uptime': time.time() - start_time,
            'release_version': os.environ.get('RELEASE_VERSION', 'dev'),
            'git_version': os.environ.get('GIT_VERSION', 'dev'),
        }


def setup_metrics_endpoint(api: FastAPI):

    @api.get('/metrics', tags=['root'])
    def _metrics_endpoint():
        """List current Prometheus metrics"""
        pass  # just register endpoint in swagger, it's handled by ASGI

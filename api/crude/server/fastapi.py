import os

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.openapi.utils import get_openapi
from crude.module.auth import get_authorizations_methods

from crude.module.endpoint import setup_endpoints
from crude.server.access_log import enable_request_access_log, enable_response_access_log
from crude.server.error_handler import register_error_handlers
from crude.server.health import setup_health_endpoints, setup_metrics_endpoint
from crude.server.response_encoder import register_response_json_encoder


def create_fastapi_app(
    request_access_log: bool = False,
    response_access_log: bool = False,
) -> FastAPI:
    version = os.environ.get('RELEASE_VERSION', 'dev')

    title = 'Songbook API'
    app = FastAPI(
        title=title,
        version=version,
        docs_url='/docs',
        swagger_ui_parameters={
            'displayRequestDuration': True,
        },
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    register_response_json_encoder()
    register_error_handlers(app)

    if request_access_log:
        enable_request_access_log(app)
    if response_access_log:
        enable_response_access_log(app)

    setup_health_endpoints(app)
    setup_metrics_endpoint(app)
    setup_endpoints(app)

    authorizations = get_authorizations_methods() or {}

    def custom_openapi():
        if app.openapi_schema:
            return app.openapi_schema
        openapi_schema = get_openapi(
            title=title,
            version=version,
            routes=app.routes,
        )

        if authorizations:
            if 'components' not in openapi_schema:
                openapi_schema['components'] = {}
            if 'securitySchemes' not in openapi_schema['components']:
                openapi_schema['components']['securitySchemes'] = {}
            openapi_schema['components']['securitySchemes'] = authorizations

            if 'security' not in openapi_schema:
                openapi_schema['security'] = []
            for key in authorizations.keys():
                openapi_schema['security'].append({
                    key: [],
                })

        app.openapi_schema = openapi_schema
        return app.openapi_schema

    app.openapi = custom_openapi

    return app

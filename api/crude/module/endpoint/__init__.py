from fastapi import FastAPI

from crude.module.endpoint.share import setup_share_endpoints
from crude.module.endpoint.webview import setup_web_views
from crude.module.sync.endpoint import setup_sync_endpoints
from crude.module.cast.endpoint import setup_cast_endpoints
from crude.module.catalog.endpoint import setup_catalog_endpoints
from crude.module.proposals.endpoint import setup_proposal_endpoints
from crude.module.feedback.endpoint import setup_feedback_endpoints
from crude.module.accounts.endpoint import setup_account_endpoints
from crude.module.admin_api.endpoint import setup_admin_api_endpoints
from crude.module.drive_oauth.endpoint import setup_drive_oauth_endpoints


def setup_endpoints(app: FastAPI):

    setup_share_endpoints(app)

    setup_sync_endpoints(app)
    setup_cast_endpoints(app)
    setup_catalog_endpoints(app)
    setup_proposal_endpoints(app)
    setup_feedback_endpoints(app)
    setup_account_endpoints(app)
    setup_admin_api_endpoints(app)
    setup_drive_oauth_endpoints(app)

    setup_web_views(app)

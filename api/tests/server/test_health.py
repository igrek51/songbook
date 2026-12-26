import os

from fastapi.testclient import TestClient

from crude.server.fastapi import create_fastapi_app


def test_health_version_endpoint():
    os.environ['GIT_VERSION'] = '0.0.1-g16c4b29-dirty'
    fastapi_app = create_fastapi_app(response_access_log=True)

    client = TestClient(fastapi_app)

    response = client.get('/health')
    assert response.status_code == 200, f'Wrong response: {response.content}'
    obj = response.json()
    assert obj['git_version'] == '0.0.1-g16c4b29-dirty'
    assert obj['live'] is True
    assert obj['ready'] is True

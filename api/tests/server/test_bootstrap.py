from multiprocessing import Process

import backoff
import httpx

from crude.server.metrics import unregister_metrics
from crude.server.server import run_server
from tests.server.socket import free_tcp_port


def test_bootstrap_server():
    unregister_metrics()
    port = free_tcp_port()
    server_process = Process(target=run_server, args=(port,))
    try:
        server_process.start()
        _check_root_endpoint_pass(port)
    finally:
        server_process.terminate()
        server_process.join()


@backoff.on_exception(backoff.fibo, httpx.RequestError, max_time=5, jitter=None)
def _check_root_endpoint_pass(port: int):
    response = httpx.get(f'http://127.0.0.1:{port}')
    assert response.status_code == 200

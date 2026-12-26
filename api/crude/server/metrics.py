import collections
import threading
from typing import Iterator

import psutil
from a2wsgi import WSGIMiddleware

from prometheus_client import Counter, Histogram
from prometheus_client.core import REGISTRY
from prometheus_client.exposition import make_wsgi_app
from prometheus_client.metrics_core import GaugeMetricFamily, Metric
from prometheus_client.registry import Collector

metric_internal_server_errors = Counter(
    'commons_internal_server_errors',
    'Number of Internal Server Errors (500) caught by error handler',
)
metric_request_duration = Histogram(
    'commons_request_duration',
    'Duration of API requests in seconds',
    buckets=(.001, .0025, .005, .01, .025, .05, .075, .1, .25, .5, .75, 1.0, 2.5, 5.0, 7.5,
             10.0, 25.0, 50.0, 75.0, 100.0, 250.0, 500.0, 750.0, 1000.0, float("inf")),
)
metric_requests_started = Counter(
    'commons_requests_started',
    'Total number of started API requests (may be not finished yet)',
)
metric_requests_done = Counter(
    'commons_requests_done',
    'Total number of finished API requests (processed and done)',
)
metric_response_status = Counter(
    'commons_response_status',
    'Total number of finished HTTP responses by status code',
    labelnames=['status_code'],
)
metric_metrics_scrapes = Counter(
    'metrics_scrapes',
    'Number of Prometheus metrics scrapes',
)


def create_metrics_app():
    REGISTRY.register(ServerResourcesCollector())
    metrics_app = make_wsgi_app(REGISTRY)
    return WSGIMiddleware(metrics_app)


def unregister_metrics():
    collectors = list(REGISTRY._collector_to_names.keys())
    for collector in collectors:
        REGISTRY.unregister(collector)


class ServerResourcesCollector(Collector):
    def collect(self):
        metric_metrics_scrapes.inc()
        yield from collect_active_threads_metric()
        yield from collect_tcp_connections_metric()


def collect_active_threads_metric() -> Iterator[Metric]:
    metric_name = 'commons_active_threads_count'
    metric_value = threading.active_count()
    prometheus_metric = GaugeMetricFamily(metric_name, 'Number of Thread objects currently alive')
    prometheus_metric.add_sample(metric_name, {}, metric_value)
    yield prometheus_metric


def collect_tcp_connections_metric() -> Iterator[Metric]:
    metric_name = 'commons_tcp_connections_count'
    tcp_connections = collections.Counter(p.status for p in psutil.net_connections(kind='tcp'))
    prometheus_metric = GaugeMetricFamily(metric_name, 'Number of open TCP connections by status')
    for status, count in tcp_connections.items():
        prometheus_metric.add_sample(metric_name, {
            'status': status,
        }, count)
    yield prometheus_metric

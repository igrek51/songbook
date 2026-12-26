import time
from collections import deque
from threading import Lock

from crude.server.errors import RateLimitError

SWEEP_INTERVAL_SECONDS = 60.0
MAX_BUCKETS_BEFORE_SWEEP = 1024

_lock = Lock()
_buckets: dict[str, tuple[deque[float], int]] = {}
_last_sweep: float = 0.0


def _prune(bucket: deque[float], window_seconds: int, now_ts: float):
    cutoff = now_ts - window_seconds
    while bucket and bucket[0] <= cutoff:
        bucket.popleft()


def _maybe_sweep_expired(now_ts: float):
    global _last_sweep
    if (
        len(_buckets) < MAX_BUCKETS_BEFORE_SWEEP
        and _last_sweep <= now_ts
        and (now_ts - _last_sweep) < SWEEP_INTERVAL_SECONDS
    ):
        return
    _last_sweep = now_ts
    stale_keys: list[str] = []
    for key, (bucket, window_seconds) in _buckets.items():
        _prune(bucket, window_seconds, now_ts)
        if not bucket:
            stale_keys.append(key)
    for key in stale_keys:
        _buckets.pop(key, None)


def check_rate_limit(key: str, limit: int, window_seconds: int):
    now_ts = time.monotonic()
    with _lock:
        _maybe_sweep_expired(now_ts)
        entry = _buckets.get(key)
        if entry is None:
            bucket: deque[float] = deque()
            _buckets[key] = (bucket, window_seconds)
        else:
            bucket, stored_window = entry
            if stored_window != window_seconds:
                _buckets[key] = (bucket, window_seconds)
        _prune(bucket, window_seconds, now_ts)
        if len(bucket) >= limit:
            if not bucket:
                _buckets.pop(key, None)
            raise RateLimitError(f'Too many requests; retry after {window_seconds} seconds')
        bucket.append(now_ts)


def is_rate_limited(key: str, limit: int, window_seconds: int) -> bool:
    now_ts = time.monotonic()
    with _lock:
        _maybe_sweep_expired(now_ts)
        entry = _buckets.get(key)
        if entry is None:
            return False
        bucket, _ = entry
        _prune(bucket, window_seconds, now_ts)
        if not bucket:
            _buckets.pop(key, None)
            return False
        return len(bucket) >= limit


def record_rate_limit_hit(key: str, window_seconds: int):
    now_ts = time.monotonic()
    with _lock:
        _maybe_sweep_expired(now_ts)
        entry = _buckets.get(key)
        if entry is None:
            bucket: deque[float] = deque()
            _buckets[key] = (bucket, window_seconds)
        else:
            bucket, stored_window = entry
            if stored_window != window_seconds:
                _buckets[key] = (bucket, window_seconds)
        _prune(bucket, window_seconds, now_ts)
        bucket.append(now_ts)


def clear_rate_limit(key: str):
    with _lock:
        _buckets.pop(key, None)


def reset_rate_limits():
    global _last_sweep
    with _lock:
        _buckets.clear()
        _last_sweep = 0.0

import json
import backoff


@backoff.on_exception(backoff.expo, AssertionError, factor=0.1, max_time=3, jitter=None)
def _wait_until_equal(c1, c2, err_message: str):
    assert c1 == c2, err_message


@backoff.on_exception(backoff.expo, AssertionError, factor=0.1, max_time=3, jitter=None)
def _wait_until_equal_set(l1: list, l2: list, err_message: str):
    hashable_l1 = [json.dumps(e) for e in l1]
    hashable_l2 = [json.dumps(e) for e in l2]
    if len(l1) < len(l2):
        print('Actual:', hashable_l1)
        print('Expected:', hashable_l2)
        assert len(l1) == len(l2), f'{err_message}: too few items'
    if len(l1) > len(l2):
        print('Actual:', hashable_l1)
        print('Expected:', hashable_l2)
        assert len(l1) == len(l2), f'{err_message}: too many items'
    if set(hashable_l1) != set(hashable_l2):
        print('Actual:', hashable_l1)
        print('Expected:', hashable_l2)
        assert set(hashable_l1) == set(hashable_l2), f'{err_message}: items differ'


@backoff.on_exception(backoff.expo, AssertionError, factor=0.1, max_time=3, jitter=None)
def _wait_until(condition, err_message: str):
    assert condition, err_message

import pytest

from crude.utils.rate_limit import reset_rate_limits


@pytest.fixture(autouse=True)
def reset_rate_limit_state():
    reset_rate_limits()
    yield
    reset_rate_limits()

from pydantic import BaseModel, ConfigDict


class Config(BaseModel):
    """Details of the contents of the plugin"""
    model_config = ConfigDict(extra='forbid', arbitrary_types_allowed=True)

    # Editor session cleanup period in seconds
    editor_session_cleanup_period: int = 3600
    # editor session retention in seconds
    editor_session_lifetime: int = 24 * 3600

    # Cast session cleanup period in seconds
    cast_session_cleanup_period: int = 3600
    # Cast session retention in seconds
    cast_session_lifetime: int = 3 * 3600

    # Share cleanup period in seconds
    share_cleanup_period: int = 3600

    # Number of threads in thread pool of HTTP worker - maximum number of concurrent requests
    # By default, there are 40 threads available in the thread pool in FastAPI/anyio.
    http_worker_thread_pool: int | None = 60

from datetime import datetime, timedelta

from nuclear.sublog import log

from crude.module.cast import models
from crude.module.config import Config
from crude.utils.time import now


def kill_garbage_cast_sessions(config: Config):
    older_than = now() - timedelta(seconds=config.cast_session_lifetime)
    clear_old_cast_sessions(older_than)


def clear_old_cast_sessions(older_than: datetime):
    queryset = models.CastSession.objects.filter(update_time__lt=older_than)
    deleted_rows = queryset.delete()[0]
    if deleted_rows:
        log.debug('Old Cast Sessions deleted', deleted_rows=deleted_rows)

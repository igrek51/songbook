from datetime import datetime, timedelta

from nuclear.sublog import log

from crude.module.sync import models
from crude.module.config import Config
from crude.utils.time import now


def kill_garbage_sync_sessions(config: Config):
    now_dt: datetime = now()
    queryset = models.EditorSession.objects.filter(ttl__gt=0)
    for session in queryset:
        if session.update_time + timedelta(seconds=session.ttl) < now_dt:
            session_id = session.id
            ttl = session.ttl
            session.delete()
            log.debug('Old Editor Session deleted', session_id=session_id, ttl=ttl)

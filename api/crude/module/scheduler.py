import os
import time
from threading import Thread

import schedule
from nuclear.sublog import log_exception, logger, ContextError

from crude.module.config import Config
from crude.module.feedback.slack_digest import run_scheduled_slack_digest
from crude.module.sync.clean import kill_garbage_sync_sessions
from crude.module.cast.clean import kill_garbage_cast_sessions

DEFAULT_SLACK_DIGEST_TIME = '20:00'


def schedule_tasks_async(config: Config):
    Thread(target=schedule_tasks_sync, args=(config,), daemon=True).start()


def schedule_tasks_sync(config: Config):
    _schedule_tasks(config)
    _scheduler_worker()


def _configure_local_timezone():
    tz_name = os.environ.get('TZ') or os.environ.get('TIME_ZONE') or 'Europe/Warsaw'
    os.environ['TZ'] = tz_name
    if hasattr(time, 'tzset'):
        time.tzset()


def _schedule_tasks(config: Config):
    _configure_local_timezone()
    schedule.every(config.editor_session_cleanup_period).seconds.do(kill_garbage_sync_sessions, config=config)
    schedule.every(config.cast_session_cleanup_period).seconds.do(kill_garbage_cast_sessions, config=config)

    digest_time = (
        os.environ.get('SLACK_DIGEST_TIME', DEFAULT_SLACK_DIGEST_TIME).strip()
        or DEFAULT_SLACK_DIGEST_TIME
    )
    schedule.every().day.at(digest_time).do(run_scheduled_slack_digest)
    if os.environ.get('SLACK_DIGEST_WEBHOOK_URL', '').strip():
        logger.info(
            f'Scheduled daily Slack digest at {digest_time} ({os.environ.get("TZ", "local")})',
        )


def _scheduler_worker():
    while True:
        try:
            schedule.run_pending()
        except BaseException as e:
            log_exception(ContextError('periodic task failure', e))
        time.sleep(60)

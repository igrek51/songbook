from datetime import datetime
import logging
import sys
import time
from typing import Any

from nuclear.utils.env import is_env_flag_enabled
from nuclear.utils.strings import strip_ansi_colors

LOG_FORMAT = '\033[2m[%(asctime)s]\033[0m %(levelname)s %(message)s'
LOG_DATE_FORMAT = '%Y-%m-%d %H:%M:%S'
debug_format_enabled: bool = is_env_flag_enabled('LOG_FORMAT_DEBUG', 'false')

logging.getLogger("httpx").setLevel(logging.WARNING)


def configure_logs():
    logging.basicConfig(stream=sys.stdout, format=LOG_FORMAT, level=logging.INFO, datefmt=LOG_DATE_FORMAT, force=True)

    for handler in logging.getLogger().handlers:
        handler.setFormatter(ColoredFormatter(handler.formatter))

    logger = logging.getLogger('crude')
    logger.setLevel(logging.DEBUG)


def _format_extra_vars(extra: dict[str, Any]) -> str:
    if len(extra) == 0:
        return ''
    keys = extra.keys()
    parts = [_format_extra_var(key, extra[key]) for key in keys]
    return ', '.join(parts)


def _format_extra_var(var: str, val: Any) -> str:
    val = str(val)
    if ' ' in val:
        return f'{var}="{val}"'
    else:
        return f'{var}={val}'


class ColoredFormatter(logging.Formatter):
    def __init__(self, plain_formatter):
        logging.Formatter.__init__(self)
        self.plain_formatter = plain_formatter

    log_level_templates = {
        'CRITICAL': '\033[1;31mCRIT \033[0m',
        'ERROR': '\033[1;31mERROR\033[0m',
        'WARNING': '\033[0;33mWARN \033[0m',
        'INFO': '\033[0;34mINFO \033[0m',
        'DEBUG': '\033[0;32mDEBUG\033[0m',
    }

    def format(self, record: logging.LogRecord):
        part_time = self.format_time()
        part_levelname = self.log_level_templates.get(record.levelname, record.levelname)
        log_message: str = record.getMessage()
        logger_details = self._logger_details(record)
        if logger_details:
            line = f'{part_time} {part_levelname} {logger_details}: {log_message}'
        else:
            line = f'{part_time} {part_levelname} {log_message}'

        record_dict = record.__dict__
        extra: dict[str, Any] = record_dict.get('extra') or {}
        if record_dict.get('cause'):
            extra['cause'] = record_dict.get('cause')
        if record_dict.get('traceback'):
            extra['traceback'] = record_dict.get('traceback')
        if record_dict.get('tracing_id'):
            extra['tracing_id'] = record_dict.get('tracing_id')
        if record_dict.get('caller_name'):
            extra['caller_name'] = record_dict.get('caller_name')
        if extra:
            line += ', ' + _format_extra_vars(extra)

        if not sys.stdout.isatty():
            line = strip_ansi_colors(line)
        return line

    def format_time(self) -> str:
        now_tz = datetime.now().astimezone()
        if time.timezone == 0:
            time_formatted = now_tz.strftime('%Y-%m-%d %H:%M:%SZ')
        else:
            time_formatted = now_tz.strftime('%Y-%m-%d %H:%M:%S')
        return f'\033[2m[{time_formatted}]\033[0m'

    def _logger_details(self, record: logging.LogRecord) -> str | None:
        logger_name = record.name
        if debug_format_enabled or not logger_name.startswith('crude'):
            return f'{logger_name}:{record.lineno}'
        else:
            return None


def has_colorful_logs() -> bool:
    if is_env_flag_enabled('COLOR_LOGS'):
        return True
    return sys.stdout.isatty()

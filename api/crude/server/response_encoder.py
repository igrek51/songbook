import dataclasses
from datetime import date, datetime
from pathlib import PosixPath

from pydantic import BaseModel
from fastapi.encoders import ENCODERS_BY_TYPE


def register_response_json_encoder():

    ENCODERS_BY_TYPE[BaseModel] = lambda o: convert_to_json_serializable(o.dict())
    ENCODERS_BY_TYPE[PosixPath] = lambda o: str(o)
    ENCODERS_BY_TYPE[date] = lambda o: o.isoformat()
    ENCODERS_BY_TYPE[datetime] = lambda o: o.isoformat()


def convert_to_json_serializable(obj):
    if dataclasses.is_dataclass(obj):
        return convert_to_json_serializable(dataclasses.asdict(obj))
    elif isinstance(obj, BaseModel):
        return obj.model_dump()
    elif isinstance(obj, PosixPath):
        return str(obj)
    elif isinstance(obj, (date, datetime)):
        return obj.isoformat()
    elif isinstance(obj, list):
        return [convert_to_json_serializable(x) for x in obj]
    elif isinstance(obj, dict):
        return {k: convert_to_json_serializable(v) for k, v in obj.items()}
    elif hasattr(obj, '__to_json__'):
        return getattr(obj, '__to_json__')()
    else:
        return obj

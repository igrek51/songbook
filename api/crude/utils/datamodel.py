from pydantic import BaseModel


def datamodel_to_dict(dt: BaseModel) -> dict:
    data_dict = dt.model_dump()
    data_dict = remove_none(data_dict)
    return data_dict


def remove_none(obj):
    if isinstance(obj, list):
        return [remove_none(x) for x in obj if x is not None]
    elif isinstance(obj, dict):
        return {k: remove_none(v) for k, v in obj.items() if k is not None and v is not None}
    else:
        return obj

class EntityNotFound(RuntimeError):
    pass


class AlreadyExists(RuntimeError):
    pass


class ValidationError(RuntimeError):
    pass


class UnauthorizedError(RuntimeError):
    def __init__(self, cause: str):
        super().__init__()
        self.cause = cause

    def __str__(self):
        return self.cause


class RateLimitError(RuntimeError):
    def __init__(self, cause: str):
        super().__init__()
        self.cause = cause

    def __str__(self):
        return self.cause

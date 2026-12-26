import threading

from crude.module.cast.cast_streamer import CastStreamer


class Cache:
    varlock = threading.Lock()
    
    cast_events_streamer: CastStreamer | None = None

    @classmethod
    def get_cast_streamer(cls) -> CastStreamer:
        with cls.varlock:
            if cls.cast_events_streamer is None:
                cls.cast_events_streamer = CastStreamer()
            return cls.cast_events_streamer

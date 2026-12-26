from prometheus_client import Counter, Gauge


metric_editor_session_created = Counter(
    "songbook_editor_session_created",
    "Number of new Editor Sessions created",
)
metric_editor_session_synced = Counter(
    "songbook_editor_session_synced",
    "Number of synchronization requests to Editor Sessions",
)

metric_cast_session_created = Counter(
    "songbook_cast_session_created",
    "Total number of Cast sessions created",
)
metric_cast_session_data_retrieved = Counter(
    "songbook_session_data_retrieved",
    "Total number of retrievals of Cast Session data",
)
metric_cast_session_data_updated = Counter(
    "songbook_cast_session_data_updated",
    "Total number of updates of Cast Session data",
)
metric_cast_chat_messages_sent = Counter(
    "songbook_cast_chat_messages_sent",
    "Total number of chat messages sent",
)
metric_cast_member_joined = Counter(
    "songbook_cast_member_joined",
    "Total number of retrievals of Cast Session data",
)
metric_cast_events_notified = Counter(
    "songbook_cast_events_notified",
    "Total number of events notified to clients",
)

metric_cast_socketio_clients = Gauge(
    "songbook_cast_socketio_clients",
    "Number of connected SocketIO clients in Cast sessions",
)
metric_cast_socketio_connected = Counter(
    "songbook_cast_socketio_connected",
    "Total number of times socket.io client connected",
)
metric_cast_socketio_disconnected = Counter(
    "songbook_cast_socketio_disconnected",
    "Total number of times socket.io client disconnected",
)
metric_cast_socketio_subscribed = Counter(
    "songbook_cast_socketio_subscribed",
    "Total number of times socket.io client subscribed",
)
metric_cast_socketio_sesssion_notified = Counter(
    "songbook_cast_socketio_session_notified",
    "Total number of times socket.io session notified",
)
metric_cast_socketio_errors = Counter(
    "songbook_cast_socketio_errors",
    "Total number of socket.io errors",
)

metric_cast_websocket_connected = Counter(
    "songbook_cast_websocket_connected",
    "Total number of SongCast Websocket connections established",
)
metric_cast_websocket_diconnected = Counter(
    "songbook_cast_websocket_disconnected",
    "Total number of SongCast Websocket connections ended",
)
metric_cast_websocket_errors = Counter(
    "songbook_cast_websocket_errors",
    "Total number of SongCast Websocket errors",
)

metric_request_shared_song = Counter(
    "songbook_request_shared_song",
    "Total number of requests to shared song",
)

metric_request_webview_index = Counter(
    "songbook_request_webview_index",
    "Total number of requests to UI index",
)

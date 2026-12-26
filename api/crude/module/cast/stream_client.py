import contextlib
import threading
from typing import Callable

import socketio
from nuclear.sublog import log


class CastEventsClient:
    def __init__(
        self,
        url: str,
        session_id: str,
        on_event: Callable[[dict], None],
        socketio_path: str = 'socket.io/cast',
    ):
        self.url = url
        self.socketio_path = socketio_path
        self.session_id = session_id
        self.sio = socketio.Client(reconnection=True, ssl_verify=True)
        self.subscribed_ack = False

        @self.sio.event
        def connect():
            log.debug(f'Socket.IO connection established: {self.sio.sid}')

        @self.sio.event
        def connect_error(data):
            log.error(f'Socket.IO connection error: {data}')

        @self.sio.event
        def disconnect():
            log.debug(f'Disconnected from Socket.IO server: {self.sio.sid}')

        @self.sio.event
        def broadcast_new_event(data):
            log.debug(f'Cast Event received by {self.sio.sid}: {data}')
            on_event(data)
            return True
        
        @self.sio.on('subscribe_for_session_events_ack')
        def subscribe_for_session_events_ack(data):
            self.subscribed_ack = True
            return True

    def _subscribe_for_session_events(self):
        # call waits for the server's response
        self.sio.call('subscribe_for_session_events', {
            'session_id': self.session_id,
        })

    @contextlib.contextmanager
    def connect_async(self):
        self.sio.connect(self.url, socketio_path=self.socketio_path)
        self._subscribe_for_session_events()
        try:
            threading.Thread(
                target=lambda: self.sio.wait(),
                daemon=True,
            ).start()
            yield
        finally:
            self.sio.disconnect()

    def connect_and_wait(self):
        try:
            self.sio.connect(self.url, socketio_path=self.socketio_path)
            self._subscribe_for_session_events()
            self.sio.wait()
        except KeyboardInterrupt:
            self.sio.disconnect()

    def connect_in_background(self):
        self.sio.connect(self.url, socketio_path=self.socketio_path)
        self._subscribe_for_session_events()
        threading.Thread(
            target=lambda: self.sio.wait(),
            daemon=True,
        ).start()

    def disconnect(self):
        self.sio.disconnect()

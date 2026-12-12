import 'dart:async';

/// Coalesces rapid state changes and persists only once values settle, while
/// serializing writes so concurrent saves can never interleave or corrupt state.
class DebouncedSaver<T> {
  DebouncedSaver({
    required this.onSave,
    this.delay = const Duration(milliseconds: 500),
    this.onError,
  });

  final Future<void> Function(T value) onSave;
  final Duration delay;
  final void Function(Object error, StackTrace stackTrace)? onError;

  Timer? _timer;
  T? _pendingValue;
  bool _hasPending = false;
  Future<void> _activeWrite = Future<void>.value();
  bool _disposed = false;

  bool get hasPending => _hasPending;

  void schedule(T value) {
    if (_disposed) return;
    _pendingValue = value;
    _hasPending = true;
    _timer?.cancel();
    _timer = Timer(delay, () {
      unawaited(flush());
    });
  }

  /// Immediately persists any pending value and waits for any in-flight write
  /// to finish. Safe to call on app lifecycle pause/detach.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;

    if (!_hasPending) {
      return _activeWrite;
    }

    final valueToSave = _pendingValue as T;
    _pendingValue = null;
    _hasPending = false;

    final next = _activeWrite.then((_) async {
      try {
        await onSave(valueToSave);
      } catch (error, stackTrace) {
        if (onError != null) {
          onError!(error, stackTrace);
        } else {
          rethrow;
        }
      }
    });
    _activeWrite = next.catchError((Object _) {});
    return next;
  }

  Future<void> dispose({bool flushPending = true}) async {
    if (_disposed) return;
    if (flushPending) {
      await flush();
    } else {
      _timer?.cancel();
      _timer = null;
      _hasPending = false;
      _pendingValue = null;
    }
    _disposed = true;
  }
}

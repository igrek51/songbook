import 'package:flutter/foundation.dart';

@immutable
class AppLogEntry {
  const AppLogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
  });

  final DateTime timestamp;
  final String level;
  final String message;

  String format() {
    String two(int n) => n.toString().padLeft(2, '0');
    final t = timestamp.toLocal();
    return '[${two(t.hour)}:${two(t.minute)}:${two(t.second)}] [$level] $message';
  }
}

/// Lightweight in-memory ring buffer for runtime diagnostics, inspected via
/// the secret `logs` command. Never writes sensitive tokens to disk.
class AppLogBuffer {
  AppLogBuffer({this.maxEntries = 200});

  static final AppLogBuffer instance = AppLogBuffer();

  final int maxEntries;
  final List<AppLogEntry> _entries = <AppLogEntry>[];

  List<AppLogEntry> get entries => List<AppLogEntry>.unmodifiable(_entries);

  void log(String message, {String level = 'INFO'}) {
    _entries.add(
      AppLogEntry(
        timestamp: DateTime.now(),
        level: level,
        message: message,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
  }

  void error(String message) => log(message, level: 'ERROR');

  void clear() => _entries.clear();

  String dumpReversed() {
    if (_entries.isEmpty) return '(No session logs recorded yet.)';
    return _entries.reversed.map((e) => e.format()).join('\n');
  }
}

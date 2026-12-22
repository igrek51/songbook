import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'microphone_stream_native.dart'
    if (dart.library.js_interop) 'microphone_stream_web.dart';

/// A mono PCM audio buffer captured from the device microphone.
class MicrophoneAudioChunk {
  const MicrophoneAudioChunk({
    required this.samples,
    required this.sampleRate,
    required this.isFullWindow,
  });

  /// Normalized mono PCM samples in `[-1.0, 1.0]`.
  final Float32List samples;

  /// Hardware capture sample rate in Hz (typically 44100 or 48000).
  final int sampleRate;

  /// When `true`, [samples] already represents a full overlapping sliding
  /// window (e.g. Web Audio `AnalyserNode`). When `false`, [samples] is an
  /// incremental hop to append to a ring buffer (Android/Linux).
  final bool isFullWindow;
}

enum MicrophoneStartStatus {
  started,
  permissionDenied,
  unsupported,
  error,
}

class MicrophoneStartResult {
  const MicrophoneStartResult({
    required this.status,
    this.message,
  });

  final MicrophoneStartStatus status;
  final String? message;

  bool get isStarted => status == MicrophoneStartStatus.started;
}

/// Cross-platform low-latency microphone PCM capture interface for the guitar tuner.
abstract class MicrophoneStream {
  Stream<MicrophoneAudioChunk> get chunks;

  /// True when the browser's autoplay policy has suspended the underlying
  /// `AudioContext` until the user taps/clicks on the page.
  bool get isAudioSuspended => false;

  /// Attempts to resume a suspended audio context (must be called from a user
  /// gesture on browsers that enforce autoplay policies).
  Future<void> resumeAudio() async {}

  Future<MicrophoneStartResult> start({int windowSize = 4096});

  Future<void> stop();

  void dispose();
}

final microphoneStreamProvider = Provider<MicrophoneStream>((ref) {
  final stream = createPlatformMicrophoneStream();
  ref.onDispose(stream.dispose);
  return stream;
});

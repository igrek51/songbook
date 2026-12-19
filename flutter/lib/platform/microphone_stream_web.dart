import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'microphone_stream.dart';

/// Web Audio API real-time microphone capture using `getUserMedia` +
/// `AnalyserNode.getFloatTimeDomainData` (with echo cancellation, noise
/// suppression, and auto-gain control explicitly disabled for clean acoustic
/// guitar sustain).
class _WebMicrophoneStream implements MicrophoneStream {
  final StreamController<MicrophoneAudioChunk> _controller =
      StreamController<MicrophoneAudioChunk>.broadcast();

  web.MediaStream? _mediaStream;
  web.AudioContext? _audioContext;
  web.MediaStreamAudioSourceNode? _sourceNode;
  web.AnalyserNode? _analyserNode;
  Timer? _pollTimer;
  Float32List? _scratchBuffer;

  @override
  Stream<MicrophoneAudioChunk> get chunks => _controller.stream;

  @override
  Future<MicrophoneStartResult> start({int windowSize = 4096}) async {
    await stop();

    try {
      final mediaDevices = web.window.navigator.mediaDevices;
      final audioConstraints = web.MediaTrackConstraints(
        echoCancellation: false.toJS,
        noiseSuppression: false.toJS,
        autoGainControl: false.toJS,
      );
      final constraints = web.MediaStreamConstraints(
        audio: audioConstraints,
      );

      final stream = await mediaDevices.getUserMedia(constraints).toDart;
      _mediaStream = stream;

      final ctx = web.AudioContext();
      _audioContext = ctx;
      if (ctx.state == 'suspended') {
        await ctx.resume().toDart;
      }

      final source = ctx.createMediaStreamSource(stream);
      final analyser = ctx.createAnalyser();
      analyser.fftSize = windowSize;
      analyser.smoothingTimeConstant = 0.0;
      source.connect(analyser);

      _sourceNode = source;
      _analyserNode = analyser;
      final sampleRate = ctx.sampleRate.round();
      final buf = Float32List(windowSize);
      _scratchBuffer = buf;

      // Poll at ~40 Hz (25 ms) for responsive GuitarTuna-like pitch tracking.
      _pollTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
        final node = _analyserNode;
        final scratch = _scratchBuffer;
        if (node == null || scratch == null || _controller.isClosed) return;
        try {
          node.getFloatTimeDomainData(scratch.toJS);
          _controller.add(
            MicrophoneAudioChunk(
              samples: Float32List.fromList(scratch),
              sampleRate: sampleRate,
              isFullWindow: true,
            ),
          );
        } catch (_) {
          // Ignore transient read errors if context is closing.
        }
      });

      return const MicrophoneStartResult(status: MicrophoneStartStatus.started);
    } catch (e) {
      await stop();
      final msg = e.toString();
      final lower = msg.toLowerCase();
      if (lower.contains('notallowed') ||
          lower.contains('permission') ||
          lower.contains('denied')) {
        return MicrophoneStartResult(
          status: MicrophoneStartStatus.permissionDenied,
          message: msg,
        );
      }
      if (lower.contains('notfound') ||
          lower.contains('mediadevices') ||
          lower.contains('secure')) {
        return MicrophoneStartResult(
          status: MicrophoneStartStatus.unsupported,
          message: msg,
        );
      }
      return MicrophoneStartResult(
        status: MicrophoneStartStatus.error,
        message: msg,
      );
    }
  }

  @override
  Future<void> stop() async {
    _pollTimer?.cancel();
    _pollTimer = null;

    try {
      _sourceNode?.disconnect();
    } catch (_) {}
    _sourceNode = null;
    _analyserNode = null;
    _scratchBuffer = null;

    final stream = _mediaStream;
    _mediaStream = null;
    if (stream != null) {
      try {
        final tracks = stream.getTracks().toDart;
        for (final track in tracks) {
          track.stop();
        }
      } catch (_) {}
    }

    final ctx = _audioContext;
    _audioContext = null;
    if (ctx != null) {
      try {
        await ctx.close().toDart;
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    if (!_controller.isClosed) {
      unawaited(_controller.close());
    }
  }
}

MicrophoneStream createPlatformMicrophoneStream() => _WebMicrophoneStream();

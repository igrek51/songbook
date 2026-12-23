import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'microphone_stream.dart';

/// Web Audio API real-time microphone capture using an `AudioWorkletProcessor`
/// (`tuner_worklet.js`) emitting exact 1024-sample mono float32 hops on the
/// audio rendering thread (matching Android `AudioRecord` and Linux `parec`),
/// with automatic fallback to `AnalyserNode` polling if `AudioWorklet` is
/// unavailable in the current browser context.
class _WebMicrophoneStream implements MicrophoneStream {
  final StreamController<MicrophoneAudioChunk> _controller =
      StreamController<MicrophoneAudioChunk>.broadcast();

  web.MediaStream? _mediaStream;
  web.AudioContext? _audioContext;
  web.MediaStreamAudioSourceNode? _sourceNode;
  web.GainNode? _preampGainNode;
  web.AudioWorkletNode? _workletNode;
  web.AnalyserNode? _analyserNode;
  web.GainNode? _silentGainNode;
  Timer? _pollTimer;
  Timer? _stateWatchTimer;
  JSFloat32Array? _jsScratchBuffer;
  JSFunction? _gestureUnlockListener;
  int _generation = 0;

  @override
  Stream<MicrophoneAudioChunk> get chunks => _controller.stream;

  @override
  bool get isAudioSuspended =>
      _audioContext != null && _audioContext!.state == 'suspended';

  @override
  Future<void> resumeAudio() async {
    final ctx = _audioContext;
    if (ctx == null || ctx.state != 'suspended') return;
    try {
      await ctx.resume().toDart.timeout(const Duration(milliseconds: 500));
    } catch (_) {
      // Ignore timeout/autoplay rejection; next user gesture will retry.
    }
    if (ctx.state == 'running') {
      _removeGestureUnlockListeners();
    }
  }

  void _attachGestureUnlockListeners() {
    if (_gestureUnlockListener != null) return;
    final fn = ((web.Event _) {
      unawaited(resumeAudio());
    }).toJS;
    _gestureUnlockListener = fn;
    web.window.addEventListener('pointerdown', fn, true.toJS);
    web.window.addEventListener('touchstart', fn, true.toJS);
    web.window.addEventListener('keydown', fn, true.toJS);
  }

  void _removeGestureUnlockListeners() {
    final fn = _gestureUnlockListener;
    if (fn == null) return;
    _gestureUnlockListener = null;
    try {
      web.window.removeEventListener('pointerdown', fn, true.toJS);
      web.window.removeEventListener('touchstart', fn, true.toJS);
      web.window.removeEventListener('keydown', fn, true.toJS);
    } catch (_) {}
  }

  @override
  Future<MicrophoneStartResult> start({int windowSize = 4096}) async {
    final gen = ++_generation;
    await _stopInternal(bumpGeneration: false);
    if (gen != _generation) {
      return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
    }

    web.AudioContext? ctx;
    web.MediaStream? stream;
    try {
      // Create AudioContext synchronously BEFORE awaiting getUserMedia so any
      // active user gesture (button tap / drawer navigation) unlocks Web Audio
      // immediately before crossing an async boundary.
      ctx = web.AudioContext();
      _audioContext = ctx;
      if (ctx.state == 'suspended') {
        try {
          unawaited(ctx.resume().toDart);
        } catch (_) {}
      }

      final mediaDevices = web.window.navigator.mediaDevices;
      final audioConstraints = web.MediaTrackConstraints(
        echoCancellation: false.toJS,
        noiseSuppression: false.toJS,
        autoGainControl: false.toJS,
      );
      final constraints = web.MediaStreamConstraints(
        audio: audioConstraints,
      );

      try {
        stream = await mediaDevices.getUserMedia(constraints).toDart;
      } catch (e) {
        final lower = e.toString().toLowerCase();
        // Fall back to plain audio: true if a browser/device rejects
        // specific MediaTrackConstraints (e.g. OverconstrainedError).
        if (lower.contains('overconstrained') || lower.contains('typeerror')) {
          stream = await mediaDevices
              .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
              .toDart;
        } else {
          rethrow;
        }
      }

      if (gen != _generation) {
        _stopTracks(stream);
        try {
          await ctx.close().toDart;
        } catch (_) {}
        return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
      }

      _mediaStream = stream;

      // Never hang indefinitely on ctx.resume() if the browser's autoplay
      // policy suspended the AudioContext (e.g. direct page reload without a
      // user gesture). Wait briefly, then attach gesture-unlock listeners.
      if (ctx.state == 'suspended') {
        try {
          await ctx.resume().toDart.timeout(const Duration(milliseconds: 350));
        } catch (_) {}
      }
      if (gen != _generation) {
        return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
      }
      if (ctx.state == 'suspended') {
        _attachGestureUnlockListeners();
      }

      final source = ctx.createMediaStreamSource(stream);
      // Disabling browser autoGainControl preserves acoustic sustain but leaves
      // many laptop/desktop mics 12-20 dB quieter. A lossless float32 preamp
      // boost (+12 dB) brings quiet instruments into a comfortable working
      // range without clipping (Web Audio buffers are unclamped float32).
      final preampGain = ctx.createGain();
      preampGain.gain.value = 4.0;

      // Muted 0-gain sink connected to ctx.destination so Chromium and WebKit
      // always actively pull live PCM frames through the audio graph without
      // outputting sound to speakers.
      final silentGain = ctx.createGain();
      silentGain.gain.value = 0.0;

      _sourceNode = source;
      _preampGainNode = preampGain;
      _silentGainNode = silentGain;
      final sampleRate = ctx.sampleRate.round();

      final workletAttached = await _tryAttachAudioWorklet(
        ctx: ctx,
        source: source,
        preampGain: preampGain,
        silentGain: silentGain,
        sampleRate: sampleRate,
        gen: gen,
      );
      if (gen != _generation) {
        return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
      }

      if (!workletAttached) {
        _attachAnalyserFallback(
          ctx: ctx,
          source: source,
          preampGain: preampGain,
          silentGain: silentGain,
          windowSize: windowSize,
          sampleRate: sampleRate,
        );
      }

      // Periodically monitor AudioContext state (e.g., if mobile browser
      // suspends audio when backgrounded) and re-arm gesture unlock if needed.
      _stateWatchTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        final activeCtx = _audioContext;
        if (activeCtx == null || _controller.isClosed) return;
        if (activeCtx.state == 'running' && _gestureUnlockListener != null) {
          _removeGestureUnlockListeners();
        } else if (activeCtx.state == 'suspended') {
          if (_gestureUnlockListener == null) {
            _attachGestureUnlockListeners();
          }
          // When worklet is active and suspended, no audio hops arrive; emit a
          // zero-length heartbeat so UI promptly shows the tap-to-activate cue.
          if (_workletNode != null) {
            _controller.add(
              MicrophoneAudioChunk(
                samples: Float32List(0),
                sampleRate: sampleRate,
                isFullWindow: false,
              ),
            );
          }
        }
      });

      return const MicrophoneStartResult(status: MicrophoneStartStatus.started);
    } catch (e) {
      _stopTracks(stream);
      if (gen == _generation) {
        await _stopInternal(bumpGeneration: false);
      } else if (ctx != null) {
        try {
          await ctx.close().toDart.timeout(const Duration(milliseconds: 500));
        } catch (_) {}
      }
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

  Future<bool> _tryAttachAudioWorklet({
    required web.AudioContext ctx,
    required web.MediaStreamAudioSourceNode source,
    required web.GainNode preampGain,
    required web.GainNode silentGain,
    required int sampleRate,
    required int gen,
  }) async {
    try {
      final workletUrl = web.URL('tuner_worklet.js', web.document.baseURI).href;
      await ctx.audioWorklet
          .addModule(workletUrl)
          .toDart
          .timeout(const Duration(seconds: 2));
      if (gen != _generation) return false;

      final workletNode = web.AudioWorkletNode(
        ctx,
        'songbook-tuner-processor',
        web.AudioWorkletNodeOptions(
          numberOfInputs: 1,
          numberOfOutputs: 1,
          channelCount: 1,
        ),
      );
      workletNode.port.onmessage = ((web.MessageEvent event) {
        if (_controller.isClosed || gen != _generation) return;
        final data = event.data;
        if (data == null || !data.isA<JSFloat32Array>()) return;
        final jsSamples = data as JSFloat32Array;
        final dartSamples = Float32List.fromList(jsSamples.toDart);
        if (dartSamples.isEmpty) return;
        _controller.add(
          MicrophoneAudioChunk(
            samples: dartSamples,
            sampleRate: sampleRate,
            isFullWindow: false,
          ),
        );
      }).toJS;

      source.connect(preampGain);
      preampGain.connect(workletNode);
      workletNode.connect(silentGain);
      silentGain.connect(ctx.destination);
      _workletNode = workletNode;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _attachAnalyserFallback({
    required web.AudioContext ctx,
    required web.MediaStreamAudioSourceNode source,
    required web.GainNode preampGain,
    required web.GainNode silentGain,
    required int windowSize,
    required int sampleRate,
  }) {
    final analyser = ctx.createAnalyser();
    analyser.fftSize = windowSize;
    analyser.smoothingTimeConstant = 0.0;

    source.connect(preampGain);
    preampGain.connect(analyser);
    analyser.connect(silentGain);
    silentGain.connect(ctx.destination);

    _analyserNode = analyser;
    _jsScratchBuffer = Float32List(windowSize).toJS;

    _pollTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
      final node = _analyserNode;
      final jsBuf = _jsScratchBuffer;
      final activeCtx = _audioContext;
      if (node == null ||
          jsBuf == null ||
          activeCtx == null ||
          _controller.isClosed) {
        return;
      }
      try {
        node.getFloatTimeDomainData(jsBuf);
        _controller.add(
          MicrophoneAudioChunk(
            samples: Float32List.fromList(jsBuf.toDart),
            sampleRate: sampleRate,
            isFullWindow: true,
          ),
        );
      } catch (_) {
        // Ignore transient read errors if context is closing.
      }
    });
  }

  static void _stopTracks(web.MediaStream? stream) {
    if (stream == null) return;
    try {
      final tracks = stream.getTracks().toDart;
      for (final track in tracks) {
        track.stop();
      }
    } catch (_) {}
  }

  @override
  Future<void> stop() => _stopInternal(bumpGeneration: true);

  Future<void> _stopInternal({required bool bumpGeneration}) async {
    if (bumpGeneration) {
      _generation++;
    }
    _pollTimer?.cancel();
    _pollTimer = null;
    _stateWatchTimer?.cancel();
    _stateWatchTimer = null;
    _removeGestureUnlockListeners();

    try {
      _workletNode?.port.onmessage = null;
      _workletNode?.port.close();
      _workletNode?.disconnect();
    } catch (_) {}
    try {
      _sourceNode?.disconnect();
    } catch (_) {}
    try {
      _preampGainNode?.disconnect();
    } catch (_) {}
    try {
      _analyserNode?.disconnect();
    } catch (_) {}
    try {
      _silentGainNode?.disconnect();
    } catch (_) {}
    _workletNode = null;
    _sourceNode = null;
    _preampGainNode = null;
    _analyserNode = null;
    _silentGainNode = null;
    _jsScratchBuffer = null;

    final stream = _mediaStream;
    _mediaStream = null;
    _stopTracks(stream);

    final ctx = _audioContext;
    _audioContext = null;
    if (ctx != null) {
      try {
        await ctx.close().toDart.timeout(const Duration(milliseconds: 500));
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

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'microphone_stream.dart';
import 'platform_bridge_native.dart';

const EventChannel _kMicPcmEventChannel = EventChannel(
  'dev.igrek.songbook/mic_pcm',
);

/// Native microphone PCM capture for Android (`AudioRecord` via `MainActivity`
/// MethodChannel + EventChannel) and Linux Desktop (`parec` / `arecord`).
class _NativeMicrophoneStream implements MicrophoneStream {
  final StreamController<MicrophoneAudioChunk> _controller =
      StreamController<MicrophoneAudioChunk>.broadcast();

  StreamSubscription<Object?>? _androidSub;
  Process? _linuxProcess;
  StreamSubscription<List<int>>? _linuxStdoutSub;
  final List<int> _linuxByteRemainder = <int>[];
  int _generation = 0;

  @override
  Stream<MicrophoneAudioChunk> get chunks => _controller.stream;

  @override
  bool get isAudioSuspended => false;

  @override
  Future<void> resumeAudio() async {}

  @override
  Future<MicrophoneStartResult> start({int windowSize = 4096}) async {
    final gen = ++_generation;
    await _stopInternal(bumpGeneration: false);
    if (gen != _generation) {
      return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
    }

    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return const MicrophoneStartResult(status: MicrophoneStartStatus.started);
    }

    if (Platform.isAndroid) {
      return _startAndroid(gen);
    }
    if (Platform.isLinux) {
      return _startLinux(gen);
    }
    return const MicrophoneStartResult(
      status: MicrophoneStartStatus.unsupported,
      message: 'Microphone capture is not supported on this platform.',
    );
  }

  Future<MicrophoneStartResult> _startAndroid(int gen) async {
    var activeSampleRate = 44100;
    // Subscribe to the PCM EventChannel BEFORE invoking startMicCapture so
    // MainActivity's micPcmSink is already attached before the first hop arrives
    // and tagged with `gen` so stale cancels can never clear a newer session.
    _androidSub = _kMicPcmEventChannel.receiveBroadcastStream(gen).listen(
      (event) {
        if (_controller.isClosed || gen != _generation) return;
        if (event is Uint8List) {
          final samples = _pcm16LeBytesToFloat32(event);
          if (samples.isNotEmpty) {
            _controller.add(
              MicrophoneAudioChunk(
                samples: samples,
                sampleRate: activeSampleRate,
                isFullWindow: false,
              ),
            );
          }
        }
      },
      onError: (Object _) {},
    );

    try {
      final result = await kSongbookPlatformMethodChannel
          .invokeMethod<Map<Object?, Object?>>('startMicCapture', {
            'sampleRate': 44100,
            'hopSize': 1024,
          });
      if (gen != _generation) {
        await _androidSub?.cancel();
        _androidSub = null;
        try {
          await kSongbookPlatformMethodChannel.invokeMethod<bool>(
            'stopMicCapture',
          );
        } catch (_) {}
        return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
      }
      final status = result?['status']?.toString() ?? 'error';
      if (status == 'denied') {
        await _androidSub?.cancel();
        _androidSub = null;
        return const MicrophoneStartResult(
          status: MicrophoneStartStatus.permissionDenied,
        );
      }
      if (status != 'started') {
        await _androidSub?.cancel();
        _androidSub = null;
        return MicrophoneStartResult(
          status: MicrophoneStartStatus.error,
          message: result?['message']?.toString(),
        );
      }

      activeSampleRate = (result?['sampleRate'] as num?)?.toInt() ?? 44100;
      return const MicrophoneStartResult(status: MicrophoneStartStatus.started);
    } on PlatformException catch (e) {
      await _androidSub?.cancel();
      _androidSub = null;
      if (e.code == 'PERMISSION_DENIED') {
        return MicrophoneStartResult(
          status: MicrophoneStartStatus.permissionDenied,
          message: e.message,
        );
      }
      return MicrophoneStartResult(
        status: MicrophoneStartStatus.error,
        message: e.message,
      );
    } catch (e) {
      await _androidSub?.cancel();
      _androidSub = null;
      return MicrophoneStartResult(
        status: MicrophoneStartStatus.error,
        message: e.toString(),
      );
    }
  }

  Future<MicrophoneStartResult> _startLinux(int gen) async {
    const sampleRate = 44100;
    const hopSamples = 1024;
    const hopBytes = hopSamples * 2;
    _linuxByteRemainder.clear();

    Process? proc;
    try {
      proc = await Process.start('parec', [
        '--raw',
        '--format=s16le',
        '--channels=1',
        '--rate=$sampleRate',
        '--latency-msec=25',
      ]);
    } on ProcessException {
      try {
        proc = await Process.start('arecord', [
          '-q',
          '-f',
          'S16_LE',
          '-c',
          '1',
          '-r',
          '$sampleRate',
          '-t',
          'raw',
        ]);
      } on ProcessException {
        return const MicrophoneStartResult(
          status: MicrophoneStartStatus.unsupported,
          message: 'No Linux audio capture utility (parec / arecord) found.',
        );
      }
    }

    if (gen != _generation) {
      try {
        proc.kill();
      } catch (_) {}
      return const MicrophoneStartResult(status: MicrophoneStartStatus.error);
    }

    _linuxProcess = proc;
    _linuxStdoutSub = proc.stdout.listen(
      (bytes) {
        if (_controller.isClosed || bytes.isEmpty) return;
        _linuxByteRemainder.addAll(bytes);
        while (_linuxByteRemainder.length >= hopBytes) {
          final slice = Uint8List.fromList(
            _linuxByteRemainder.sublist(0, hopBytes),
          );
          _linuxByteRemainder.removeRange(0, hopBytes);
          _controller.add(
            MicrophoneAudioChunk(
              samples: _pcm16LeBytesToFloat32(slice),
              sampleRate: sampleRate,
              isFullWindow: false,
            ),
          );
        }
      },
      onError: (Object _) {},
    );
    return const MicrophoneStartResult(status: MicrophoneStartStatus.started);
  }

  static Float32List _pcm16LeBytesToFloat32(Uint8List bytes) {
    final sampleCount = bytes.length ~/ 2;
    if (sampleCount <= 0) return Float32List(0);
    final bd = ByteData.sublistView(bytes, 0, sampleCount * 2);
    final out = Float32List(sampleCount);
    for (var i = 0; i < sampleCount; i++) {
      out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  @override
  Future<void> stop() => _stopInternal(bumpGeneration: true);

  Future<void> _stopInternal({required bool bumpGeneration}) async {
    if (bumpGeneration) {
      _generation++;
    }
    await _androidSub?.cancel();
    _androidSub = null;

    await _linuxStdoutSub?.cancel();
    _linuxStdoutSub = null;
    _linuxByteRemainder.clear();
    if (_linuxProcess != null) {
      try {
        _linuxProcess!.kill();
      } catch (_) {}
      _linuxProcess = null;
    }

    if (Platform.isAndroid &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        await kSongbookPlatformMethodChannel.invokeMethod<bool>(
          'stopMicCapture',
        );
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

MicrophoneStream createPlatformMicrophoneStream() => _NativeMicrophoneStream();

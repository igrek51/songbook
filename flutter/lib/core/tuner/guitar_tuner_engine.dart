import 'dart:math' as math;
import 'dart:typed_data';

import '../chords/model/note.dart';
import '../chords/syntax/chord_names.dart';
import '../models/enums.dart';

/// A single chromatic equal-temperament pitch (A4 = 440 Hz) with automatic
/// octave detection and notation-aware formatting.
class ChromaticNote {
  const ChromaticNote({
    required this.midiNote,
    required this.pitchClass,
    required this.octave,
    required this.frequencyHz,
  });

  /// MIDI note number (`69` = A4 = 440 Hz, `40` = E2, `59` = B3/H3).
  final int midiNote;

  /// Chromatic pitch class in `0..11` (`0` = C, `9` = A, `10` = Bb/B, `11` = B/H).
  final int pitchClass;

  /// Scientific pitch octave (`(midiNote ~/ 12) - 1`, so A4 has octave `4`).
  final int octave;

  /// Exact equal-temperament frequency at A4 = 440 Hz.
  final double frequencyHz;

  /// Formats the note name (without octave) using the user's [ChordsNotation],
  /// e.g. `B` in English, `H` in German, `Si` in Solfege.
  String formatNoteName(
    ChordsNotation notation, {
    bool forceSharps = false,
  }) {
    var note = indexToNote(pitchClass);
    if (forceSharps) {
      note = convertToSharp(note, notation);
    }
    return ChordNames.formatNoteName(notation, note, minor: false);
  }

  /// Formats the full scientific note name with octave, e.g. `A4`, `H3`, `F#2`.
  String formatScientific(
    ChordsNotation notation, {
    bool forceSharps = false,
  }) {
    return '${formatNoteName(notation, forceSharps: forceSharps)}$octave';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChromaticNote && midiNote == other.midiNote;

  @override
  int get hashCode => midiNote.hashCode;
}

/// Raw pitch analysis result for a single audio window.
class PitchFrameResult {
  const PitchFrameResult({
    required this.frequencyHz,
    required this.clarity,
    required this.rms,
  });

  /// Detected fundamental frequency in Hz, or `null` if unpitched/silent.
  final double? frequencyHz;

  /// Normalized periodicity clarity in `[0, 1]` from NSDF peak height.
  final double clarity;

  /// Root-mean-square signal amplitude in `[0, 1]`.
  final double rms;

  bool get hasPitch => frequencyHz != null;
}

/// Processed chromatic tuner reading mapped to the nearest equal-temperament
/// note with temporal smoothing.
class TunerReading {
  const TunerReading({
    required this.targetNote,
    required this.frequencyHz,
    required this.rawCents,
    required this.smoothedCents,
    required this.clarity,
    required this.rms,
    required this.isInTune,
    required this.inTuneHoldProgress,
  });

  final ChromaticNote targetNote;
  final double frequencyHz;
  final double rawCents;
  final double smoothedCents;
  final double clarity;
  final double rms;

  /// True when `|smoothedCents| <= inTuneToleranceCents`.
  final bool isInTune;

  /// Progress from `0.0` to `1.0` toward confirming the note is steadily in tune.
  final double inTuneHoldProgress;
}

/// Fast, pure-Dart chromatic pitch detector using FFT-accelerated McLeod Pitch
/// Method (MPM) with Butterworth bandpass pre-filtering (32-2400 Hz),
/// missing-fundamental / 2nd-harmonic octave correction, and parabolic
/// sub-sample interpolation for sub-cent accuracy across any instrument.
class GuitarPitchDetector {
  GuitarPitchDetector({
    this.windowSize = 4096,
    this.minFrequencyHz = 38.0,
    this.maxFrequencyHz = 1400.0,
    this.rmsThreshold = 0.0015,
    this.clarityThreshold = 0.60,
    this.mpmCutoff = 0.85,
  }) : assert(
         windowSize >= 1024 && (windowSize & (windowSize - 1)) == 0,
         'windowSize must be a power of 2 >= 1024',
       ),
       _halfWindow = windowSize ~/ 2,
       _filtered = Float64List(windowSize),
       _prefixSq = Float64List(windowSize + 1),
       _nsdf = Float64List(windowSize ~/ 2),
       _aRe = Float64List(windowSize),
       _aIm = Float64List(windowSize),
       _bRe = Float64List(windowSize),
       _bIm = Float64List(windowSize),
       _fftCos = Float64List(windowSize ~/ 2),
       _fftSin = Float64List(windowSize ~/ 2),
       _bitRev = Int32List(windowSize) {
    _initFftTables();
  }

  final int windowSize;
  final double minFrequencyHz;
  final double maxFrequencyHz;
  final double rmsThreshold;
  final double clarityThreshold;
  final double mpmCutoff;

  final int _halfWindow;
  final Float64List _filtered;
  final Float64List _prefixSq;
  final Float64List _nsdf;
  final Float64List _aRe;
  final Float64List _aIm;
  final Float64List _bRe;
  final Float64List _bIm;
  final Float64List _fftCos;
  final Float64List _fftSin;
  final Int32List _bitRev;

  int _cachedSampleRate = -1;
  double _hpB0 = 1, _hpB1 = 0, _hpB2 = 0, _hpA1 = 0, _hpA2 = 0;
  double _lpB0 = 1, _lpB1 = 0, _lpB2 = 0, _lpA1 = 0, _lpA2 = 0;

  void _initFftTables() {
    final n = windowSize;
    final half = n >> 1;
    for (var i = 0; i < half; i++) {
      final angle = -2.0 * math.pi * i / n;
      _fftCos[i] = math.cos(angle);
      _fftSin[i] = math.sin(angle);
    }
    var bits = 0;
    while ((1 << bits) < n) {
      bits++;
    }
    for (var i = 0; i < n; i++) {
      var x = i;
      var r = 0;
      for (var b = 0; b < bits; b++) {
        r = (r << 1) | (x & 1);
        x >>= 1;
      }
      _bitRev[i] = r;
    }
  }

  void _ensureFilterCoefficients(int sampleRate) {
    if (_cachedSampleRate == sampleRate) return;
    _cachedSampleRate = sampleRate;

    // 2nd-order Butterworth High-Pass at 32 Hz: strips DC/handling thumps while
    // passing bass E1 (41.2 Hz) and guitar low E2 (82.4 Hz) at full strength.
    const hpCutoff = 32.0;
    final hpW0 = 2.0 * math.pi * hpCutoff / sampleRate;
    final hpCos = math.cos(hpW0);
    final hpAlpha = math.sin(hpW0) / math.sqrt2;
    final hpA0 = 1.0 + hpAlpha;
    _hpB0 = ((1.0 + hpCos) * 0.5) / hpA0;
    _hpB1 = -(1.0 + hpCos) / hpA0;
    _hpB2 = ((1.0 + hpCos) * 0.5) / hpA0;
    _hpA1 = (-2.0 * hpCos) / hpA0;
    _hpA2 = (1.0 - hpAlpha) / hpA0;

    // 2nd-order Butterworth Low-Pass at 2400 Hz: attenuates pick/air hiss while
    // supporting guitar, ukulele, mandolin, violin, piano, and voice up to ~1.4 kHz.
    final lpCutoff = math.min(2400.0, sampleRate * 0.42);
    final lpW0 = 2.0 * math.pi * lpCutoff / sampleRate;
    final lpCos = math.cos(lpW0);
    final lpAlpha = math.sin(lpW0) / math.sqrt2;
    final lpA0 = 1.0 + lpAlpha;
    _lpB0 = ((1.0 - lpCos) * 0.5) / lpA0;
    _lpB1 = (1.0 - lpCos) / lpA0;
    _lpB2 = ((1.0 - lpCos) * 0.5) / lpA0;
    _lpA1 = (-2.0 * lpCos) / lpA0;
    _lpA2 = (1.0 - lpAlpha) / lpA0;
  }

  /// Analyzes a mono PCM window (length >= [windowSize]; uses the latest
  /// [windowSize] samples if longer).
  PitchFrameResult analyzeWindow(
    Float32List samples,
    int sampleRate, {
    double? searchMinHz,
    double? searchMaxHz,
    double? rmsOverrideThreshold,
  }) {
    final n = windowSize;
    if (samples.length < n || sampleRate <= 0) {
      return const PitchFrameResult(frequencyHz: null, clarity: 0, rms: 0);
    }

    final startOffset = samples.length - n;

    // 1. Compute mean & raw RMS.
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      sum += samples[startOffset + i];
    }
    final mean = sum / n;

    var sumSqRaw = 0.0;
    for (var i = 0; i < n; i++) {
      final v = samples[startOffset + i] - mean;
      sumSqRaw += v * v;
    }
    final rawRms = math.sqrt(sumSqRaw / n);
    final gate = rmsOverrideThreshold ?? rmsThreshold;
    if (rawRms < gate) {
      return PitchFrameResult(frequencyHz: null, clarity: 0, rms: rawRms);
    }

    // 2. Bandpass filter (32 Hz HPF -> 2400 Hz LPF) with brief 32-sample edge
    //    taper to avoid step transient at buffer start.
    _ensureFilterCoefficients(sampleRate);
    var hpX1 = 0.0, hpX2 = 0.0, hpY1 = 0.0, hpY2 = 0.0;
    var lpX1 = 0.0, lpX2 = 0.0, lpY1 = 0.0, lpY2 = 0.0;
    const taperLen = 32;

    _prefixSq[0] = 0.0;
    for (var i = 0; i < n; i++) {
      var x = samples[startOffset + i] - mean;
      if (i < taperLen) {
        x *= i / taperLen;
      }
      final hpY =
          _hpB0 * x +
          _hpB1 * hpX1 +
          _hpB2 * hpX2 -
          _hpA1 * hpY1 -
          _hpA2 * hpY2;
      hpX2 = hpX1;
      hpX1 = x;
      hpY2 = hpY1;
      hpY1 = hpY;

      final lpY =
          _lpB0 * hpY +
          _lpB1 * lpX1 +
          _lpB2 * lpX2 -
          _lpA1 * lpY1 -
          _lpA2 * lpY2;
      lpX2 = lpX1;
      lpX1 = hpY;
      lpY2 = lpY1;
      lpY1 = lpY;

      _filtered[i] = lpY;
      _prefixSq[i + 1] = _prefixSq[i] + lpY * lpY;
    }

    final filteredRms = math.sqrt(_prefixSq[n] / n);
    if (filteredRms < gate * 0.25) {
      return PitchFrameResult(frequencyHz: null, clarity: 0, rms: rawRms);
    }

    // 3. Skip the initial filter-settling margin (N/8 = 512 samples at N=4096)
    //    so the HPF is in steady state before MPM correlation.
    final settle = n >> 3;
    final steadyLen = n - settle;
    final corrW = steadyLen >> 1;

    for (var i = 0; i < corrW; i++) {
      _aRe[i] = _filtered[settle + i];
      _aIm[i] = 0.0;
    }
    for (var i = corrW; i < n; i++) {
      _aRe[i] = 0.0;
      _aIm[i] = 0.0;
    }
    for (var i = 0; i < steadyLen; i++) {
      _bRe[i] = _filtered[settle + i];
      _bIm[i] = 0.0;
    }
    for (var i = steadyLen; i < n; i++) {
      _bRe[i] = 0.0;
      _bIm[i] = 0.0;
    }

    _fft(_aRe, _aIm, inverse: false);
    _fft(_bRe, _bIm, inverse: false);

    // C[k] = conj(A[k]) * B[k]
    for (var k = 0; k < n; k++) {
      final ar = _aRe[k];
      final ai = _aIm[k];
      final br = _bRe[k];
      final bi = _bIm[k];
      _aRe[k] = ar * br + ai * bi;
      _aIm[k] = ar * bi - ai * br;
    }
    _fft(_aRe, _aIm, inverse: true);

    // 4. Compute NSDF(tau) = 2 * r(tau) / m(tau) for tau = 0 .. corrW-1.
    final eHead = _prefixSq[settle + corrW] - _prefixSq[settle];
    final invN = 1.0 / n;
    for (var tau = 0; tau < corrW; tau++) {
      final r = _aRe[tau] * invN;
      final eShift =
          _prefixSq[settle + corrW + tau] - _prefixSq[settle + tau];
      final m = eHead + eShift;
      _nsdf[tau] = m > 1e-12 ? (2.0 * r / m).clamp(-1.0, 1.0) : 0.0;
    }

    // 5. Determine valid lag bounds from frequency range.
    final minHz = (searchMinHz ?? minFrequencyHz).clamp(28.0, 600.0);
    final maxHz = (searchMaxHz ?? maxFrequencyHz).clamp(minHz + 10.0, 2200.0);
    final minLag = math.max(8, (sampleRate / maxHz).floor());
    final maxLag = math.min(corrW - 3, (sampleRate / minHz).ceil());
    if (minLag >= maxLag) {
      return PitchFrameResult(frequencyHz: null, clarity: 0, rms: rawRms);
    }

    // 6. MPM key-maximum peak picking (positive lobes after first zero crossing).
    final peakLags = <int>[];
    final peakVals = <double>[];

    var startTau = 1;
    while (startTau < maxLag && _nsdf[startTau] > 0.0) {
      startTau++;
    }
    startTau = math.max(startTau, minLag);

    var tau = startTau;
    while (tau <= maxLag) {
      while (tau <= maxLag && _nsdf[tau] <= 0.0) {
        tau++;
      }
      if (tau > maxLag) break;

      var bestLag = tau;
      var bestVal = _nsdf[tau];
      while (tau <= maxLag && _nsdf[tau] > 0.0) {
        if (_nsdf[tau] > bestVal) {
          bestVal = _nsdf[tau];
          bestLag = tau;
        }
        tau++;
      }
      if (bestLag >= minLag && bestLag <= maxLag && bestVal > 0.0) {
        peakLags.add(bestLag);
        peakVals.add(bestVal);
      }
    }

    if (peakLags.isEmpty) {
      return PitchFrameResult(frequencyHz: null, clarity: 0, rms: rawRms);
    }

    var nMax = 0.0;
    for (final v in peakVals) {
      if (v > nMax) nMax = v;
    }
    if (nMax < clarityThreshold) {
      return PitchFrameResult(frequencyHz: null, clarity: nMax, rms: rawRms);
    }

    final threshold = mpmCutoff * nMax;
    var chosenIndex = -1;
    for (var i = 0; i < peakVals.length; i++) {
      if (peakVals[i] >= threshold) {
        chosenIndex = i;
        break;
      }
    }
    if (chosenIndex < 0) {
      return PitchFrameResult(frequencyHz: null, clarity: nMax, rms: rawRms);
    }

    var chosenLag = peakLags[chosenIndex];
    var chosenVal = peakVals[chosenIndex];

    // 7. Bass fundamental guard (anti-octave-up error on low E2 / A2 / bass):
    //    If a phone mic attenuates the fundamental so the 2nd harmonic nearly
    //    matches it, NSDF(2 * tau) will still be strictly higher than NSDF(tau).
    for (var pass = 0; pass < 2; pass++) {
      final doubled = chosenLag * 2;
      if (doubled > maxLag) break;
      final candidateFreq = sampleRate / doubled;
      if (candidateFreq < minHz) break;
      final tol = math.max(3, (doubled * 0.025).round());
      var bestDoubleLag = -1;
      var bestDoubleVal = -1.0;
      for (var i = 0; i < peakLags.length; i++) {
        final lag = peakLags[i];
        if ((lag - doubled).abs() <= tol && peakVals[i] > bestDoubleVal) {
          bestDoubleVal = peakVals[i];
          bestDoubleLag = lag;
        }
      }
      if (bestDoubleLag >= 0 && bestDoubleVal > chosenVal + 0.025) {
        chosenLag = bestDoubleLag;
        chosenVal = bestDoubleVal;
      } else {
        break;
      }
    }

    // 8. Parabolic interpolation around chosenLag for sub-cent precision.
    final refinedLag = _parabolicInterpolate(chosenLag);
    if (refinedLag <= 0) {
      return PitchFrameResult(frequencyHz: null, clarity: chosenVal, rms: rawRms);
    }
    final freq = sampleRate / refinedLag;
    if (freq < minHz || freq > maxHz) {
      return PitchFrameResult(frequencyHz: null, clarity: chosenVal, rms: rawRms);
    }

    return PitchFrameResult(
      frequencyHz: freq,
      clarity: chosenVal,
      rms: rawRms,
    );
  }

  double _parabolicInterpolate(int lag) {
    if (lag <= 0 || lag >= _halfWindow - 1) return lag.toDouble();
    final yL = _nsdf[lag - 1];
    final yM = _nsdf[lag];
    final yR = _nsdf[lag + 1];
    final denom = yL - 2.0 * yM + yR;
    if (denom.abs() < 1e-12) return lag.toDouble();
    final delta = (0.5 * (yL - yR) / denom).clamp(-0.5, 0.5);
    return lag + delta;
  }

  /// In-place iterative radix-2 Cooley-Tukey FFT.
  void _fft(Float64List re, Float64List im, {required bool inverse}) {
    final n = windowSize;

    for (var i = 0; i < n; i++) {
      final j = _bitRev[i];
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }

    final sign = inverse ? -1.0 : 1.0;
    for (var len = 2; len <= n; len <<= 1) {
      final halfLen = len >> 1;
      final step = n ~/ len;
      for (var i = 0; i < n; i += len) {
        var twiddleIdx = 0;
        for (var j = 0; j < halfLen; j++) {
          final wr = _fftCos[twiddleIdx];
          final wi = sign * _fftSin[twiddleIdx];
          twiddleIdx += step;

          final uIdx = i + j;
          final vIdx = uIdx + halfLen;
          final vr = re[vIdx];
          final vi = im[vIdx];
          final tr = wr * vr - wi * vi;
          final ti = wr * vi + wi * vr;

          re[vIdx] = re[uIdx] - tr;
          im[vIdx] = im[uIdx] - ti;
          re[uIdx] += tr;
          im[uIdx] += ti;
        }
      }
    }
  }
}

/// Sliding ring buffer that accumulates incremental PCM chunks (e.g. 1024-sample
/// hops from Android `AudioRecord` or Linux `parec`) into overlapping windows of
/// length [windowSize].
class TunerAudioRingBuffer {
  TunerAudioRingBuffer({this.windowSize = 4096})
    : _ring = Float32List(windowSize),
      _ordered = Float32List(windowSize);

  final int windowSize;
  final Float32List _ring;
  final Float32List _ordered;
  int _writePos = 0;
  int _filled = 0;

  bool get isReady => _filled >= windowSize;

  void reset() {
    _writePos = 0;
    _filled = 0;
    _ring.fillRange(0, windowSize, 0.0);
  }

  /// Appends [chunk] to the ring buffer and returns a contiguous ordered view
  /// of the latest [windowSize] samples once full, or `null` if not yet filled.
  Float32List? push(Float32List chunk) {
    if (chunk.isEmpty) return isReady ? _ordered : null;

    if (chunk.length >= windowSize) {
      final offset = chunk.length - windowSize;
      for (var i = 0; i < windowSize; i++) {
        _ring[i] = chunk[offset + i];
      }
      _writePos = 0;
      _filled = windowSize;
      _ordered.setAll(0, _ring);
      return _ordered;
    }

    final firstPart = math.min(chunk.length, windowSize - _writePos);
    for (var i = 0; i < firstPart; i++) {
      _ring[_writePos + i] = chunk[i];
    }
    final remaining = chunk.length - firstPart;
    for (var i = 0; i < remaining; i++) {
      _ring[i] = chunk[firstPart + i];
    }
    _writePos = (_writePos + chunk.length) % windowSize;
    _filled = math.min(windowSize, _filled + chunk.length);
    if (!isReady) return null;

    final tailLen = windowSize - _writePos;
    for (var i = 0; i < tailLen; i++) {
      _ordered[i] = _ring[_writePos + i];
    }
    for (var i = 0; i < _writePos; i++) {
      _ordered[tailLen + i] = _ring[i];
    }
    return _ordered;
  }
}

/// Computes signed pitch deviation in cents (`+100` = 1 semitone sharp, `-100` = 1 semitone flat).
double centsBetween(double measuredHz, double targetHz) {
  if (measuredHz <= 0 || targetHz <= 0) return 0.0;
  return 1200.0 * (math.log(measuredHz / targetHz) / math.ln2);
}

/// Converts a MIDI note number to its equal-temperament frequency at A4 = 440 Hz.
double midiToFrequencyHz(int midiNote) =>
    440.0 * math.pow(2.0, (midiNote - 69) / 12.0).toDouble();

/// Maps any frequency in Hz to the nearest chromatic note across all 12 pitch
/// classes and octaves (`A4 = 440 Hz = MIDI 69`).
ChromaticNote nearestChromaticNote(double frequencyHz) {
  final midiFloat = 69.0 + 12.0 * (math.log(frequencyHz / 440.0) / math.ln2);
  final midiNote = midiFloat.round().clamp(12, 120);
  final pitchClass = ((midiNote % 12) + 12) % 12;
  final octave = (midiNote ~/ 12) - 1;
  return ChromaticNote(
    midiNote: midiNote,
    pitchClass: pitchClass,
    octave: octave,
    frequencyHz: midiToFrequencyHz(midiNote),
  );
}

/// Converts raw linear RMS amplitude in `[0, 1]` to a responsive logarithmic
/// VU level in `[0, 1]` spanning `-60 dBFS .. -10 dBFS`.
double rmsToMeterLevel(double rms) {
  if (rms <= 1e-6) return 0.0;
  final db = 20.0 * (math.log(rms) / math.ln10);
  return ((db + 60.0) / 50.0).clamp(0.0, 1.0);
}

/// Stateful real-time chromatic tuner tracker:
/// - Always-on automatic 12-note + octave detection across all instruments
/// - Boundary hysteresis between adjacent semitones to prevent flicker
/// - 3-frame median spike rejection + adaptive EMA cents smoothing
/// - In-tune hold progress (`±5 cents` sustained for ~0.45s)
class GuitarTunerTracker {
  GuitarTunerTracker({
    GuitarPitchDetector? detector,
    this.inTuneToleranceCents = 5.0,
    this.inTuneHoldDuration = const Duration(milliseconds: 450),
  }) : detector = detector ?? GuitarPitchDetector();

  final GuitarPitchDetector detector;
  final double inTuneToleranceCents;
  final Duration inTuneHoldDuration;

  ChromaticNote? _activeNote;
  ChromaticNote? _pendingNote;
  int _pendingNoteFrames = 0;

  final List<double> _recentCents = [];
  double? _smoothedCents;
  bool _wasActive = false;

  DateTime? _inTuneSince;

  ChromaticNote? get activeNote => _activeNote;

  void reset() {
    _resetSmoothing();
    _activeNote = null;
    _pendingNote = null;
    _pendingNoteFrames = 0;
    _wasActive = false;
  }

  void _resetSmoothing() {
    _recentCents.clear();
    _smoothedCents = null;
    _inTuneSince = null;
  }

  /// Processes a full window of PCM samples and returns a [TunerReading] when
  /// a musical pitch is detected, or `null` during silence/unpitched noise.
  TunerReading? processWindow(
    Float32List samples,
    int sampleRate, {
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();

    // RMS hysteresis so decaying acoustic sustain continues tracking smoothly.
    final rmsGate = _wasActive
        ? detector.rmsThreshold * 0.55
        : detector.rmsThreshold;

    final frame = detector.analyzeWindow(
      samples,
      sampleRate,
      rmsOverrideThreshold: rmsGate,
    );

    if (!frame.hasPitch) {
      _wasActive = false;
      _inTuneSince = null;
      return null;
    }

    final freq = frame.frequencyHz!;
    _wasActive = true;

    final candidate = nearestChromaticNote(freq);
    final current = _activeNote;
    if (current == null) {
      _activeNote = candidate;
      _pendingNote = null;
      _pendingNoteFrames = 0;
      _resetSmoothing();
    } else if (candidate.midiNote != current.midiNote) {
      final distFromCurrent = centsBetween(freq, current.frequencyHz).abs();
      // Switch immediately when clearly past the halfway boundary (> 70 cents);
      // require 2 consecutive frames near the ±50¢ boundary to avoid flicker.
      if (distFromCurrent > 70.0) {
        _activeNote = candidate;
        _pendingNote = null;
        _pendingNoteFrames = 0;
        _resetSmoothing();
      } else if (_pendingNote?.midiNote == candidate.midiNote) {
        _pendingNoteFrames++;
        if (_pendingNoteFrames >= 2) {
          _activeNote = candidate;
          _pendingNote = null;
          _pendingNoteFrames = 0;
          _resetSmoothing();
        }
      } else {
        _pendingNote = candidate;
        _pendingNoteFrames = 1;
      }
    } else {
      _pendingNote = null;
      _pendingNoteFrames = 0;
    }

    final target = _activeNote!;
    final rawCents = centsBetween(freq, target.frequencyHz);

    // 3-frame median filter rejects isolated pick-transient glitches.
    _recentCents.add(rawCents);
    if (_recentCents.length > 3) {
      _recentCents.removeAt(0);
    }
    final sorted = List<double>.of(_recentCents)..sort();
    final medianCents = sorted[sorted.length ~/ 2];

    // Adaptive EMA: snappy when tuning peg moves quickly, calm near 0¢.
    final prev = _smoothedCents;
    final double smoothed;
    if (prev == null) {
      smoothed = medianCents;
    } else {
      final delta = (medianCents - prev).abs();
      final alpha = delta > 18.0
          ? 0.55
          : (delta > 6.0 ? 0.35 : 0.22);
      smoothed = prev + alpha * (medianCents - prev);
    }
    _smoothedCents = smoothed;

    final isInTune = smoothed.abs() <= inTuneToleranceCents;
    var holdProgress = 0.0;
    if (isInTune) {
      _inTuneSince ??= ts;
      final elapsedMs = ts.difference(_inTuneSince!).inMilliseconds;
      holdProgress = (elapsedMs / inTuneHoldDuration.inMilliseconds).clamp(
        0.0,
        1.0,
      );
    } else {
      _inTuneSince = null;
    }

    return TunerReading(
      targetNote: target,
      frequencyHz: freq,
      rawCents: rawCents,
      smoothedCents: smoothed,
      clarity: frame.clarity,
      rms: frame.rms,
      isInTune: isInTune,
      inTuneHoldProgress: holdProgress,
    );
  }
}

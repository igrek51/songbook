import 'dart:math' as math;
import 'dart:typed_data';

import '../chords/model/note.dart';
import '../chords/syntax/chord_names.dart';
import '../models/enums.dart';

/// Sensitivity / noise-rejection profile for [GuitarTunerTracker].
enum TunerSensitivity {
  /// Strongest noise gate and strictest onset confirmation for noisy rooms.
  low(
    minOnsetRms: 0.011,
    minSustainRms: 0.0055,
    onsetSnrFactor: 3.6,
    sustainSnrFactor: 2.1,
    onsetClarity: 0.85,
    sustainClarity: 0.78,
    onsetCmndf: 0.14,
    sustainCmndf: 0.21,
    onsetConfirmFrames: 4,
    octaveConfirmFrames: 6,
  ),

  /// Balanced automatic noise rejection for typical rooms and instruments.
  normal(
    minOnsetRms: 0.0038,
    minSustainRms: 0.0022,
    onsetSnrFactor: 2.7,
    sustainSnrFactor: 1.65,
    onsetClarity: 0.80,
    sustainClarity: 0.72,
    onsetCmndf: 0.18,
    sustainCmndf: 0.26,
    onsetConfirmFrames: 3,
    octaveConfirmFrames: 5,
  ),

  /// Higher sensitivity for very soft acoustic instruments in quiet rooms.
  high(
    minOnsetRms: 0.0022,
    minSustainRms: 0.0014,
    onsetSnrFactor: 2.0,
    sustainSnrFactor: 1.35,
    onsetClarity: 0.74,
    sustainClarity: 0.66,
    onsetCmndf: 0.23,
    sustainCmndf: 0.31,
    onsetConfirmFrames: 2,
    octaveConfirmFrames: 4,
  );

  const TunerSensitivity({
    required this.minOnsetRms,
    required this.minSustainRms,
    required this.onsetSnrFactor,
    required this.sustainSnrFactor,
    required this.onsetClarity,
    required this.sustainClarity,
    required this.onsetCmndf,
    required this.sustainCmndf,
    required this.onsetConfirmFrames,
    required this.octaveConfirmFrames,
  });

  final double minOnsetRms;
  final double minSustainRms;
  final double onsetSnrFactor;
  final double sustainSnrFactor;
  final double onsetClarity;
  final double sustainClarity;
  final double onsetCmndf;
  final double sustainCmndf;
  final int onsetConfirmFrames;
  final int octaveConfirmFrames;
}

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
    this.filteredRms = 0.0,
    this.cmndf = 1.0,
  });

  /// Detected fundamental frequency in Hz, or `null` if unpitched/silent.
  final double? frequencyHz;

  /// Normalized periodicity clarity in `[0, 1]` from NSDF peak height.
  final double clarity;

  /// Raw wideband root-mean-square signal amplitude in `[0, 1]`.
  final double rms;

  /// Bandpass-filtered in-band RMS amplitude (`34-1800 Hz`) in `[0, 1]`.
  final double filteredRms;

  /// YIN Cumulative Mean Normalized Difference Function value at the detected
  /// period (`0.0` = perfectly periodic, `>= 0.25` = noisy/unpitched).
  final double cmndf;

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

/// Fast, pure-Dart chromatic pitch detector combining:
/// - 4th-order cascaded Butterworth bandpass pre-filtering (`34-1800 Hz`)
/// - FFT-accelerated McLeod Pitch Method (MPM) NSDF peak picking (`k = 0.91`)
/// - Exact YIN Cumulative Mean Normalized Difference Function (CMNDF)
///   cross-validation (reusing the same FFT correlation at zero extra FFT cost)
/// - Bass fundamental guard (anti-octave-up on weak-fundamental low strings)
/// - 50/60 Hz mains hum and sub-bass rumble rejection
/// - Parabolic sub-sample interpolation for sub-cent precision
class GuitarPitchDetector {
  GuitarPitchDetector({
    this.windowSize = 4096,
    this.minFrequencyHz = 38.0,
    this.maxFrequencyHz = 1400.0,
    this.rmsThreshold = 0.0025,
    this.clarityThreshold = 0.78,
    this.cmndfThreshold = 0.20,
    this.mpmCutoff = 0.91,
  }) : assert(
         windowSize >= 1024 && (windowSize & (windowSize - 1)) == 0,
         'windowSize must be a power of 2 >= 1024',
       ),
       _halfWindow = windowSize ~/ 2,
       _filtered = Float64List(windowSize),
       _prefixSq = Float64List(windowSize + 1),
       _nsdf = Float64List(windowSize ~/ 2),
       _cmndf = Float64List(windowSize ~/ 2),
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
  final double cmndfThreshold;
  final double mpmCutoff;

  final int _halfWindow;
  final Float64List _filtered;
  final Float64List _prefixSq;
  final Float64List _nsdf;
  final Float64List _cmndf;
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

    // Cascaded 2nd-order Butterworth High-Pass at 34 Hz (4th-order total,
    // -24 dB/oct): strips DC/handling thumps and sub-bass rumble while passing
    // bass E1 (41.2 Hz) and guitar low E2 (82.4 Hz) cleanly.
    const hpCutoff = 34.0;
    final hpW0 = 2.0 * math.pi * hpCutoff / sampleRate;
    final hpCos = math.cos(hpW0);
    final hpAlpha = math.sin(hpW0) / math.sqrt2;
    final hpA0 = 1.0 + hpAlpha;
    _hpB0 = ((1.0 + hpCos) * 0.5) / hpA0;
    _hpB1 = -(1.0 + hpCos) / hpA0;
    _hpB2 = ((1.0 + hpCos) * 0.5) / hpA0;
    _hpA1 = (-2.0 * hpCos) / hpA0;
    _hpA2 = (1.0 - hpAlpha) / hpA0;

    // Cascaded 2nd-order Butterworth Low-Pass at 1800 Hz (4th-order total,
    // -24 dB/oct): strongly attenuates fan whine, speech sibilance, and pick
    // scrape while supporting musical fundamentals up to 1.4 kHz.
    final lpCutoff = math.min(1800.0, sampleRate * 0.40);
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
    double? clarityOverrideThreshold,
    double? cmndfOverrideThreshold,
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
    if (rawRms < 1e-6) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms,
        filteredRms: rawRms,
      );
    }

    // 2. 4th-order Butterworth bandpass filter (34 Hz HPF -> 1800 Hz LPF) with
    //    brief 32-sample edge taper to avoid step transient at buffer start.
    //    Always run filtering when signal is non-silent so callers receive an
    //    accurate in-band filteredRms for adaptive noise-floor tracking.
    _ensureFilterCoefficients(sampleRate);
    var hp1X1 = 0.0, hp1X2 = 0.0, hp1Y1 = 0.0, hp1Y2 = 0.0;
    var hp2X1 = 0.0, hp2X2 = 0.0, hp2Y1 = 0.0, hp2Y2 = 0.0;
    var lp1X1 = 0.0, lp1X2 = 0.0, lp1Y1 = 0.0, lp1Y2 = 0.0;
    var lp2X1 = 0.0, lp2X2 = 0.0, lp2Y1 = 0.0, lp2Y2 = 0.0;
    const taperLen = 32;

    _prefixSq[0] = 0.0;
    for (var i = 0; i < n; i++) {
      var x = samples[startOffset + i] - mean;
      if (i < taperLen) {
        x *= i / taperLen;
      }

      // HPF stage 1
      final hp1Y =
          _hpB0 * x +
          _hpB1 * hp1X1 +
          _hpB2 * hp1X2 -
          _hpA1 * hp1Y1 -
          _hpA2 * hp1Y2;
      hp1X2 = hp1X1;
      hp1X1 = x;
      hp1Y2 = hp1Y1;
      hp1Y1 = hp1Y;

      // HPF stage 2
      final hp2Y =
          _hpB0 * hp1Y +
          _hpB1 * hp2X1 +
          _hpB2 * hp2X2 -
          _hpA1 * hp2Y1 -
          _hpA2 * hp2Y2;
      hp2X2 = hp2X1;
      hp2X1 = hp1Y;
      hp2Y2 = hp2Y1;
      hp2Y1 = hp2Y;

      // LPF stage 1
      final lp1Y =
          _lpB0 * hp2Y +
          _lpB1 * lp1X1 +
          _lpB2 * lp1X2 -
          _lpA1 * lp1Y1 -
          _lpA2 * lp1Y2;
      lp1X2 = lp1X1;
      lp1X1 = hp2Y;
      lp1Y2 = lp1Y1;
      lp1Y1 = lp1Y;

      // LPF stage 2
      final lp2Y =
          _lpB0 * lp1Y +
          _lpB1 * lp2X1 +
          _lpB2 * lp2X2 -
          _lpA1 * lp2Y1 -
          _lpA2 * lp2Y2;
      lp2X2 = lp2X1;
      lp2X1 = lp1Y;
      lp2Y2 = lp2Y1;
      lp2Y1 = lp2Y;

      _filtered[i] = lp2Y;
      _prefixSq[i + 1] = _prefixSq[i] + lp2Y * lp2Y;
    }

    // Measure in-band RMS over the steady-state portion (after filter settle).
    final settle = n >> 3;
    final steadyLen = n - settle;
    final steadyEnergy = _prefixSq[n] - _prefixSq[settle];
    final filteredRms = math.sqrt(steadyEnergy / steadyLen);

    final gate = rmsOverrideThreshold ?? rmsThreshold;
    // Reject if in-band energy is below gate OR signal is overwhelmingly
    // out-of-band noise (e.g., high-frequency hiss or desk thump).
    if (filteredRms < gate * 0.75 ||
        rawRms < gate ||
        filteredRms < rawRms * 0.16) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms,
        filteredRms: filteredRms,
      );
    }

    // 3. Linear cross-correlation via radix-2 FFT on steady-state segment.
    //    j in [0, corrW-1], tau in [0, corrW-1] => j + tau <= steadyLen - 2 < n,
    //    so zero-padded circular correlation equals exact linear correlation.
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

    // 4. Compute both MPM NSDF(tau) and YIN CMNDF(tau) in one linear pass.
    //    d(tau) = m(tau) - 2*r(tau), cmndf(tau) = d(tau) * tau / sum_{j=1..tau} d(j).
    final eHead = _prefixSq[settle + corrW] - _prefixSq[settle];
    final invN = 1.0 / n;
    _nsdf[0] = 1.0;
    _cmndf[0] = 1.0;
    var runningDiffSum = 0.0;
    for (var tau = 1; tau < corrW; tau++) {
      final r = _aRe[tau] * invN;
      final eShift =
          _prefixSq[settle + corrW + tau] - _prefixSq[settle + tau];
      final m = eHead + eShift;
      final nsdfVal = m > 1e-12 ? (2.0 * r / m).clamp(-1.0, 1.0) : 0.0;
      _nsdf[tau] = nsdfVal;

      final diff = math.max(0.0, m - 2.0 * r);
      runningDiffSum += diff;
      _cmndf[tau] = runningDiffSum > 1e-12
          ? (diff * tau / runningDiffSum).clamp(0.0, 2.0)
          : 1.0;
    }

    // 5. Determine valid lag bounds from frequency range.
    final minHz = (searchMinHz ?? minFrequencyHz).clamp(28.0, 600.0);
    final maxHz = (searchMaxHz ?? maxFrequencyHz).clamp(minHz + 10.0, 2200.0);
    final minLag = math.max(8, (sampleRate / maxHz).floor());
    final maxLag = math.min(corrW - 3, (sampleRate / minHz).ceil());
    if (minLag >= maxLag) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms,
        filteredRms: filteredRms,
      );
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
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms,
        filteredRms: filteredRms,
      );
    }

    final reqClarity = clarityOverrideThreshold ?? clarityThreshold;
    final reqCmndf = cmndfOverrideThreshold ?? cmndfThreshold;

    var nMax = 0.0;
    for (final v in peakVals) {
      if (v > nMax) nMax = v;
    }
    if (nMax < reqClarity) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: nMax,
        rms: rawRms,
        filteredRms: filteredRms,
      );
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
      return PitchFrameResult(
        frequencyHz: null,
        clarity: nMax,
        rms: rawRms,
        filteredRms: filteredRms,
      );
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
      if (bestDoubleLag >= 0 && bestDoubleVal > chosenVal + 0.02) {
        chosenLag = bestDoubleLag;
        chosenVal = bestDoubleVal;
      } else {
        break;
      }
    }

    // 8. YIN CMNDF cross-validation: reject colored room noise, fans, and
    //    low-frequency rumble that may produce a moderate NSDF lobe without a
    //    sharp cumulative-mean-normalized difference trough.
    final chosenCmndf = _cmndf[chosenLag];
    if (chosenVal < reqClarity || chosenCmndf > reqCmndf) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: chosenVal,
        rms: rawRms,
        filteredRms: filteredRms,
        cmndf: chosenCmndf,
      );
    }

    // 9. Parabolic interpolation around chosenLag for sub-cent precision.
    final refinedLag = _parabolicInterpolate(chosenLag);
    if (refinedLag <= 0) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: chosenVal,
        rms: rawRms,
        filteredRms: filteredRms,
        cmndf: chosenCmndf,
      );
    }
    final freq = sampleRate / refinedLag;
    if (freq < minHz || freq > maxHz) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: chosenVal,
        rms: rawRms,
        filteredRms: filteredRms,
        cmndf: chosenCmndf,
      );
    }

    // 10. Sub-bass rumble & 50/60 Hz AC mains hum guard:
    //     Below 65 Hz (sub-guitar range), require very clean periodicity so
    //     HVAC/room rumble does not trigger false bass notes. Dead-zones right
    //     on 50.0 Hz / 60.0 Hz (between equal-temperament semitones) require
    //     significantly higher amplitude to suppress electrical hum.
    if (freq < 65.0) {
      if (chosenVal < math.max(reqClarity, 0.88) ||
          chosenCmndf > math.min(reqCmndf, 0.12)) {
        return PitchFrameResult(
          frequencyHz: null,
          clarity: chosenVal,
          rms: rawRms,
          filteredRms: filteredRms,
          cmndf: chosenCmndf,
        );
      }
      final isMainsHumZone =
          (freq - 50.0).abs() < 0.65 || (freq - 60.0).abs() < 0.65;
      if (isMainsHumZone && filteredRms < math.max(gate * 4.0, 0.025)) {
        return PitchFrameResult(
          frequencyHz: null,
          clarity: chosenVal,
          rms: rawRms,
          filteredRms: filteredRms,
          cmndf: chosenCmndf,
        );
      }
    }

    return PitchFrameResult(
      frequencyHz: freq,
      clarity: chosenVal,
      rms: rawRms,
      filteredRms: filteredRms,
      cmndf: chosenCmndf,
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

/// Adaptive velocity-sensitive low-pass filter (Casiez et al., CHI 2012):
/// heavy damping when holding a steady pitch, low latency when turning a peg.
class _OneEuroFilter {
  static const double _minCutoff = 0.85;
  static const double _beta = 0.055;
  static const double _dCutoff = 1.0;

  double? _xPrev;
  double _dxPrev = 0.0;

  void reset() {
    _xPrev = null;
    _dxPrev = 0.0;
  }

  double _alpha(double cutoffHz, double dtSeconds) {
    final tau = 1.0 / (2.0 * math.pi * cutoffHz);
    return 1.0 / (1.0 + tau / dtSeconds);
  }

  double filter(double x, double dtSeconds) {
    final prev = _xPrev;
    if (prev == null) {
      _xPrev = x;
      _dxPrev = 0.0;
      return x;
    }
    final dt = dtSeconds.clamp(0.010, 0.150);
    final dx = (x - prev) / dt;
    final aD = _alpha(_dCutoff, dt);
    final dxHat = _dxPrev + aD * (dx - _dxPrev);
    _dxPrev = dxHat;

    final cutoff = _minCutoff + _beta * dxHat.abs();
    final a = _alpha(cutoff, dt);
    final xHat = prev + a * (x - prev);
    _xPrev = xHat;
    return xHat;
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
/// - Adaptive ambient noise-floor gate that automatically suppresses steady
///   room noise, fans, and Android mic preamp gain
/// - Multi-frame onset confirmation to ignore pick transients, clicks, and
///   ambient noise bursts
/// - Octave & harmonic jump guard during string decay
/// - Semitone boundary hysteresis (`±62¢`) to prevent oscillation between notes
/// - 5-frame median spike rejection + One-Euro adaptive low-pass smoothing
/// - In-tune hold progress (`±5 cents` sustained for ~0.45s)
class GuitarTunerTracker {
  GuitarTunerTracker({
    GuitarPitchDetector? detector,
    this.sensitivity = TunerSensitivity.normal,
    this.inTuneToleranceCents = 5.0,
    this.inTuneHoldDuration = const Duration(milliseconds: 450),
  }) : detector = detector ?? GuitarPitchDetector();

  final GuitarPitchDetector detector;
  TunerSensitivity sensitivity;
  final double inTuneToleranceCents;
  final Duration inTuneHoldDuration;

  static const int _medianWindowSize = 5;
  static const int _maxCoastFrames = 4;
  static const double _semitoneHysteresisCents = 62.0;
  static const double _candidateConsistencyCents = 35.0;

  ChromaticNote? _activeNote;
  final List<double> _onsetCandidatesHz = <double>[];
  final List<double> _pendingSwitchHz = <double>[];
  final List<double> _recentCents = <double>[];
  final _OneEuroFilter _centsFilter = _OneEuroFilter();

  int _missedFrames = 0;
  double _noiseFloorRms = 0.0010;
  int _unpitchedFrames = 0;
  DateTime? _lastFrameTs;
  DateTime? _inTuneSince;

  ChromaticNote? get activeNote => _activeNote;

  /// Current estimated ambient noise floor (in-band RMS).
  double get noiseFloorRms => _noiseFloorRms;

  void reset() {
    _resetSmoothing();
    _activeNote = null;
    _onsetCandidatesHz.clear();
    _pendingSwitchHz.clear();
    _missedFrames = 0;
    _noiseFloorRms = 0.0010;
    _unpitchedFrames = 0;
    _lastFrameTs = null;
  }

  void _resetSmoothing() {
    _recentCents.clear();
    _centsFilter.reset();
    _inTuneSince = null;
  }

  static double _median(List<double> values) {
    final sorted = List<double>.of(values)..sort();
    return sorted[sorted.length ~/ 2];
  }

  static bool _isHarmonicJump(double signedCents) {
    // Upward harmonic overtone takeovers (+1200¢, +1902¢, +2400¢) and
    // downward sub-octave glitches (-1200¢).
    return (signedCents - 1200.0).abs() <= 55.0 ||
        (signedCents + 1200.0).abs() <= 55.0 ||
        (signedCents - 1902.0).abs() <= 55.0 ||
        (signedCents - 2400.0).abs() <= 55.0;
  }

  void _updateNoiseFloor(PitchFrameResult frame) {
    final fRms = frame.filteredRms;
    if (!frame.hasPitch) {
      if (fRms < _noiseFloorRms) {
        _noiseFloorRms += 0.16 * (fRms - _noiseFloorRms);
      } else {
        // Track steady room noise upward without letting a single loud clap
        // spike the floor for seconds.
        final cap = math.max(0.05, _noiseFloorRms * 3.0);
        final target = math.min(fRms, cap);
        final alpha = _unpitchedFrames < 10 ? 0.28 : 0.045;
        _noiseFloorRms += alpha * (target - _noiseFloorRms);
      }
      _noiseFloorRms = _noiseFloorRms.clamp(0.0004, 0.06);
      _unpitchedFrames++;
    } else if (fRms < _noiseFloorRms) {
      _noiseFloorRms =
          (_noiseFloorRms + 0.08 * (fRms - _noiseFloorRms)).clamp(0.0004, 0.06);
    }
  }

  /// Processes a full window of PCM samples and returns a [TunerReading] when
  /// a stable musical pitch is confirmed, or `null` during silence, noise, or
  /// unconfirmed transients.
  TunerReading? processWindow(
    Float32List samples,
    int sampleRate, {
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    final defaultDt = 1024.0 / math.max(sampleRate, 8000);
    double dtSeconds = defaultDt;
    if (_lastFrameTs != null) {
      final diffSec = ts.difference(_lastFrameTs!).inMicroseconds / 1e6;
      if (diffSec >= 0.005 && diffSec <= 0.4) {
        dtSeconds = diffSec;
      }
    }
    _lastFrameTs = ts;

    final preset = sensitivity;
    final onsetRmsGate = math.max(
      preset.minOnsetRms,
      _noiseFloorRms * preset.onsetSnrFactor,
    );
    final sustainRmsGate = math.max(
      preset.minSustainRms,
      _noiseFloorRms * preset.sustainSnrFactor,
    );

    final isLocked = _activeNote != null;
    final frame = detector.analyzeWindow(
      samples,
      sampleRate,
      rmsOverrideThreshold: isLocked ? sustainRmsGate : onsetRmsGate,
      clarityOverrideThreshold: isLocked
          ? preset.sustainClarity
          : preset.onsetClarity,
      cmndfOverrideThreshold: isLocked
          ? preset.sustainCmndf
          : preset.onsetCmndf,
    );

    _updateNoiseFloor(frame);

    if (!frame.hasPitch) {
      _onsetCandidatesHz.clear();
      _pendingSwitchHz.clear();
      if (_activeNote != null) {
        _missedFrames++;
        if (_missedFrames >= _maxCoastFrames) {
          _activeNote = null;
          _missedFrames = 0;
          _resetSmoothing();
        }
      }
      return null;
    }

    final freq = frame.frequencyHz!;
    _missedFrames = 0;

    // 1. IDLE -> Require consecutive mutually-consistent frames before locking
    //    onto a brand-new note (eliminates pick-attack chaos & noise bursts).
    if (_activeNote == null) {
      if (_onsetCandidatesHz.isNotEmpty &&
          centsBetween(freq, _onsetCandidatesHz.last).abs() >
              _candidateConsistencyCents) {
        _onsetCandidatesHz.clear();
      }
      _onsetCandidatesHz.add(freq);
      if (_onsetCandidatesHz.length < preset.onsetConfirmFrames) {
        return null;
      }

      final confirmedHz = _median(_onsetCandidatesHz);
      final target = nearestChromaticNote(confirmedHz);
      _activeNote = target;
      _resetSmoothing();
      for (var i = 0; i < _onsetCandidatesHz.length - 1; i++) {
        _recentCents.add(centsBetween(_onsetCandidatesHz[i], target.frequencyHz));
      }
      _onsetCandidatesHz.clear();
      return _emitReading(
        target: target,
        rawCents: centsBetween(freq, target.frequencyHz),
        dtSeconds: dtSeconds,
        frame: frame,
        ts: ts,
      );
    }

    // 2. LOCKED -> Check whether the pitch stays on the active note or is a
    //    confirmed transition to a new note.
    final current = _activeNote!;
    final candidate = nearestChromaticNote(freq);
    final signedCentsFromCurrent = centsBetween(freq, current.frequencyHz);
    final distFromCurrent = signedCentsFromCurrent.abs();

    if (candidate.midiNote == current.midiNote ||
        distFromCurrent <= _semitoneHysteresisCents) {
      _pendingSwitchHz.clear();
      return _emitReading(
        target: current,
        rawCents: signedCentsFromCurrent,
        dtSeconds: dtSeconds,
        frame: frame,
        ts: ts,
      );
    }

    // Distant or adjacent-semitone pitch change: require multi-frame
    // confirmation (stricter for octave/harmonic jumps during string decay).
    final isHarmonic = _isHarmonicJump(signedCentsFromCurrent);
    final isAdjacent = distFromCurrent <= 160.0;
    final int requiredFrames;
    final double requiredClarity;
    final double requiredRms;

    if (isHarmonic) {
      requiredFrames = preset.octaveConfirmFrames;
      requiredClarity = math.max(preset.onsetClarity, 0.84);
      requiredRms = onsetRmsGate;
    } else if (isAdjacent) {
      requiredFrames = math.max(2, preset.onsetConfirmFrames - 1);
      requiredClarity = preset.sustainClarity;
      requiredRms = sustainRmsGate;
    } else {
      requiredFrames = preset.onsetConfirmFrames;
      requiredClarity = preset.onsetClarity;
      requiredRms = onsetRmsGate;
    }

    if (frame.clarity < requiredClarity || frame.filteredRms < requiredRms) {
      // Weak decay harmonic or noisy outlier: ignore without breaking lock.
      _pendingSwitchHz.clear();
      return null;
    }

    if (_pendingSwitchHz.isNotEmpty &&
        centsBetween(freq, _pendingSwitchHz.last).abs() >
            _candidateConsistencyCents) {
      _pendingSwitchHz.clear();
    }
    _pendingSwitchHz.add(freq);

    if (_pendingSwitchHz.length < requiredFrames) {
      return null;
    }

    final confirmedHz = _median(_pendingSwitchHz);
    final newTarget = nearestChromaticNote(confirmedHz);
    _activeNote = newTarget;
    _resetSmoothing();
    for (var i = 0; i < _pendingSwitchHz.length - 1; i++) {
      _recentCents.add(centsBetween(_pendingSwitchHz[i], newTarget.frequencyHz));
      if (_recentCents.length > _medianWindowSize) {
        _recentCents.removeAt(0);
      }
    }
    _pendingSwitchHz.clear();

    return _emitReading(
      target: newTarget,
      rawCents: centsBetween(freq, newTarget.frequencyHz),
      dtSeconds: dtSeconds,
      frame: frame,
      ts: ts,
    );
  }

  TunerReading _emitReading({
    required ChromaticNote target,
    required double rawCents,
    required double dtSeconds,
    required PitchFrameResult frame,
    required DateTime ts,
  }) {
    _recentCents.add(rawCents);
    while (_recentCents.length > _medianWindowSize) {
      _recentCents.removeAt(0);
    }
    final medianCents = _median(_recentCents);
    final smoothed = _centsFilter.filter(medianCents, dtSeconds);
    final smoothedHz =
        target.frequencyHz * math.pow(2.0, smoothed / 1200.0).toDouble();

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
      frequencyHz: smoothedHz,
      rawCents: rawCents,
      smoothedCents: smoothed,
      clarity: frame.clarity,
      rms: frame.rms,
      isInTune: isInTune,
      inTuneHoldProgress: holdProgress,
    );
  }
}

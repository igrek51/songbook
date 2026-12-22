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
    this.filteredRms = 0.0,
    this.cmndf = 1.0,
    this.spectralFlatness = 1.0,
  });

  /// Detected fundamental frequency in Hz, or `null` if unpitched/silent.
  final double? frequencyHz;

  /// Normalized periodicity clarity in `[0, 1]` from NSDF peak height.
  final double clarity;

  /// Raw wideband root-mean-square signal amplitude in `[0, 1+]`.
  final double rms;

  /// Bandpass-filtered in-band RMS amplitude (`36-1800 Hz`).
  final double filteredRms;

  /// YIN Cumulative Mean Normalized Difference Function value at the detected
  /// period (`0.0` = perfectly periodic, `>= 0.30` = noisy/unpitched).
  final double cmndf;

  /// Wiener entropy / spectral flatness in `(0, 1]` across `40-1800 Hz`:
  /// near `0.0` for tonal musical notes, `> 0.30` for broadband room noise.
  final double spectralFlatness;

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

/// Scale-invariant, pure-Dart chromatic pitch detector combining:
/// - 2nd-order Butterworth HPF (`36 Hz`, fast settling inside the 512-sample
///   margin) + 4th-order cascaded Butterworth LPF (`1800 Hz`, -24 dB/oct)
/// - FFT-accelerated McLeod Pitch Method (MPM) NSDF peak picking (`k = 0.87`)
///   with strict interior local-maximum validation
/// - Exact YIN Cumulative Mean Normalized Difference Function (CMNDF)
///   cross-validation (reusing the same FFT correlation at zero extra FFT cost)
/// - Spectral Flatness (Wiener entropy) tonality gate computed directly from
///   the same FFT spectrum to separate musical harmonics from broadband noise
///   even on very quiet microphones (`-72 dBFS`)
/// - Bass fundamental guard (anti-octave-up on weak-fundamental low strings)
/// - Sub-bass rumble and 50/60 Hz mains hum suppression
/// - Parabolic sub-sample interpolation for sub-cent precision
class GuitarPitchDetector {
  GuitarPitchDetector({
    this.windowSize = 4096,
    this.minFrequencyHz = 38.0,
    this.maxFrequencyHz = 1600.0,
    this.rmsThreshold = 0.00025,
    this.clarityThreshold = 0.72,
    this.cmndfThreshold = 0.26,
    this.spectralFlatnessThreshold = 0.34,
    this.mpmCutoff = 0.87,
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
  final double spectralFlatnessThreshold;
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

    // 2nd-order Butterworth High-Pass at 36 Hz: settles cleanly inside the
    // 512-sample settle margin while stripping DC/handling thumps and passing
    // bass E1 (41.2 Hz) and guitar low E2 (82.4 Hz) cleanly.
    const hpCutoff = 36.0;
    final hpW0 = 2.0 * math.pi * hpCutoff / sampleRate;
    final hpCos = math.cos(hpW0);
    final hpAlpha = math.sin(hpW0) / math.sqrt2;
    final hpA0 = 1.0 + hpAlpha;
    _hpB0 = ((1.0 + hpCos) * 0.5) / hpA0;
    _hpB1 = -(1.0 + hpCos) / hpA0;
    _hpB2 = ((1.0 + hpCos) * 0.5) / hpA0;
    _hpA1 = (-2.0 * hpCos) / hpA0;
    _hpA2 = (1.0 - hpAlpha) / hpA0;

    // Cascaded 2nd-order Butterworth Low-Pass at 2200 Hz (4th-order total,
    // -24 dB/oct): strongly attenuates fan whine, speech sibilance, and pick
    // scrape while settling in < 20 samples and supporting fundamentals up to
    // 1.6 kHz (guitar, ukulele, mandolin, violin, piano, whistling).
    final lpCutoff = math.min(2200.0, sampleRate * 0.42);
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
    double? flatnessOverrideThreshold,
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
    if (!rawRms.isFinite || rawRms < 1e-6) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms.isFinite ? rawRms : 0.0,
        filteredRms: rawRms.isFinite ? rawRms : 0.0,
      );
    }

    // 2. Bandpass filter (2nd-order 36 Hz HPF -> 4th-order 1800 Hz LPF) with a
    //    smooth 32-sample half-Hann entry taper to avoid step transients.
    _ensureFilterCoefficients(sampleRate);
    var hpX1 = 0.0, hpX2 = 0.0, hpY1 = 0.0, hpY2 = 0.0;
    var lp1X1 = 0.0, lp1X2 = 0.0, lp1Y1 = 0.0, lp1Y2 = 0.0;
    var lp2X1 = 0.0, lp2X2 = 0.0, lp2Y1 = 0.0, lp2Y2 = 0.0;
    const taperLen = 32;

    _prefixSq[0] = 0.0;
    for (var i = 0; i < n; i++) {
      var x = samples[startOffset + i] - mean;
      if (i < taperLen) {
        x *= 0.5 * (1.0 - math.cos(math.pi * i / taperLen));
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

      final lp1Y =
          _lpB0 * hpY +
          _lpB1 * lp1X1 +
          _lpB2 * lp1X2 -
          _lpA1 * lp1Y1 -
          _lpA2 * lp1Y2;
      lp1X2 = lp1X1;
      lp1X1 = hpY;
      lp1Y2 = lp1Y1;
      lp1Y1 = lp1Y;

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
    final steadyEnergy = math.max(0.0, _prefixSq[n] - _prefixSq[settle]);
    final filteredRms = math.sqrt(steadyEnergy / steadyLen);

    final gate = rmsOverrideThreshold ?? rmsThreshold;
    // Reject digital silence, below-gate frames, or signals dominated by
    // out-of-band noise (e.g., ultrasonic hiss or sub-bass thump).
    if (!filteredRms.isFinite ||
        filteredRms < gate * 0.70 ||
        rawRms < gate ||
        filteredRms < rawRms * 0.08) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms,
        filteredRms: filteredRms.isFinite ? filteredRms : 0.0,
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

    // 3b. Compute scale-invariant Spectral Flatness (Wiener entropy) across
    //     40-1800 Hz directly from the FFT spectrum of _b (zero extra FFTs!).
    //     Tonal notes have narrow harmonic spikes (flatness ~0.001-0.15);
    //     room/fan/pink/white noise has a broad flat spectrum (~0.30-0.85).
    final binMin = math.max(2, (40.0 * n / sampleRate).floor());
    final binMax = math.min((n >> 1) - 1, (1800.0 * n / sampleRate).ceil());
    var logPowerSum = 0.0;
    var linearPowerSum = 0.0;
    var binCount = 0;
    for (var k = binMin; k <= binMax; k++) {
      final p = _bRe[k] * _bRe[k] + _bIm[k] * _bIm[k];
      linearPowerSum += p;
      logPowerSum += math.log(p + 1e-18);
      binCount++;
    }
    final meanPower = binCount > 0 ? linearPowerSum / binCount : 0.0;
    final spectralFlatness = (binCount > 0 && meanPower > 1e-18)
        ? (math.exp(logPowerSum / binCount) / meanPower).clamp(0.0, 1.0)
        : 1.0;

    final reqFlatness =
        flatnessOverrideThreshold ?? spectralFlatnessThreshold;
    if (spectralFlatness > reqFlatness) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: 0,
        rms: rawRms,
        filteredRms: filteredRms,
        spectralFlatness: spectralFlatness,
      );
    }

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
    final eHead = math.max(0.0, _prefixSq[settle + corrW] - _prefixSq[settle]);
    final invN = 1.0 / n;
    _nsdf[0] = 1.0;
    _cmndf[0] = 1.0;
    var runningDiffSum = 0.0;
    for (var tau = 1; tau < corrW; tau++) {
      final r = _aRe[tau] * invN;
      final eShift = math.max(
        0.0,
        _prefixSq[settle + corrW + tau] - _prefixSq[settle + tau],
      );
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
        spectralFlatness: spectralFlatness,
      );
    }

    // 6. MPM key-maximum peak picking (strict interior local maxima inside
    //    positive lobes after the first zero crossing).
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
      final isLocalMax =
          bestLag >= minLag &&
          bestLag <= maxLag &&
          bestLag > 1 &&
          bestLag < corrW - 1 &&
          bestVal > 0.0 &&
          bestVal >= _nsdf[bestLag - 1] &&
          bestVal >= _nsdf[bestLag + 1];
      if (isLocalMax) {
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
        spectralFlatness: spectralFlatness,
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
        spectralFlatness: spectralFlatness,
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
        spectralFlatness: spectralFlatness,
      );
    }

    var chosenLag = peakLags[chosenIndex];
    var chosenVal = peakVals[chosenIndex];

    // 7. Bass fundamental guard (anti-octave-up error on low E2 / A2 / bass):
    //    If a phone/laptop mic attenuates the fundamental so the 2nd harmonic
    //    nearly matches it, NSDF(2 * tau) exceeds NSDF(tau) AND the spectrum
    //    contains genuine energy at the sub-fundamental (f/2) or its 3rd
    //    harmonic (1.5 * f), unlike a true mid-range note in colored noise.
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
      if (bestDoubleLag >= 0 && bestDoubleVal > chosenVal + 0.022) {
        final oddEnergy =
            _bandPeakPower(candidateFreq, sampleRate) +
            _bandPeakPower(candidateFreq * 3.0, sampleRate);
        final evenEnergy =
            _bandPeakPower(candidateFreq * 2.0, sampleRate) +
            _bandPeakPower(candidateFreq * 4.0, sampleRate);
        if (evenEnergy <= 1e-18 || oddEnergy >= evenEnergy * 0.03) {
          chosenLag = bestDoubleLag;
          chosenVal = bestDoubleVal;
          continue;
        }
      }
      break;
    }

    // 8. YIN CMNDF cross-validation (check ±1 sample neighborhood around NSDF
    //    peak to account for minor envelope tilt between NSDF max and CMNDF min).
    final chosenCmndf = _localMinCmndf(chosenLag, corrW);
    if (chosenVal < reqClarity || chosenCmndf > reqCmndf) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: chosenVal,
        rms: rawRms,
        filteredRms: filteredRms,
        cmndf: chosenCmndf,
        spectralFlatness: spectralFlatness,
      );
    }

    // 9. Parabolic interpolation around chosenLag for sub-cent precision.
    final refinedLag = _parabolicInterpolate(chosenLag);
    if (!refinedLag.isFinite || refinedLag <= 0) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: chosenVal,
        rms: rawRms,
        filteredRms: filteredRms,
        cmndf: chosenCmndf,
        spectralFlatness: spectralFlatness,
      );
    }
    final freq = sampleRate / refinedLag;
    if (!freq.isFinite || freq < minHz || freq > maxHz) {
      return PitchFrameResult(
        frequencyHz: null,
        clarity: chosenVal,
        rms: rawRms,
        filteredRms: filteredRms,
        cmndf: chosenCmndf,
        spectralFlatness: spectralFlatness,
      );
    }

    // 10. Sub-bass rumble & 50/60 Hz AC mains hum guard:
    //     Below 65 Hz (sub-guitar range), require very clean periodicity so
    //     HVAC/room rumble does not trigger false bass notes. Narrow dead-zones
    //     right on 50.0 Hz / 60.0 Hz (between equal-temperament semitones)
    //     require strong harmonic overtones (not a lone pure mains sine wave).
    if (freq < 65.0) {
      if (chosenVal < math.max(reqClarity, 0.86) ||
          chosenCmndf > math.min(reqCmndf, 0.14)) {
        return PitchFrameResult(
          frequencyHz: null,
          clarity: chosenVal,
          rms: rawRms,
          filteredRms: filteredRms,
          cmndf: chosenCmndf,
          spectralFlatness: spectralFlatness,
        );
      }
      final isMainsHumZone =
          (freq - 50.0).abs() < 0.65 || (freq - 60.0).abs() < 0.65;
      if (isMainsHumZone && filteredRms < math.max(gate * 8.0, 0.025)) {
        return PitchFrameResult(
          frequencyHz: null,
          clarity: chosenVal,
          rms: rawRms,
          filteredRms: filteredRms,
          cmndf: chosenCmndf,
          spectralFlatness: spectralFlatness,
        );
      }
    }

    return PitchFrameResult(
      frequencyHz: freq,
      clarity: chosenVal,
      rms: rawRms,
      filteredRms: filteredRms,
      cmndf: chosenCmndf,
      spectralFlatness: spectralFlatness,
    );
  }

  double _bandPeakPower(double freqHz, int sampleRate) {
    final centerBin = (freqHz * windowSize / sampleRate).round();
    final half = windowSize >> 1;
    final lo = math.max(1, centerBin - 2);
    final hi = math.min(half - 1, centerBin + 2);
    var best = 0.0;
    for (var k = lo; k <= hi; k++) {
      final p = _bRe[k] * _bRe[k] + _bIm[k] * _bIm[k];
      if (p > best) best = p;
    }
    return best;
  }

  double _localMinCmndf(int lag, int corrW) {
    var best = _cmndf[lag];
    if (lag > 1 && _cmndf[lag - 1] < best) best = _cmndf[lag - 1];
    if (lag + 1 < corrW && _cmndf[lag + 1] < best) best = _cmndf[lag + 1];
    return best;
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

/// Adaptive velocity-sensitive low-pass filter tuned for musical pitch
/// tracking: heavily damps oscillatory jitter (`dCutoff = 0.45 Hz` cancels
/// alternating wobble so `dxHat` stays near 0), while smoothly following
/// genuine directional tuning-peg turns.
class _OneEuroFilter {
  static const double _minCutoff = 0.42;
  static const double _beta = 0.018;
  static const double _dCutoff = 0.45;
  static const double _microDeadbandCents = 0.8;

  double? _xPrev;
  double _dxPrev = 0.0;

  double? get value => _xPrev;

  void reset() {
    _xPrev = null;
    _dxPrev = 0.0;
  }

  void seed(double initial) {
    _xPrev = initial;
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
    var a = _alpha(cutoff, dt);
    if ((x - prev).abs() < _microDeadbandCents) {
      a *= 0.5;
    }
    final xHat = prev + a * (x - prev);
    _xPrev = xHat;
    return xHat;
  }
}

class _TimedCandidate {
  const _TimedCandidate({required this.clockMs, required this.hz});

  final double clockMs;
  final double hz;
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

/// Converts raw linear RMS amplitude to a responsive logarithmic VU level in
/// `[0, 1]` spanning `-72 dBFS .. -12 dBFS`, so both quiet unamplified laptop
/// microphones and loud mobile microphones visibly move the loudness bar.
double rmsToMeterLevel(double rms) {
  if (!rms.isFinite || rms <= 1e-6) return 0.0;
  final db = 20.0 * (math.log(rms) / math.ln10);
  return ((db + 72.0) / 60.0).clamp(0.0, 1.0);
}

/// Fully automatic, adaptive real-time chromatic tuner tracker (zero manual
/// sensitivity settings required):
/// - Self-calibrating ambient noise-floor tracker (`-72 dBFS` to `-22 dBFS`)
///   that detects whisper-quiet acoustic strings in quiet rooms and
///   automatically raises the gate in noisy rooms
/// - Triple-lock tonality gating (MPM NSDF + YIN CMNDF + Spectral Flatness)
///   so broadband room noise, fans, and speech never trigger false pitches
/// - Time-windowed onset confirmation from silence (`120 ms`) to reject clicks
///   and pick-attack transients
/// - Minimum **0.5 s (`noteSwitchDuration`)** stability window before switching
///   from an active/recently-held note to any different note (tolerating natural
///   acoustic decay once the new note starts ringing)
/// - Semitone boundary hysteresis (`±65¢`) to prevent oscillation between notes
/// - Slew-limited 7-frame median spike rejection + low-jitter One-Euro filter
/// - In-tune hold progress (`±5 cents` sustained for ~0.45 s)
class GuitarTunerTracker {
  GuitarTunerTracker({
    GuitarPitchDetector? detector,
    this.noteSwitchDuration = const Duration(milliseconds: 500),
    this.noteHoldDuration = const Duration(milliseconds: 1200),
    this.inTuneToleranceCents = 5.0,
    this.inTuneHoldDuration = const Duration(milliseconds: 450),
  }) : detector = detector ?? GuitarPitchDetector();

  final GuitarPitchDetector detector;

  /// Minimum continuous stability window required before switching from an
  /// active (or recently held) note to a different pitch.
  final Duration noteSwitchDuration;

  /// Grace window during which a silent/decaying active note remains locked so
  /// brief pauses cannot bypass [noteSwitchDuration].
  final Duration noteHoldDuration;

  final double inTuneToleranceCents;
  final Duration inTuneHoldDuration;

  // Adaptive DSP thresholds (no manual sensitivity presets needed).
  static const double _minAbsoluteOnsetRms = 0.00025; // -72 dBFS
  static const double _minAbsoluteSustainRms = 0.00018; // -75 dBFS
  static const double _onsetSnrFactor = 1.9; // +5.6 dB above ambient floor
  static const double _sustainSnrFactor = 1.25; // +2.0 dB during natural decay
  static const double _onsetClarity = 0.72;
  static const double _sustainClarity = 0.62;
  static const double _onsetCmndf = 0.26;
  static const double _sustainCmndf = 0.36;
  static const double _onsetFlatness = 0.34;
  static const double _sustainFlatness = 0.42;

  static const int _onsetConfirmMs = 120;
  static const int _minOnsetFrames = 4;
  static const int _medianWindowSize = 7;
  static const int _maxSwitchMisses = 6;
  static const double _semitoneHysteresisCents = 65.0;
  static const double _candidateConsistencyCents = 42.0;
  static const double _maxSingleFrameJumpCents = 25.0;

  ChromaticNote? _activeNote;
  double _lastActiveClockMs = -1e9;

  final List<_TimedCandidate> _onsetCandidates = <_TimedCandidate>[];
  final List<_TimedCandidate> _pendingSwitch = <_TimedCandidate>[];
  int _pendingSwitchMisses = 0;

  final List<double> _recentCents = <double>[];
  final _OneEuroFilter _centsFilter = _OneEuroFilter();

  double _noiseFloorRms = 0.00025;
  int _consecutiveUnpitched = 0;
  int _unpitchedFrames = 0;
  double _clockMs = 0.0;
  DateTime? _lastFrameTs;
  double? _inTuneSinceClockMs;

  ChromaticNote? get activeNote => _activeNote;

  /// Current estimated ambient noise floor (in-band RMS).
  double get noiseFloorRms => _noiseFloorRms;

  void reset() {
    _resetSmoothing();
    _activeNote = null;
    _lastActiveClockMs = -1e9;
    _onsetCandidates.clear();
    _pendingSwitch.clear();
    _pendingSwitchMisses = 0;
    _noiseFloorRms = 0.00025;
    _consecutiveUnpitched = 0;
    _unpitchedFrames = 0;
    _clockMs = 0.0;
    _lastFrameTs = null;
  }

  void _resetSmoothing() {
    _recentCents.clear();
    _centsFilter.reset();
    _inTuneSinceClockMs = null;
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
    if (!fRms.isFinite) return;
    if (!frame.hasPitch) {
      _consecutiveUnpitched++;
      if (fRms < _noiseFloorRms) {
        // Adapt downward rapidly whenever room drops quieter.
        _noiseFloorRms += 0.25 * (fRms - _noiseFloorRms);
      } else if (_consecutiveUnpitched >= 6) {
        // Only adapt upward after >= 6 consecutive unpitched frames (~140 ms)
        // so loud pick-attack transients (2-4 frames) or claps never spike the
        // ambient floor and blind the tuner to quieter strings.
        final cap = math.min(0.06, _noiseFloorRms * 2.5 + 0.0015);
        final target = math.min(fRms, cap);
        final alpha = _unpitchedFrames < 18 ? 0.24 : 0.06;
        _noiseFloorRms += alpha * (target - _noiseFloorRms);
      }
      _noiseFloorRms = _noiseFloorRms.clamp(0.00012, 0.08);
      _unpitchedFrames++;
    } else {
      _consecutiveUnpitched = 0;
      if (fRms < _noiseFloorRms) {
        _noiseFloorRms = (_noiseFloorRms + 0.12 * (fRms - _noiseFloorRms))
            .clamp(0.00012, 0.08);
      }
    }
  }

  /// Processes a full window of PCM samples and returns a [TunerReading] when
  /// a stable musical pitch is confirmed, or `null` during silence, noise, or
  /// unconfirmed transients/switches.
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
      if (diffSec >= 0.005 && diffSec <= 1.0) {
        dtSeconds = diffSec;
      }
    }
    _lastFrameTs = ts;
    _clockMs += dtSeconds * 1000.0;

    // Release an active note only after true silence exceeds noteHoldDuration
    // so brief decay dips cannot bypass the 0.5 s note-switch window.
    if (_activeNote != null &&
        _clockMs - _lastActiveClockMs > noteHoldDuration.inMilliseconds) {
      _activeNote = null;
      _pendingSwitch.clear();
      _pendingSwitchMisses = 0;
      _resetSmoothing();
    }

    final onsetRmsGate = math.max(
      _minAbsoluteOnsetRms,
      _noiseFloorRms * _onsetSnrFactor,
    );
    final sustainRmsGate = math.max(
      _minAbsoluteSustainRms,
      _noiseFloorRms * _sustainSnrFactor,
    );

    // Use sustain thresholds when actively tracking a note OR when already
    // confirming an in-progress onset/note-switch so natural acoustic string
    // decay (e.g. A2 / E4 dropping 7x in 0.5 s) does not drop mid-confirmation.
    final isActivelySustaining =
        (_activeNote != null && (_clockMs - _lastActiveClockMs) <= 260.0) ||
        _onsetCandidates.isNotEmpty ||
        _pendingSwitch.isNotEmpty;

    final frame = detector.analyzeWindow(
      samples,
      sampleRate,
      rmsOverrideThreshold: isActivelySustaining
          ? sustainRmsGate
          : onsetRmsGate,
      clarityOverrideThreshold: isActivelySustaining
          ? _sustainClarity
          : _onsetClarity,
      cmndfOverrideThreshold: isActivelySustaining
          ? _sustainCmndf
          : _onsetCmndf,
      flatnessOverrideThreshold: isActivelySustaining
          ? _sustainFlatness
          : _onsetFlatness,
    );

    _updateNoiseFloor(frame);

    if (!frame.hasPitch) {
      if (_onsetCandidates.isNotEmpty) {
        // Allow a single noisy frame during onset without discarding all progress.
        if (_clockMs - _onsetCandidates.last.clockMs > 80.0) {
          _onsetCandidates.clear();
        }
      }
      if (_pendingSwitch.isNotEmpty) {
        _pendingSwitchMisses++;
        if (_pendingSwitchMisses >= _maxSwitchMisses) {
          _pendingSwitch.clear();
          _pendingSwitchMisses = 0;
        }
      }
      if (_activeNote != null && (_clockMs - _lastActiveClockMs) > 260.0) {
        _inTuneSinceClockMs = null;
      }
      return null;
    }

    final freq = frame.frequencyHz!;

    // 1. IDLE (true silence) -> Require consistent frames spanning
    //    _onsetConfirmMs before locking onto the first note.
    if (_activeNote == null) {
      if (_onsetCandidates.isEmpty) {
        // Starting a fresh candidate requires full onset quality & SNR.
        if (frame.filteredRms < onsetRmsGate ||
            frame.clarity < _onsetClarity ||
            frame.cmndf > _onsetCmndf ||
            frame.spectralFlatness > _onsetFlatness) {
          return null;
        }
      } else {
        final anchorHz = _onsetCandidates[_onsetCandidates.length ~/ 2].hz;
        if (centsBetween(freq, anchorHz).abs() > _candidateConsistencyCents) {
          _onsetCandidates.clear();
          if (frame.filteredRms < onsetRmsGate ||
              frame.clarity < _onsetClarity ||
              frame.cmndf > _onsetCmndf ||
              frame.spectralFlatness > _onsetFlatness) {
            return null;
          }
        }
      }

      _onsetCandidates.add(_TimedCandidate(clockMs: _clockMs, hz: freq));
      final spanMs = _clockMs - _onsetCandidates.first.clockMs;
      if (_onsetCandidates.length < _minOnsetFrames ||
          spanMs < _onsetConfirmMs) {
        return null;
      }

      // Use the settled latter half of the onset buffer to avoid sharp
      // initial pluck-tension excursion biasing the opening reading.
      final settleStart = _onsetCandidates.length ~/ 2;
      final settledHz = _onsetCandidates
          .sublist(settleStart)
          .map((c) => c.hz)
          .toList(growable: false);
      final confirmedHz = _median(settledHz);
      final target = nearestChromaticNote(confirmedHz);
      _activeNote = target;
      _lastActiveClockMs = _clockMs;
      _resetSmoothing();
      for (var i = 0; i < settledHz.length - 1; i++) {
        _recentCents.add(centsBetween(settledHz[i], target.frequencyHz));
        if (_recentCents.length > _medianWindowSize) {
          _recentCents.removeAt(0);
        }
      }
      _centsFilter.seed(centsBetween(confirmedHz, target.frequencyHz));
      _onsetCandidates.clear();

      return _emitReading(
        target: target,
        rawCents: centsBetween(freq, target.frequencyHz),
        dtSeconds: dtSeconds,
        frame: frame,
      );
    }

    // 2. LOCKED -> Stay on the current note unless a different note persists
    //    consistently for at least [noteSwitchDuration] (default 0.5 s).
    final current = _activeNote!;
    final candidate = nearestChromaticNote(freq);
    final signedCentsFromCurrent = centsBetween(freq, current.frequencyHz);
    final distFromCurrent = signedCentsFromCurrent.abs();

    if (candidate.midiNote == current.midiNote ||
        distFromCurrent <= _semitoneHysteresisCents) {
      _pendingSwitch.clear();
      _pendingSwitchMisses = 0;
      _lastActiveClockMs = _clockMs;
      return _emitReading(
        target: current,
        rawCents: signedCentsFromCurrent,
        dtSeconds: dtSeconds,
        frame: frame,
      );
    }

    // Different note detected: enforce a resilient rolling >= 0.5 s consensus
    // window so 1-2 isolated noisy/octave glitch frames during a real string
    // pluck do not reset switch progress, while short glitches (< 0.5 s) or
    // wandering room chatter can never trigger a switch.
    final isHarmonic = _isHarmonicJump(signedCentsFromCurrent);
    final isAdjacent = distFromCurrent <= 160.0;
    final double requiredDurationMs = isHarmonic
        ? math.max(noteSwitchDuration.inMilliseconds.toDouble(), 600.0)
        : noteSwitchDuration.inMilliseconds.toDouble();

    final isStartingSwitch = _pendingSwitch.isEmpty;
    final double requiredClarity = isHarmonic
        ? (isStartingSwitch ? 0.80 : 0.70)
        : (isStartingSwitch && !isAdjacent ? _onsetClarity : _sustainClarity);
    final double requiredRms = (isStartingSwitch && !isAdjacent)
        ? onsetRmsGate
        : sustainRmsGate;

    if (frame.clarity < requiredClarity || frame.filteredRms < requiredRms) {
      _pendingSwitchMisses++;
      if (_pendingSwitchMisses >= _maxSwitchMisses) {
        _pendingSwitch.clear();
        _pendingSwitchMisses = 0;
      }
      return null;
    }

    // Prune candidates older than the rolling switch window (+150 ms slack).
    final windowCutoffMs = _clockMs - requiredDurationMs - 150.0;
    while (_pendingSwitch.isNotEmpty &&
        _pendingSwitch.first.clockMs < windowCutoffMs) {
      _pendingSwitch.removeAt(0);
    }

    _pendingSwitchMisses = 0;
    _pendingSwitch.add(_TimedCandidate(clockMs: _clockMs, hz: freq));

    // Gather all candidates in the rolling window matching the current pitch
    // cluster (within ±42 cents), ignoring isolated outlier/octave glitch frames.
    final cluster = <_TimedCandidate>[];
    for (final c in _pendingSwitch) {
      if (centsBetween(c.hz, freq).abs() <= _candidateConsistencyCents) {
        cluster.add(c);
      }
    }

    final clusterSpanMs = cluster.isEmpty
        ? 0.0
        : (cluster.last.clockMs - cluster.first.clockMs);
    final hasConsensus =
        cluster.length >= 4 &&
        clusterSpanMs >= requiredDurationMs &&
        cluster.length * 2 >= _pendingSwitch.length;

    if (!hasConsensus) {
      return null;
    }

    // Switch confirmed after >= 0.5 s of dominant steady candidate pitch!
    final tailStart = math.max(0, cluster.length - _medianWindowSize);
    final tailHz = cluster
        .sublist(tailStart)
        .map((c) => c.hz)
        .toList(growable: false);
    final confirmedHz = _median(tailHz);
    final newTarget = nearestChromaticNote(confirmedHz);
    _activeNote = newTarget;
    _lastActiveClockMs = _clockMs;
    _pendingSwitch.clear();
    _pendingSwitchMisses = 0;
    _resetSmoothing();

    for (var i = 0; i < tailHz.length - 1; i++) {
      _recentCents.add(centsBetween(tailHz[i], newTarget.frequencyHz));
      if (_recentCents.length > _medianWindowSize) {
        _recentCents.removeAt(0);
      }
    }
    _centsFilter.seed(centsBetween(confirmedHz, newTarget.frequencyHz));

    return _emitReading(
      target: newTarget,
      rawCents: centsBetween(freq, newTarget.frequencyHz),
      dtSeconds: dtSeconds,
      frame: frame,
    );
  }

  TunerReading _emitReading({
    required ChromaticNote target,
    required double rawCents,
    required double dtSeconds,
    required PitchFrameResult frame,
  }) {
    final prevSmoothed = _centsFilter.value;
    final guardedCents = prevSmoothed == null
        ? rawCents
        : rawCents.clamp(
            prevSmoothed - _maxSingleFrameJumpCents,
            prevSmoothed + _maxSingleFrameJumpCents,
          );

    _recentCents.add(guardedCents);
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
      _inTuneSinceClockMs ??= _clockMs;
      final elapsedMs = _clockMs - _inTuneSinceClockMs!;
      holdProgress = (elapsedMs / inTuneHoldDuration.inMilliseconds).clamp(
        0.0,
        1.0,
      );
    } else {
      _inTuneSinceClockMs = null;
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

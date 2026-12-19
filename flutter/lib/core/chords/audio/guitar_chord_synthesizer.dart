import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/enums.dart';
import '../diagram/chord_diagrams_repository.dart';
import '../diagram/piano_chord_calculator.dart';

/// Pure-Dart Karplus-Strong plucked acoustic guitar chord synthesizer.
///
/// Resolves any chord name (e.g. `Cmaj7`, `F#m7`, `Dsus4`, `H7`, `fis`) or
/// explicit 6-string guitar voicing into exact MIDI pitches and generates a
/// warm, staggered low-to-high acoustic guitar strum PCM buffer with zero
/// external dependencies or audio asset files.
abstract final class GuitarChordSynthesizer {
  static const int defaultSampleRate = 44100;
  static const double defaultDurationSeconds = 1.35;
  static const double defaultStrumDelayMs = 30.0;

  /// Converts a MIDI note number (`69` = A4 = 440 Hz) to frequency in Hz.
  static double midiToFrequency(int midiNote) {
    return 440.0 * math.pow(2.0, (midiNote - 69) / 12.0).toDouble();
  }

  /// Converts a 6-string guitar fret list (`-1` muted, `0` open, `>0` fretted)
  /// to sounded MIDI note numbers in standard EADGBE tuning.
  static List<int> midiNotesFromGuitarFrets(List<int> frets) {
    final open = InstrumentSpec.guitar.openMidiNotes;
    final count = math.min(frets.length, open.length);
    final notes = <int>[];
    for (var i = 0; i < count; i++) {
      final fret = frets[i];
      if (fret < 0) continue;
      notes.add(open[i] + fret);
    }
    return notes;
  }

  /// Resolves [chordName] (in [sourceNotation]) to sounded acoustic guitar MIDI
  /// notes using the primary guitar voicing from [ChordDiagramsRepository],
  /// falling back to [PianoChordCalculator] mapped into guitar register for
  /// rare/exotic chord extensions not listed in the guitar voicing table.
  static List<int> resolveGuitarMidiNotes(
    String chordName, {
    ChordsNotation sourceNotation = ChordsNotation.english,
  }) {
    final cleaned = chordName.trim();
    if (cleaned.isEmpty) return const [];

    final guitarVoicings = ChordDiagramsRepository.findFrettedVoicings(
      cleaned,
      instrument: ChordsInstrument.guitar,
      sourceNotation: sourceNotation,
    );
    if (guitarVoicings.isNotEmpty) {
      final notes = midiNotesFromGuitarFrets(guitarVoicings.first.frets);
      if (notes.isNotEmpty) return notes;
    }

    // Fallback: derive pitches from PianoChordCalculator in guitar register (E2..E5).
    final piano = PianoChordCalculator.calculate(
      cleaned,
      sourceNotation: sourceNotation,
    );
    if (piano != null && piano.markedNotes.isNotEmpty) {
      final sorted = piano.markedNotes.toList()..sort();
      final notes = <int>[];
      for (final semitone in sorted) {
        var midi = 48 + semitone; // C3 base
        while (midi < 40) {
          midi += 12;
        }
        while (midi > 76) {
          midi -= 12;
        }
        if (!notes.contains(midi)) {
          notes.add(midi);
        }
      }
      notes.sort();
      return notes;
    }

    return const [];
  }

  /// Synthesizes a mono `Float32List` acoustic guitar strum (`[-1.0, 1.0]`)
  /// for the given [midiNotes] ordered low-to-high.
  static Float32List synthesize(
    List<int> midiNotes, {
    int sampleRate = defaultSampleRate,
    double durationSeconds = defaultDurationSeconds,
    double strumDelayMs = defaultStrumDelayMs,
  }) {
    if (midiNotes.isEmpty || sampleRate <= 0 || durationSeconds <= 0) {
      return Float32List(0);
    }

    final totalSamples = (sampleRate * durationSeconds).round();
    final mix = Float64List(totalSamples);
    final perStringScale = 1.0 / math.sqrt(midiNotes.length);
    final attackSamples = math.max(1, (sampleRate * 0.002).round());
    final tailFadeSamples = math.max(1, (sampleRate * 0.14).round());

    for (var sIdx = 0; sIdx < midiNotes.length; sIdx++) {
      final midi = midiNotes[sIdx];
      final freq = midiToFrequency(midi);
      final period = sampleRate / freq;
      final delayLen = period.floor();
      if (delayLen < 2) continue;

      final startOffset = (sIdx * strumDelayMs * sampleRate / 1000.0).round();
      if (startOffset >= totalSamples) continue;

      // Deterministic noise burst smoothed twice for warm acoustic pick pluck.
      final rng = math.Random(1009 + midi * 37 + sIdx * 13);
      final ring = Float64List(delayLen);
      var mean = 0.0;
      for (var i = 0; i < delayLen; i++) {
        final v = rng.nextDouble() * 2.0 - 1.0;
        ring[i] = v;
        mean += v;
      }
      mean /= delayLen;
      for (var i = 0; i < delayLen; i++) {
        ring[i] -= mean;
      }
      // 2-pass circular smoothing tames harsh high-frequency pick hiss.
      for (var pass = 0; pass < 2; pass++) {
        final prevLast = ring[delayLen - 1];
        var prev = prevLast;
        for (var i = 0; i < delayLen; i++) {
          final cur = ring[i];
          ring[i] = 0.5 * (prev + cur);
          prev = cur;
        }
      }

      // Slightly higher damping on treble strings for natural guitar balance.
      final decay =
          (0.9966 - (freq - 82.0).clamp(0.0, 500.0) * 0.0000035).clamp(
            0.9938,
            0.9968,
          );
      // Warm one-pole blend (higher blend = brighter, lower = warmer).
      const brightness = 0.48;
      final available = totalSamples - startOffset;
      var pos = 0;
      var prevOut = 0.0;

      for (var n = 0; n < available; n++) {
        final nextPos = pos + 1 < delayLen ? pos + 1 : 0;
        final current = ring[pos];
        final filtered =
            decay * (brightness * current + (1.0 - brightness) * ring[nextPos]);
        ring[pos] = filtered;
        pos = nextPos;

        // Gentle body low-pass smoothing on output.
        final sample = 0.72 * current + 0.28 * prevOut;
        prevOut = sample;

        var env = 1.0;
        if (n < attackSamples) {
          env = n / attackSamples;
        }
        final remaining = available - n;
        if (remaining < tailFadeSamples) {
          env *= remaining / tailFadeSamples;
        }

        mix[startOffset + n] += sample * env * perStringScale;
      }
    }

    // Soft peak normalization to 0.85 to avoid clipping across all voicings.
    var peak = 0.0;
    for (var i = 0; i < totalSamples; i++) {
      final a = mix[i].abs();
      if (a > peak) peak = a;
    }

    final out = Float32List(totalSamples);
    final norm = peak > 1e-6 ? 0.85 / peak : 0.0;
    for (var i = 0; i < totalSamples; i++) {
      out[i] = (mix[i] * norm).clamp(-1.0, 1.0);
    }
    return out;
  }

  /// Encodes normalized float samples (`[-1.0, 1.0]`) to little-endian 16-bit
  /// signed PCM bytes.
  static Uint8List encodePcm16(Float32List samples) {
    final byteData = ByteData(samples.length * 2);
    for (var i = 0; i < samples.length; i++) {
      final s = (samples[i].clamp(-1.0, 1.0) * 32767.0).round().clamp(
        -32768,
        32767,
      );
      byteData.setInt16(i * 2, s, Endian.little);
    }
    return byteData.buffer.asUint8List();
  }

  /// Encodes normalized float samples into a standard 16-bit mono PCM WAV file.
  static Uint8List encodeWav(
    Float32List samples, {
    int sampleRate = defaultSampleRate,
  }) {
    final pcm = encodePcm16(samples);
    final dataSize = pcm.length;
    final header = ByteData(44);
    // RIFF header
    header.setUint32(0, 0x52494646, Endian.big); // "RIFF"
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint32(8, 0x57415645, Endian.big); // "WAVE"
    // fmt chunk
    header.setUint32(12, 0x666d7420, Endian.big); // "fmt "
    header.setUint32(16, 16, Endian.little); // PCM fmt chunk size
    header.setUint16(20, 1, Endian.little); // PCM format
    header.setUint16(22, 1, Endian.little); // Mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
    header.setUint16(32, 2, Endian.little); // Block align
    header.setUint16(34, 16, Endian.little); // Bits per sample
    // data chunk
    header.setUint32(36, 0x64617461, Endian.big); // "data"
    header.setUint32(40, dataSize, Endian.little);

    final wav = Uint8List(44 + dataSize);
    wav.setRange(0, 44, header.buffer.asUint8List());
    wav.setRange(44, 44 + dataSize, pcm);
    return wav;
  }
}

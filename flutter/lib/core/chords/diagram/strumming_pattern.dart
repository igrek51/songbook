/// Stroke kind inside a parsed strumming pattern.
enum StrumStroke {
  down,
  up,
  mute,
  rest;

  String get symbol => switch (this) {
    StrumStroke.down => 'D',
    StrumStroke.up => 'U',
    StrumStroke.mute => 'X',
    StrumStroke.rest => '·',
  };

  String get arrow => switch (this) {
    StrumStroke.down => '↓',
    StrumStroke.up => '↑',
    StrumStroke.mute => '×',
    StrumStroke.rest => '·',
  };
}

/// Single step in a rhythmic strumming pattern.
class StrumStep {
  const StrumStep({
    required this.index,
    required this.stroke,
    this.accented = false,
  });

  final int index;
  final StrumStroke stroke;
  final bool accented;
}

/// Parsed strumming pattern with timing calculation for audio/visual playback.
class StrummingPattern {
  const StrummingPattern({
    required this.raw,
    required this.steps,
    required this.tempoBpm,
    this.metre,
  });

  final String raw;
  final List<StrumStep> steps;
  final int tempoBpm;
  final String? metre;

  bool get isEmpty => steps.isEmpty;

  /// Beats per bar parsed from [metre] (e.g. `4/4` -> 4, `3/4` -> 3, `6/8` -> 6).
  int get beatsPerBar {
    if (metre == null || metre!.trim().isEmpty) return 4;
    final parts = metre!.trim().split('/');
    final top = int.tryParse(parts.first.trim());
    if (top == null || top <= 0 || top > 12) return 4;
    return top;
  }

  /// Duration of one step in milliseconds based on [tempoBpm] and step density.
  ///
  /// For a typical 8-step 4/4 pattern (`D - DU - UDU`), each step is an 8th note
  /// (half a beat = `60000 / bpm / 2`). For a 4-step pattern, each step is a
  /// quarter note. For 16-step patterns, each step is a 16th note.
  Duration get stepDuration {
    final safeBpm = tempoBpm.clamp(30, 240);
    final quarterMs = 60000.0 / safeBpm;
    final beats = beatsPerBar;
    final count = steps.isEmpty ? beats : steps.length;
    final stepsPerBeat = count <= beats
        ? 1.0
        : (count <= beats * 2 ? 2.0 : 4.0);
    final ms = (quarterMs / stepsPerBeat).round().clamp(80, 2000);
    return Duration(milliseconds: ms);
  }

  /// Parse free-form strumming strings such as:
  /// - `D - DU - UDU`
  /// - `D D U U D U`
  /// - `D x U - D U`
  /// - `↓ · ↓↑ · ↑↓↑`
  static StrummingPattern parse(
    String raw, {
    int? tempoBpm,
    String? metre,
  }) {
    final steps = <StrumStep>[];
    final cleaned = raw.trim();
    var idx = 0;

    for (var i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      if (ch == ' ' || ch == '|' || ch == ',' || ch == '\t') continue;

      final StrumStroke? stroke;
      var accented = false;

      switch (ch) {
        case 'D':
        case '↓':
          stroke = StrumStroke.down;
          accented = idx == 0 || (idx % 4 == 0);
        case 'd':
          stroke = StrumStroke.down;
          accented = false;
        case 'U':
        case '↑':
          stroke = StrumStroke.up;
          accented = false;
        case 'u':
          stroke = StrumStroke.up;
          accented = false;
        case 'X':
        case 'x':
        case '×':
          stroke = StrumStroke.mute;
          accented = true;
        case '-':
        case '_':
        case '.':
        case '·':
          stroke = StrumStroke.rest;
          accented = false;
        default:
          stroke = null;
      }

      if (stroke != null) {
        steps.add(StrumStep(index: idx, stroke: stroke, accented: accented));
        idx++;
      }
    }

    return StrummingPattern(
      raw: cleaned,
      steps: List<StrumStep>.unmodifiable(steps),
      tempoBpm: (tempoBpm != null && tempoBpm > 0) ? tempoBpm : 100,
      metre: metre,
    );
  }
}

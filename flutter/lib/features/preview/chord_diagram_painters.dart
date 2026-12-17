import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/enums.dart';

/// Crisp vector fretboard chord diagram supporting both Vertical (nut at top)
/// and Horizontal (nut on left) orientations for Guitar, Ukulele, and Mandolin.
class FretboardDiagramWidget extends StatelessWidget {
  const FretboardDiagramWidget({
    super.key,
    required this.voicing,
    required this.spec,
    this.style = ChordDiagramStyle.vertical,
    this.width,
    this.height,
  });

  final FretboardVoicing voicing;
  final InstrumentSpec spec;
  final ChordDiagramStyle style;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accentColor = isDark
        ? const Color(0xFFFF6B6B)
        : const Color(0xFFD32F2F);

    final defaultW = style == ChordDiagramStyle.vertical ? 188.0 : 250.0;
    final defaultH = style == ChordDiagramStyle.vertical ? 210.0 : 168.0;

    return SizedBox(
      width: width ?? defaultW,
      height: height ?? defaultH,
      child: CustomPaint(
        painter: _FretboardPainter(
          voicing: voicing,
          spec: spec,
          style: style,
          gridColor: colorScheme.outlineVariant,
          nutColor: colorScheme.onSurface,
          dotColor: accentColor,
          dotTextColor: Colors.white,
          labelColor: colorScheme.onSurfaceVariant,
          mutedColor: colorScheme.outline,
        ),
      ),
    );
  }
}

class _FretboardPainter extends CustomPainter {
  const _FretboardPainter({
    required this.voicing,
    required this.spec,
    required this.style,
    required this.gridColor,
    required this.nutColor,
    required this.dotColor,
    required this.dotTextColor,
    required this.labelColor,
    required this.mutedColor,
  });

  final FretboardVoicing voicing;
  final InstrumentSpec spec;
  final ChordDiagramStyle style;
  final Color gridColor;
  final Color nutColor;
  final Color dotColor;
  final Color dotTextColor;
  final Color labelColor;
  final Color mutedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (style == ChordDiagramStyle.vertical) {
      _paintVertical(canvas, size);
    } else {
      _paintHorizontal(canvas, size);
    }
  }

  void _paintVertical(Canvas canvas, Size size) {
    final strings = spec.stringCount;
    final frets = voicing.fretCount;

    final leftPad = voicing.startsAtNut ? 22.0 : 38.0;
    const rightPad = 18.0;
    const topPad = 28.0;
    const bottomPad = 24.0;

    final gridW = math.max(10.0, size.width - leftPad - rightPad);
    final gridH = math.max(10.0, size.height - topPad - bottomPad);
    final stringStep = strings > 1 ? gridW / (strings - 1) : gridW;
    final fretStep = gridH / frets;

    final linePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.4;
    final nutPaint = Paint()
      ..color = nutColor
      ..strokeWidth = voicing.startsAtNut ? 4.5 : 1.6
      ..strokeCap = StrokeCap.square;

    // Fret lines
    for (var f = 0; f <= frets; f++) {
      final y = topPad + f * fretStep;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + gridW, y),
        f == 0 ? nutPaint : linePaint,
      );
    }

    // String lines (slightly thicker for bass strings)
    for (var s = 0; s < strings; s++) {
      final x = leftPad + s * stringStep;
      final thickness = 1.2 + ((strings - 1 - s) / math.max(1, strings)) * 0.9;
      canvas.drawLine(
        Offset(x, topPad),
        Offset(x, topPad + gridH),
        Paint()
          ..color = gridColor
          ..strokeWidth = thickness,
      );
    }

    // Base fret label if shifted above fret 1
    if (!voicing.startsAtNut) {
      _drawCenteredText(
        canvas,
        '${voicing.baseFret}fr',
        Offset(leftPad - 20, topPad + fretStep * 0.5),
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: labelColor,
          fontFamily: 'Roboto',
        ),
      );
    }

    // Barre pill
    final dotRadius = math.min(stringStep * 0.34, fretStep * 0.32).clamp(6.0, 12.0);
    final barre = voicing.barre;
    if (barre != null) {
      final relFret = barre.fret - voicing.baseFret;
      if (relFret >= 0 && relFret < frets) {
        final cy = topPad + (relFret + 0.5) * fretStep;
        final x1 = leftPad + barre.startString * stringStep;
        final x2 = leftPad + barre.endString * stringStep;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTRB(
            x1 - dotRadius,
            cy - dotRadius * 0.85,
            x2 + dotRadius,
            cy + dotRadius * 0.85,
          ),
          Radius.circular(dotRadius),
        );
        canvas.drawRRect(rect, Paint()..color = dotColor);
      }
    }

    final dotPaint = Paint()..color = dotColor;
    final openPaint = Paint()
      ..color = nutColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    final mutedPaint = Paint()
      ..color = mutedColor
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    // String markers (open/muted/fretted) + string names
    for (var s = 0; s < strings; s++) {
      final x = leftPad + s * stringStep;
      final fret = s < voicing.frets.length ? voicing.frets[s] : -1;

      if (fret < 0) {
        final r = math.min(5.0, stringStep * 0.2);
        const cy = topPad - 13;
        canvas.drawLine(Offset(x - r, cy - r), Offset(x + r, cy + r), mutedPaint);
        canvas.drawLine(Offset(x + r, cy - r), Offset(x - r, cy + r), mutedPaint);
      } else if (fret == 0) {
        final r = math.min(5.5, stringStep * 0.22);
        canvas.drawCircle(Offset(x, topPad - 13), r, openPaint);
      } else {
        final relFret = fret - voicing.baseFret;
        if (relFret >= 0 && relFret < frets) {
          final cy = topPad + (relFret + 0.5) * fretStep;
          final insideBarre =
              barre != null &&
              fret == barre.fret &&
              s >= barre.startString &&
              s <= barre.endString;
          if (!insideBarre) {
            canvas.drawCircle(Offset(x, cy), dotRadius, dotPaint);
          }
        }
      }

      // Bottom string label
      _drawCenteredText(
        canvas,
        spec.stringLabels[s],
        Offset(x, topPad + gridH + 13),
        TextStyle(
          fontSize: 11,
          color: labelColor,
          fontFamily: 'RobotoMono',
        ),
      );
    }
  }

  void _paintHorizontal(Canvas canvas, Size size) {
    final strings = spec.stringCount;
    final frets = voicing.fretCount;

    const leftPad = 42.0;
    const rightPad = 16.0;
    final topPad = voicing.startsAtNut ? 18.0 : 28.0;
    const bottomPad = 14.0;

    final gridW = math.max(10.0, size.width - leftPad - rightPad);
    final gridH = math.max(10.0, size.height - topPad - bottomPad);
    final fretStep = gridW / frets;
    final stringStep = strings > 1 ? gridH / (strings - 1) : gridH;

    final linePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.4;
    final nutPaint = Paint()
      ..color = nutColor
      ..strokeWidth = voicing.startsAtNut ? 4.5 : 1.6
      ..strokeCap = StrokeCap.square;

    // Vertical fret lines
    for (var f = 0; f <= frets; f++) {
      final x = leftPad + f * fretStep;
      canvas.drawLine(
        Offset(x, topPad),
        Offset(x, topPad + gridH),
        f == 0 ? nutPaint : linePaint,
      );
    }

    // Horizontal string lines (highest string at top, lowest at bottom)
    for (var s = 0; s < strings; s++) {
      final row = strings - 1 - s;
      final y = topPad + row * stringStep;
      final thickness = 1.2 + ((strings - 1 - s) / math.max(1, strings)) * 0.9;
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + gridW, y),
        Paint()
          ..color = gridColor
          ..strokeWidth = thickness,
      );
    }

    if (!voicing.startsAtNut) {
      _drawCenteredText(
        canvas,
        '${voicing.baseFret}fr',
        Offset(leftPad + fretStep * 0.5, topPad - 14),
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: labelColor,
          fontFamily: 'Roboto',
        ),
      );
    }

    final dotRadius = math.min(fretStep * 0.3, stringStep * 0.36).clamp(5.5, 11.0);
    final barre = voicing.barre;
    if (barre != null) {
      final relFret = barre.fret - voicing.baseFret;
      if (relFret >= 0 && relFret < frets) {
        final cx = leftPad + (relFret + 0.5) * fretStep;
        final yTop = topPad + (strings - 1 - barre.endString) * stringStep;
        final yBot = topPad + (strings - 1 - barre.startString) * stringStep;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTRB(
            cx - dotRadius * 0.85,
            yTop - dotRadius,
            cx + dotRadius * 0.85,
            yBot + dotRadius,
          ),
          Radius.circular(dotRadius),
        );
        canvas.drawRRect(rect, Paint()..color = dotColor);
      }
    }

    final dotPaint = Paint()..color = dotColor;
    final openPaint = Paint()
      ..color = nutColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final mutedPaint = Paint()
      ..color = mutedColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (var s = 0; s < strings; s++) {
      final row = strings - 1 - s;
      final y = topPad + row * stringStep;
      final fret = s < voicing.frets.length ? voicing.frets[s] : -1;

      // String label on far left
      _drawCenteredText(
        canvas,
        spec.stringLabels[s],
        Offset(10, y),
        TextStyle(
          fontSize: 11,
          color: labelColor,
          fontFamily: 'RobotoMono',
        ),
      );

      if (fret < 0) {
        final r = math.min(4.5, stringStep * 0.22);
        const cx = leftPad - 14;
        canvas.drawLine(Offset(cx - r, y - r), Offset(cx + r, y + r), mutedPaint);
        canvas.drawLine(Offset(cx + r, y - r), Offset(cx - r, y + r), mutedPaint);
      } else if (fret == 0) {
        final r = math.min(5.0, stringStep * 0.24);
        canvas.drawCircle(Offset(leftPad - 14, y), r, openPaint);
      } else {
        final relFret = fret - voicing.baseFret;
        if (relFret >= 0 && relFret < frets) {
          final cx = leftPad + (relFret + 0.5) * fretStep;
          final insideBarre =
              barre != null &&
              fret == barre.fret &&
              s >= barre.startString &&
              s <= barre.endString;
          if (!insideBarre) {
            canvas.drawCircle(Offset(cx, y), dotRadius, dotPaint);
          }
        }
      }
    }
  }

  void _drawCenteredText(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style,
  ) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(covariant _FretboardPainter oldDelegate) =>
      oldDelegate.voicing != voicing ||
      oldDelegate.spec != spec ||
      oldDelegate.style != style ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.dotColor != dotColor;
}

/// Crisp vector Piano keyboard chord diagram.
class PianoDiagramWidget extends StatelessWidget {
  const PianoDiagramWidget({
    super.key,
    required this.voicing,
    this.height = 128,
  });

  final PianoVoicing voicing;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final markedColor = isDark
        ? const Color(0xFFFF6B6B)
        : const Color(0xFFD32F2F);
    final width = (voicing.whiteKeysCount * 28.0).clamp(210.0, 420.0);

    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _PianoPainter(
          voicing: voicing,
          markedColor: markedColor,
          borderColor: isDark ? const Color(0xFF2B2D36) : const Color(0xFF333333),
        ),
      ),
    );
  }
}

class _PianoPainter extends CustomPainter {
  const _PianoPainter({
    required this.voicing,
    required this.markedColor,
    required this.borderColor,
  });

  final PianoVoicing voicing;
  final Color markedColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final whiteCount = voicing.whiteKeysCount;
    final whiteW = size.width / whiteCount;
    final whiteH = size.height;
    final blackW = whiteW * 0.60;
    final blackH = whiteH * 0.62;

    final whiteFill = Paint()..color = const Color(0xFFFDFDFD);
    final markFill = Paint()..color = markedColor;
    final blackFill = Paint()..color = const Color(0xFF181920);
    final strokePaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    // White keys
    for (var n = 0; n < voicing.totalSemitones; n++) {
      final whiteIdx = PianoVoicing.noteIndexToWhiteIndex(n);
      if (whiteIdx == null || whiteIdx >= whiteCount) continue;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(whiteIdx * whiteW, 0, whiteW, whiteH),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      );
      final marked = voicing.markedNotes.contains(n);
      canvas.drawRRect(rect, marked ? markFill : whiteFill);
      canvas.drawRRect(rect, strokePaint);
      if (marked) {
        canvas.drawCircle(
          Offset(whiteIdx * whiteW + whiteW / 2, whiteH - 14),
          4.2,
          Paint()..color = Colors.white,
        );
      }
    }

    // Black keys
    for (var n = 0; n < voicing.totalSemitones; n++) {
      final blackIdx = PianoVoicing.noteIndexToBlackIndex(n);
      if (blackIdx == null || blackIdx + 1 >= whiteCount) continue;
      final left = (blackIdx + 1) * whiteW - blackW / 2;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, 0, blackW, blackH),
        bottomLeft: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      );
      final marked = voicing.markedNotes.contains(n);
      canvas.drawRRect(rect, blackFill);
      if (marked) {
        final inner = RRect.fromRectAndCorners(
          Rect.fromLTWH(left + 1.5, 1.5, blackW - 3, blackH - 3),
          bottomLeft: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        );
        canvas.drawRRect(inner, markFill);
        canvas.drawCircle(
          Offset(left + blackW / 2, blackH - 11),
          3.4,
          Paint()..color = Colors.white,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PianoPainter oldDelegate) =>
      oldDelegate.voicing != voicing || oldDelegate.markedColor != markedColor;
}

/// Interactive card displaying a chord's vector diagram with alternate voicing
/// cycling (`1 / N`) for fretted instruments, or procedural keyboard for Piano.
class ChordDiagramViewer extends StatefulWidget {
  const ChordDiagramViewer({
    super.key,
    required this.chordName,
    required this.instrument,
    required this.sourceNotation,
    required this.diagramStyle,
    this.forceSharp = false,
  });

  final String chordName;
  final ChordsInstrument instrument;
  final ChordsNotation sourceNotation;
  final ChordDiagramStyle diagramStyle;
  final bool forceSharp;

  @override
  State<ChordDiagramViewer> createState() => _ChordDiagramViewerState();
}

class _ChordDiagramViewerState extends State<ChordDiagramViewer> {
  int _voicingIndex = 0;

  @override
  void didUpdateWidget(covariant ChordDiagramViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chordName != widget.chordName ||
        oldWidget.instrument != widget.instrument) {
      _voicingIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rawChord = widget.chordName.trim();
    final displayTitle = widget.forceSharp
        ? ChordDiagramsRepository.toDisplayChordName(
            ChordDiagramsRepository.toEnglishChordName(
              rawChord,
              sourceNotation: widget.sourceNotation,
              forceSharp: true,
            ),
            targetNotation: widget.sourceNotation,
            forceSharp: true,
          )
        : rawChord;

    if (widget.instrument == ChordsInstrument.piano) {
      final piano = PianoChordCalculator.calculate(
        rawChord,
        sourceNotation: widget.sourceNotation,
      );
      if (piano == null) {
        return _missingDiagram(theme, displayTitle);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(displayTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: PianoDiagramWidget(voicing: piano),
          ),
        ],
      );
    }

    final spec = InstrumentSpec.forInstrument(widget.instrument)!;
    final voicings = ChordDiagramsRepository.findFrettedVoicings(
      rawChord,
      instrument: widget.instrument,
      sourceNotation: widget.sourceNotation,
    );
    if (voicings.isEmpty) {
      return _missingDiagram(theme, displayTitle);
    }

    final idx = _voicingIndex.clamp(0, voicings.length - 1);
    final current = voicings[idx];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(displayTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        FretboardDiagramWidget(
          voicing: current,
          spec: spec,
          style: widget.diagramStyle,
        ),
        if (voicings.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Previous voicing',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(
                    () => _voicingIndex = (idx - 1 + voicings.length) % voicings.length,
                  ),
                ),
                Text(
                  'Voicing ${idx + 1} of ${voicings.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                IconButton(
                  tooltip: 'Next voicing',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(
                    () => _voicingIndex = (idx + 1) % voicings.length,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _missingDiagram(ThemeData theme, String chord) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.music_off_outlined,
            size: 36,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 8),
          Text(
            'No ${widget.instrument.name} diagram for "$chord"',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/enums.dart';
import 'autoscroll_controller.dart';

/// [TextWidthMeasurer] backed by Flutter's [TextPainter] so the pure-Dart
/// [LyricsPipeline] wraps and aligns chords using exact rendered glyph widths.
class FlutterTextWidthMeasurer implements TextWidthMeasurer {
  FlutterTextWidthMeasurer({
    required this.fontFamily,
    required this.fontSize,
    this.tabFontScale = 0.85,
  });

  final String fontFamily;
  final double fontSize;
  final double tabFontScale;
  final Map<(String, LyricsTextType), double> _cache = {};

  @override
  double charWidth(LyricsTextType type, String char) => stringWidth(type, char);

  @override
  double stringWidth(LyricsTextType type, String text) {
    if (text.isEmpty || fontSize <= 0) return 0;
    final key = (text, type);
    final cached = _cache[key];
    if (cached != null) return cached;

    final style = switch (type) {
      LyricsTextType.chords => TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
      ),
      LyricsTextType.comment => TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
        fontStyle: FontStyle.italic,
      ),
      LyricsTextType.tab => TextStyle(
        fontFamily: 'RobotoMono',
        fontSize: fontSize * tabFontScale,
      ),
      LyricsTextType.regularText || LyricsTextType.lineWrapper => TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
      ),
    };

    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final relWidth = painter.width / fontSize;
    _cache[key] = relWidth;
    return relWidth;
  }
}

/// Controller holding scroll & viewport state for [LyricsCanvasWidget] and
/// implementing [AutoscrollViewport] so autoscroll repaints smoothly without
/// rebuilding the widget tree.
class LyricsCanvasController extends ChangeNotifier
    implements AutoscrollViewport {
  double _scrollY = 0;
  double _scrollX = 0;
  Size _viewportSize = Size.zero;
  double _fontSize = 20;
  double _lineHeightPx = 28;
  int _totalLines = 0;
  double _contentMaxWidthPx = 0;
  double _eyeFocusLines = 0;

  double get scrollY => _scrollY;
  double get scrollX => _scrollX;
  Size get viewportSize => _viewportSize;
  double get fontSize => _fontSize;
  double get eyeFocusLines => _eyeFocusLines;

  @override
  double get scrollPx => _scrollY;

  @override
  double get viewportHeightPx => _viewportSize.height;

  @override
  double get lineHeightPx => _lineHeightPx;

  @override
  double get totalLines => _totalLines.toDouble();

  double get maxScrollY {
    final contentHeight = _totalLines * _lineHeightPx + _lineHeightPx * 2.5;
    return math.max(0.0, contentHeight - _viewportSize.height);
  }

  double get maxScrollX {
    if (_contentMaxWidthPx <= _viewportSize.width + 1.0) return 0.0;
    return math.max(0.0, _contentMaxWidthPx - _viewportSize.width);
  }

  @override
  bool get canScrollDown => _scrollY < maxScrollY - 0.5;

  @override
  double get visibleLinesAtEnd {
    if (_lineHeightPx <= 0) return 0;
    final visibleLines = _viewportSize.height / _lineHeightPx;
    return math.min(visibleLines, totalLines);
  }

  void updateLayoutMetrics({
    required Size viewportSize,
    required double fontSize,
    required double lineHeightPx,
    required int totalLines,
    required double contentMaxWidthPx,
  }) {
    _viewportSize = viewportSize;
    _fontSize = fontSize;
    _lineHeightPx = lineHeightPx;
    _totalLines = totalLines;
    _contentMaxWidthPx = contentMaxWidthPx;
    _scrollY = _scrollY.clamp(0.0, maxScrollY);
    _scrollX = _scrollX.clamp(0.0, maxScrollX);
  }

  void setEyeFocusLines(double lines) {
    if ((lines - _eyeFocusLines).abs() < 1e-4) return;
    _eyeFocusLines = lines;
    notifyListeners();
  }

  void resetScroll() {
    _scrollY = 0;
    _scrollX = 0;
    notifyListeners();
  }

  void scrollByPixels({double dy = 0, double dx = 0}) {
    final nextY = (_scrollY + dy).clamp(0.0, maxScrollY);
    final nextX = (_scrollX + dx).clamp(0.0, maxScrollX);
    if ((nextY - _scrollY).abs() < 1e-4 && (nextX - _scrollX).abs() < 1e-4) {
      return;
    }
    _scrollY = nextY;
    _scrollX = nextX;
    notifyListeners();
  }

  @override
  bool scrollByLines(double lines) {
    if (_lineHeightPx <= 0 || !canScrollDown) return false;
    final before = _scrollY;
    _scrollY = (_scrollY + lines * _lineHeightPx).clamp(0.0, maxScrollY);
    final moved = (_scrollY - before).abs() > 0.01;
    if (moved) {
      notifyListeners();
    }
    return moved && canScrollDown;
  }
}

/// Interactive `CustomPainter` canvas rendering arranged lyrics, chords,
/// comments, and non-wrapping monospace guitar tabs with pinch-to-zoom,
/// smooth scrolling, eye-focus overlay, and tap-on-chord hit testing.
class LyricsCanvasWidget extends StatefulWidget {
  const LyricsCanvasWidget({
    super.key,
    required this.controller,
    required this.rawContent,
    this.separateTabs,
    required this.sourceNotation,
    required this.targetNotation,
    required this.displayStyle,
    required this.fontFamily,
    required this.fontSize,
    required this.transposition,
    required this.forceSharps,
    this.trimWhitespaces = true,
    required this.horizontalScroll,
    required this.showEyeFocus,
    this.slideWindowLines,
    this.onFontSizeChanged,
    this.onChordTap,
    this.onCanvasTap,
    this.onCanvasDoubleTap,
    this.onManualScrollLines,
    this.onHorizontalFling,
    this.onPipelineUpdated,
  });

  final LyricsCanvasController controller;
  final String rawContent;
  final String? separateTabs;
  final ChordsNotation sourceNotation;
  final ChordsNotation targetNotation;
  final ChordsDisplayStyle displayStyle;
  final FontFamilyPreference fontFamily;
  final double fontSize;
  final int transposition;
  final bool forceSharps;
  final bool trimWhitespaces;
  final bool horizontalScroll;
  final bool showEyeFocus;
  final int? slideWindowLines;
  final ValueChanged<double>? onFontSizeChanged;
  final ValueChanged<String>? onChordTap;
  final VoidCallback? onCanvasTap;
  final VoidCallback? onCanvasDoubleTap;
  final ValueChanged<double>? onManualScrollLines;

  /// Called with `+1` (swipe left -> next) or `-1` (swipe right -> prev) when
  /// horizontal overflow is not active.
  final ValueChanged<int>? onHorizontalFling;
  final ValueChanged<ArrangedLyricsResult>? onPipelineUpdated;

  @override
  State<LyricsCanvasWidget> createState() => _LyricsCanvasWidgetState();
}

class _LyricsCanvasWidgetState extends State<LyricsCanvasWidget> {
  static const double _horizontalPadding = 2.0;
  static const double _topPadding = 2.0;

  ArrangedLyricsResult? _cachedResult;
  _ArrangeKey? _cachedKey;
  double _scaleStartFontSize = 20.0;
  Offset _lastFocalPoint = Offset.zero;
  bool _isPinching = false;

  ArrangedLyricsResult _ensureArranged(Size size) {
    final usableWidth = math.max(120.0, size.width - _horizontalPadding * 2);
    final key = _ArrangeKey(
      rawContent: widget.rawContent,
      separateTabs: widget.separateTabs,
      sourceNotation: widget.sourceNotation,
      targetNotation: widget.targetNotation,
      displayStyle: widget.displayStyle,
      fontFamily: widget.fontFamily,
      fontSize: (widget.fontSize * 10).round(),
      transposition: widget.transposition,
      forceSharps: widget.forceSharps,
      trimWhitespaces: widget.trimWhitespaces,
      horizontalScroll: widget.horizontalScroll,
      widthBucket: usableWidth.round(),
    );

    if (_cachedKey == key && _cachedResult != null) {
      return _cachedResult!;
    }

    final measurer = FlutterTextWidthMeasurer(
      fontFamily: widget.fontFamily.fontFamily,
      fontSize: widget.fontSize,
    );
    final screenWRelative = usableWidth / widget.fontSize;
    final result = const LyricsPipeline().process(
      content: widget.rawContent,
      separateTabs: widget.separateTabs,
      sourceNotation: widget.sourceNotation,
      targetNotation: widget.targetNotation,
      displayStyle: widget.displayStyle,
      screenWRelative: screenWRelative,
      measurer: measurer,
      transposition: widget.transposition,
      forceSharps: widget.forceSharps,
      trimWhitespaces: widget.trimWhitespaces,
      horizontalScroll: widget.horizontalScroll,
    );

    _cachedKey = key;
    _cachedResult = result;

    // Notify parent post-frame so unique chords / detected key stay synced.
    if (widget.onPipelineUpdated != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPipelineUpdated?.call(result);
      });
    }
    return result;
  }

  String? _hitTestChord(Offset localPosition, LyricsModel arranged) {
    final lineHeight = widget.controller.lineHeightPx;
    if (lineHeight <= 0) return null;

    final docY = localPosition.dy + widget.controller.scrollY - _topPadding;
    final lineIdx = (docY / lineHeight).floor();
    if (lineIdx < 0 || lineIdx >= arranged.lines.length) return null;

    final line = arranged.lines[lineIdx];
    final tapDocX =
        localPosition.dx + widget.controller.scrollX - _horizontalPadding;
    const hitSlackPx = 8.0;

    for (final frag in line.fragments) {
      if (frag.type != LyricsTextType.chords) continue;
      final startX = frag.x * widget.fontSize;
      final endX = (frag.x + frag.width) * widget.fontSize;
      if (tapDocX >= startX - hitSlackPx && tapDocX <= endX + hitSlackPx) {
        return _extractTappedChordToken(
          frag.text,
          tapDocX - startX,
          math.max(1.0, endX - startX),
        );
      }
    }
    return null;
  }

  String? _extractTappedChordToken(
    String fragmentText,
    double localX,
    double totalWidth,
  ) {
    final trimmed = fragmentText.trim();
    if (trimmed.isEmpty) return null;
    final tokens = trimmed
        .split(RegExp(r'\s+'))
        .map((t) => t.replaceAll(RegExp(r'^[(\[]+|[)\],.;:]+$'), ''))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (tokens.isEmpty) return null;
    if (tokens.length == 1) return tokens.first;

    final ratio = (localX / totalWidth).clamp(0.0, 0.999);
    final idx = (ratio * tokens.length).floor().clamp(0, tokens.length - 1);
    return tokens[idx];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = isDark
        ? (theme.scaffoldBackgroundColor == Colors.black
              ? Colors.black
              : const Color(0xFF141518))
        : theme.scaffoldBackgroundColor;
    final textColor = isDark ? const Color(0xFFF5F6FA) : const Color(0xFF15171C);
    final chordColor = isDark
        ? const Color(0xFFFF6B6B)
        : const Color(0xFFD32F2F);
    final commentColor = theme.colorScheme.onSurfaceVariant;
    final tabBgColor = isDark
        ? const Color(0xFF141820)
        : const Color(0xFFEBEFF5);
    final scrollColor = isDark
        ? const Color(0x669AA3B5)
        : const Color(0x664A5568);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final result = _ensureArranged(size);
        final arranged = result.arranged;
        final lineHeight = widget.fontSize * 1.38;

        // Only allow horizontal scrolling when explicitly enabled in settings
        // or when a non-wrapping guitar tab line exceeds the viewport width.
        var maxScrollableLineW = 0.0;
        for (final line in arranged.lines) {
          if (widget.horizontalScroll || line.isTab) {
            final wPx = line.maxRightX * widget.fontSize;
            if (wPx > maxScrollableLineW) maxScrollableLineW = wPx;
          }
        }
        final contentMaxWidthPx = maxScrollableLineW > 0
            ? maxScrollableLineW + _horizontalPadding * 2
            : 0.0;

        widget.controller.updateLayoutMetrics(
          viewportSize: size,
          fontSize: widget.fontSize,
          lineHeightPx: lineHeight,
          totalLines: arranged.lines.length,
          contentMaxWidthPx: contentMaxWidthPx,
        );

        final maxFontSize = math.max(
          24.0,
          math.min(48.0, size.shortestSide / 5.0),
        );

        return Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              final dy = event.scrollDelta.dy;
              final dx = event.scrollDelta.dx;
              widget.controller.scrollByPixels(dy: dy, dx: dx);
              if (dy != 0 && lineHeight > 0) {
                widget.onManualScrollLines?.call(dy / lineHeight);
              }
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final tappedChord = _hitTestChord(
                details.localPosition,
                arranged,
              );
              if (tappedChord != null && widget.onChordTap != null) {
                widget.onChordTap!(tappedChord);
                return;
              }
              widget.onCanvasTap?.call();
            },
            onDoubleTap: widget.onCanvasDoubleTap,
            onScaleStart: (details) {
              _scaleStartFontSize = widget.fontSize;
              _lastFocalPoint = details.localFocalPoint;
              _isPinching = details.pointerCount >= 2;
            },
            onScaleUpdate: (details) {
              if (details.pointerCount >= 2 ||
                  (_isPinching && (details.scale - 1.0).abs() > 0.01)) {
                _isPinching = true;
                final nextSize = (_scaleStartFontSize * details.scale).clamp(
                  10.0,
                  maxFontSize,
                );
                if ((nextSize - widget.fontSize).abs() >= 0.4) {
                  widget.onFontSizeChanged?.call(nextSize);
                }
                return;
              }

              final delta = details.localFocalPoint - _lastFocalPoint;
              _lastFocalPoint = details.localFocalPoint;
              final scrollDy = -delta.dy;
              final scrollDx = widget.controller.maxScrollX > 0 ? -delta.dx : 0.0;
              widget.controller.scrollByPixels(dy: scrollDy, dx: scrollDx);
              if (scrollDy.abs() > 0.5 && lineHeight > 0) {
                widget.onManualScrollLines?.call(scrollDy / lineHeight);
              }
            },
            onScaleEnd: (details) {
              if (!_isPinching &&
                  widget.controller.maxScrollX <= 1.0 &&
                  widget.onHorizontalFling != null) {
                final vx = details.velocity.pixelsPerSecond.dx;
                final vy = details.velocity.pixelsPerSecond.dy;
                if (vx.abs() > 550 && vx.abs() > vy.abs() * 1.8) {
                  widget.onHorizontalFling!(vx < 0 ? 1 : -1);
                }
              }
              _isPinching = false;
            },
            child: ClipRect(
              child: CustomPaint(
                size: size,
                painter: _LyricsCustomPainter(
                  controller: widget.controller,
                  arranged: arranged,
                  fontFamily: widget.fontFamily.fontFamily,
                  fontSize: widget.fontSize,
                  lineHeight: lineHeight,
                  horizontalPadding: _horizontalPadding,
                  topPadding: _topPadding,
                  bgColor: bgColor,
                  textColor: textColor,
                  chordColor: chordColor,
                  commentColor: commentColor,
                  tabBgColor: tabBgColor,
                  scrollColor: scrollColor,
                  showEyeFocus: widget.showEyeFocus,
                  slideWindowLines: widget.slideWindowLines,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LyricsCustomPainter extends CustomPainter {
  _LyricsCustomPainter({
    required this.controller,
    required this.arranged,
    required this.fontFamily,
    required this.fontSize,
    required this.lineHeight,
    required this.horizontalPadding,
    required this.topPadding,
    required this.bgColor,
    required this.textColor,
    required this.chordColor,
    required this.commentColor,
    required this.tabBgColor,
    required this.scrollColor,
    required this.showEyeFocus,
    this.slideWindowLines,
  }) : super(repaint: controller);

  final LyricsCanvasController controller;
  final LyricsModel arranged;
  final String fontFamily;
  final double fontSize;
  final double lineHeight;
  final double horizontalPadding;
  final double topPadding;
  final Color bgColor;
  final Color textColor;
  final Color chordColor;
  final Color commentColor;
  final Color tabBgColor;
  final Color scrollColor;
  final bool showEyeFocus;
  final int? slideWindowLines;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    final scrollY = controller.scrollY;
    final scrollX = controller.scrollX;

    // 0. Presenter Slides focus window highlight (1 / 2 / 4 / 8 lines)
    if (slideWindowLines != null && slideWindowLines! > 0) {
      final startIdx = math.max(0, (scrollY / lineHeight).round());
      final boxTop = topPadding + startIdx * lineHeight - scrollY - 2;
      final boxHeight = slideWindowLines! * lineHeight + 4;
      final slideRect = Rect.fromLTWH(4, boxTop, size.width - 8, boxHeight);
      canvas.drawRRect(
        RRect.fromRectAndRadius(slideRect, const Radius.circular(8)),
        Paint()..color = const Color(0x1E3A82C5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(slideRect, const Radius.circular(8)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0x883A82C5),
      );
    }

    // 1. Eye-focus zone gradient on right edge (during autoscroll)
    if (showEyeFocus && controller.eyeFocusLines > 0) {
      final topY =
          topPadding + (controller.eyeFocusLines - 1.0) * lineHeight - scrollY;
      final bottomY = topY + 2.0 * lineHeight;
      final rect = Rect.fromLTRB(size.width - 28, topY, size.width, bottomY);
      final paint = Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x003A82C5), Color(0xCC3A82C5)],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
    }

    // 2. Visible lyrics lines
    final normalStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      color: textColor,
      height: 1.0,
    );
    final chordStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontWeight: FontWeight.bold,
      color: chordColor,
      height: 1.0,
    );
    final commentStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontStyle: FontStyle.italic,
      color: commentColor,
      height: 1.0,
    );
    final tabStyle = TextStyle(
      fontFamily: 'RobotoMono',
      fontSize: fontSize * 0.85,
      color: textColor,
      height: 1.0,
    );
    final wrapStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize * 0.85,
      color: commentColor,
      height: 1.0,
    );

    final firstVisible = math.max(
      0,
      ((scrollY - topPadding) / lineHeight).floor() - 1,
    );
    final lastVisible = math.min(
      arranged.lines.length - 1,
      ((scrollY + size.height - topPadding) / lineHeight).ceil() + 1,
    );

    for (var i = firstVisible; i <= lastVisible; i++) {
      final line = arranged.lines[i];
      final y = topPadding + i * lineHeight - scrollY;

      if (line.isTab) {
        canvas.drawRect(
          Rect.fromLTWH(0, y - 1, size.width, lineHeight),
          Paint()..color = tabBgColor,
        );
      }

      for (final frag in line.fragments) {
        if (frag.type == LyricsTextType.lineWrapper) {
          final tp = TextPainter(
            text: TextSpan(text: frag.text, style: wrapStyle),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          tp.paint(
            canvas,
            Offset(size.width - tp.width - 2, y + (lineHeight - tp.height) / 2),
          );
          continue;
        }

        final style = switch (frag.type) {
          LyricsTextType.chords => chordStyle,
          LyricsTextType.comment => commentStyle,
          LyricsTextType.tab => tabStyle,
          LyricsTextType.regularText || LyricsTextType.lineWrapper => normalStyle,
        };

        final x = horizontalPadding + frag.x * fontSize - scrollX;
        final tp = TextPainter(
          text: TextSpan(text: frag.text, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        tp.paint(canvas, Offset(x, y + (lineHeight - tp.height) / 2));
      }
    }

    // 3. Sleek scrollbars
    const barThickness = 4.0;
    final barPaint = Paint()..color = scrollColor;
    final maxScrollY = controller.maxScrollY;
    if (maxScrollY > 0) {
      final range = maxScrollY + size.height;
      final topFrac = scrollY / range;
      final botFrac = (scrollY + size.height) / range;
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          size.width - barThickness - 2,
          topFrac * size.height,
          size.width - 2,
          math.max(topFrac * size.height + 24, botFrac * size.height),
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(barRect, barPaint);
    }

    final maxScrollX = controller.maxScrollX;
    if (maxScrollX > 0) {
      final rangeX = maxScrollX + size.width;
      final leftFrac = scrollX / rangeX;
      final rightFrac = (scrollX + size.width) / rangeX;
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          leftFrac * size.width,
          size.height - barThickness - 2,
          math.max(leftFrac * size.width + 24, rightFrac * size.width),
          size.height - 2,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(barRect, barPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LyricsCustomPainter oldDelegate) =>
      oldDelegate.arranged != arranged ||
      oldDelegate.fontFamily != fontFamily ||
      oldDelegate.fontSize != fontSize ||
      oldDelegate.bgColor != bgColor ||
      oldDelegate.textColor != textColor ||
      oldDelegate.slideWindowLines != slideWindowLines ||
      oldDelegate.chordColor != chordColor ||
      oldDelegate.showEyeFocus != showEyeFocus;
}

class _ArrangeKey {
  const _ArrangeKey({
    required this.rawContent,
    required this.separateTabs,
    required this.sourceNotation,
    required this.targetNotation,
    required this.displayStyle,
    required this.fontFamily,
    required this.fontSize,
    required this.transposition,
    required this.forceSharps,
    required this.trimWhitespaces,
    required this.horizontalScroll,
    required this.widthBucket,
  });

  final String rawContent;
  final String? separateTabs;
  final ChordsNotation sourceNotation;
  final ChordsNotation targetNotation;
  final ChordsDisplayStyle displayStyle;
  final FontFamilyPreference fontFamily;
  final int fontSize;
  final int transposition;
  final bool forceSharps;
  final bool trimWhitespaces;
  final bool horizontalScroll;
  final int widthBucket;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ArrangeKey &&
          rawContent == other.rawContent &&
          separateTabs == other.separateTabs &&
          sourceNotation == other.sourceNotation &&
          targetNotation == other.targetNotation &&
          displayStyle == other.displayStyle &&
          fontFamily == other.fontFamily &&
          fontSize == other.fontSize &&
          transposition == other.transposition &&
          forceSharps == other.forceSharps &&
          trimWhitespaces == other.trimWhitespaces &&
          horizontalScroll == other.horizontalScroll &&
          widthBucket == other.widthBucket;

  @override
  int get hashCode => Object.hash(
    rawContent,
    separateTabs,
    sourceNotation,
    targetNotation,
    displayStyle,
    fontFamily,
    fontSize,
    transposition,
    forceSharps,
    trimWhitespaces,
    horizontalScroll,
    widthBucket,
  );
}

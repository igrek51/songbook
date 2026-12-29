import 'dart:async';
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
    painter.dispose();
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
  bool _eyeFocusVisible = false;
  int? _slideWindowLines;

  double get scrollY => _scrollY;
  double get scrollX => _scrollX;
  Size get viewportSize => _viewportSize;
  double get fontSize => _fontSize;
  double get eyeFocusLines => _eyeFocusLines;
  bool get eyeFocusVisible => _eyeFocusVisible;
  int? get slideWindowLines => _slideWindowLines;

  /// Vertical offset where line 0 starts. In presenter Slide modes
  /// (`1 / 2 / 4 / 8` lines), line 0 starts at the vertical center of the
  /// viewport so the focus window stays centered with overscroll above/below.
  double get contentTopPaddingPx {
    final n = _slideWindowLines;
    if (n != null && n > 0 && _viewportSize.height > 0 && _lineHeightPx > 0) {
      final windowHeight = n * _lineHeightPx;
      return math.max(2.0, (_viewportSize.height - windowHeight) / 2.0);
    }
    return 2.0;
  }

  /// Fixed (unsnapped) Y position of the horizontal catch indicator inside the
  /// first line of the presenter's centered slide focus zone.
  double get slideFocusIndicatorY => contentTopPaddingPx + _lineHeightPx * 0.5;

  /// First line index currently caught by [slideFocusIndicatorY].
  int focusedSlideStartLineIndex(int totalLines) {
    if (totalLines <= 1 || _lineHeightPx <= 0) return 0;
    return (_scrollY / _lineHeightPx).round().clamp(0, totalLines - 1);
  }

  /// Top Y screen coordinate of the snapped slide focus box hugging the caught
  /// lines' actual rendered coordinates.
  double snappedSlideBoxTop(int totalLines) {
    final startIdx = focusedSlideStartLineIndex(totalLines);
    return contentTopPaddingPx + startIdx * _lineHeightPx - _scrollY;
  }

  @override
  double get scrollPx => _scrollY;

  @override
  double get viewportHeightPx => _viewportSize.height;

  @override
  double get lineHeightPx => _lineHeightPx;

  @override
  double get totalLines => _totalLines.toDouble();

  double get maxScrollY {
    final n = _slideWindowLines;
    if (n != null && n > 0) {
      if (_totalLines <= 1) return 0.0;
      return math.max(0.0, (_totalLines - 1) * _lineHeightPx);
    }
    final contentHeight = _totalLines * _lineHeightPx + _lineHeightPx * 2.5;
    return math.max(0.0, contentHeight - _viewportSize.height);
  }

  double get maxScrollX {
    if (_contentMaxWidthPx <= _viewportSize.width + 1.0) return 0.0;
    return math.max(0.0, _contentMaxWidthPx - _viewportSize.width);
  }

  /// Maximum rubber-band overscroll distance matching v1 (`6 * lineHeight`).
  double get maxOverscrollY => math.max(96.0, _lineHeightPx * 6.0);

  double get maxOverscrollX => math.min(120.0, _viewportSize.width * 0.25);

  bool get isOverscrolledY => _scrollY < -0.5 || _scrollY > maxScrollY + 0.5;

  bool get isOverscrolledX => _scrollX < -0.5 || _scrollX > maxScrollX + 0.5;

  VoidCallback? _onCancelAnimations;
  void Function(double targetY, Duration? duration)? _onAnimateScrollY;

  void _attachAnimationCanceller(VoidCallback? callback) {
    _onCancelAnimations = callback;
  }

  void _attachScrollAnimator(
    void Function(double targetY, Duration? duration)? callback,
  ) {
    _onAnimateScrollY = callback;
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
    int? slideWindowLines,
    bool clampScroll = true,
  }) {
    _viewportSize = viewportSize;
    _fontSize = fontSize;
    _lineHeightPx = lineHeightPx;
    _totalLines = totalLines;
    _contentMaxWidthPx = contentMaxWidthPx;
    _slideWindowLines = slideWindowLines;
    if (clampScroll) {
      _scrollY = _scrollY.clamp(0.0, maxScrollY);
      _scrollX = _scrollX.clamp(0.0, maxScrollX);
    } else if (maxScrollX <= 0.0) {
      _scrollX = 0.0;
    }
  }

  void clampScrollBounds({bool vertical = true, bool horizontal = true}) {
    if (vertical) {
      _scrollY = _scrollY.clamp(0.0, maxScrollY);
    }
    if (horizontal) {
      _scrollX = _scrollX.clamp(0.0, maxScrollX);
    }
  }

  void setEyeFocusLines(double lines, {bool? visible}) {
    final nextVisible = visible ?? (lines > 0);
    if ((lines - _eyeFocusLines).abs() < 1e-4 &&
        nextVisible == _eyeFocusVisible) {
      return;
    }
    _eyeFocusLines = lines;
    _eyeFocusVisible = nextVisible;
    notifyListeners();
  }

  void resetScroll() {
    _onCancelAnimations?.call();
    _scrollY = 0;
    _scrollX = 0;
    notifyListeners();
  }

  /// Clamped scroll update for mouse wheel, keyboard, and programmatic jumps.
  void scrollByPixels({double dy = 0, double dx = 0}) {
    _onCancelAnimations?.call();
    final nextY = (_scrollY + dy).clamp(0.0, maxScrollY);
    final nextX = (_scrollX + dx).clamp(0.0, maxScrollX);
    if ((nextY - _scrollY).abs() < 1e-4 && (nextX - _scrollX).abs() < 1e-4) {
      return;
    }
    _scrollY = nextY;
    _scrollX = nextX;
    notifyListeners();
  }

  /// Smoothly scrolls vertically to [targetY] (clamped to `[0, maxScrollY]`)
  /// without triggering manual-scroll callbacks (so SongCast spectators keep
  /// following instead of pausing). Falls back to an immediate clamped jump
  /// when no canvas widget is attached.
  void animateScrollToY(double targetY, {Duration? duration}) {
    final clamped = targetY.clamp(0.0, maxScrollY);
    if ((clamped - _scrollY).abs() < 0.5) return;
    final animator = _onAnimateScrollY;
    if (animator != null && (duration == null || duration > Duration.zero)) {
      animator(clamped, duration);
    } else {
      scrollByPixels(dy: clamped - _scrollY);
    }
  }

  /// Interactive touch drag with progressive rubber-band overscroll resistance
  /// past the top/bottom (and horizontal edges when horizontal scroll is active).
  void applyDragDelta({double dy = 0, double dx = 0}) {
    var nextY = _scrollY;
    if (dy != 0) {
      nextY = _applyRubberBandDelta(
        current: _scrollY,
        delta: dy,
        minExtent: 0.0,
        maxExtent: maxScrollY,
        maxOverscroll: maxOverscrollY,
      );
    }

    var nextX = _scrollX;
    if (maxScrollX <= 0.0) {
      nextX = 0.0;
    } else if (dx != 0) {
      nextX = _applyRubberBandDelta(
        current: _scrollX,
        delta: dx,
        minExtent: 0.0,
        maxExtent: maxScrollX,
        maxOverscroll: maxOverscrollX,
      );
    }

    if ((nextY - _scrollY).abs() < 1e-4 && (nextX - _scrollX).abs() < 1e-4) {
      return;
    }
    _scrollY = nextY;
    _scrollX = nextX;
    notifyListeners();
  }

  /// Sets scroll position from ballistic fling / spring bounce-back simulations.
  void setScrollFromSimulation({double? y, double? x}) {
    final nextY = y != null
        ? y.clamp(-maxOverscrollY, maxScrollY + maxOverscrollY)
        : _scrollY;
    final nextX = x != null
        ? (maxScrollX <= 0.0
              ? 0.0
              : x.clamp(-maxOverscrollX, maxScrollX + maxOverscrollX))
        : _scrollX;
    if ((nextY - _scrollY).abs() < 1e-4 && (nextX - _scrollX).abs() < 1e-4) {
      return;
    }
    _scrollY = nextY;
    _scrollX = nextX;
    notifyListeners();
  }

  static double _applyRubberBandDelta({
    required double current,
    required double delta,
    required double minExtent,
    required double maxExtent,
    required double maxOverscroll,
  }) {
    if (maxOverscroll <= 0) {
      return (current + delta).clamp(minExtent, maxExtent);
    }
    if (current < minExtent && delta < 0) {
      final exceeds = minExtent - current;
      final resistance = (1.0 - exceeds / maxOverscroll).clamp(0.0, 1.0);
      return (current + delta * resistance).clamp(
        minExtent - maxOverscroll,
        maxExtent + maxOverscroll,
      );
    }
    if (current > maxExtent && delta > 0) {
      final exceeds = current - maxExtent;
      final resistance = (1.0 - exceeds / maxOverscroll).clamp(0.0, 1.0);
      return (current + delta * resistance).clamp(
        minExtent - maxOverscroll,
        maxExtent + maxOverscroll,
      );
    }
    final raw = current + delta;
    if (raw < minExtent && delta < 0) {
      final over = minExtent - raw;
      return minExtent - math.min(maxOverscroll, over * 0.55);
    }
    if (raw > maxExtent && delta > 0) {
      final over = raw - maxExtent;
      return maxExtent + math.min(maxOverscroll, over * 0.55);
    }
    return raw;
  }

  @override
  bool scrollByLines(double lines) {
    if (_lineHeightPx <= 0 || !canScrollDown) return false;
    final before = _scrollY;
    _scrollY = (_scrollY + lines * _lineHeightPx).clamp(0.0, maxScrollY);
    if ((_scrollY - before).abs() > 1e-6) {
      notifyListeners();
    }
    return canScrollDown;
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
    this.officialKey,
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
    this.onOverscrollUpLines,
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
  final int? officialKey;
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
  /// Emits negative line deltas when the user actively scrolls/drags up past
  /// the top edge (`scrollY <= 0`), e.g. to start or extend autoscroll wait.
  final ValueChanged<double>? onOverscrollUpLines;
  final ValueChanged<ArrangedLyricsResult>? onPipelineUpdated;

  /// Sanitizes a tapped chord token by stripping trailing punctuation and
  /// matched enclosing outer parentheses while preserving interior suffix
  /// parentheses such as `Cm7(b5)` or `C7(b5,b9)`.
  static String sanitizeTappedChordToken(String raw) {
    var s = raw.trim();
    s = s.replaceAll(RegExp(r'[,.;:]+$'), '');
    s = s.replaceAll(RegExp(r'^\[+|\]+$'), '');
    while (_hasMatchingOuterParens(s)) {
      s = s.substring(1, s.length - 1).trim();
    }
    while (s.startsWith('(') && _parenBalance(s) > 0) {
      s = s.substring(1);
    }
    while (s.endsWith(')') && _parenBalance(s) < 0) {
      s = s.substring(0, s.length - 1);
    }
    return s.trim();
  }

  /// Splits a rendered chord fragment (e.g. `Em Am-Em-Am` or `Em(-Am)`) into
  /// individual tappable chord tokens with their exact `[start, end)` character
  /// offsets using [ChordParser], while keeping valid chords that legitimately
  /// contain dashes or parentheses (such as `C-5`, `Cm7(b5)`, `C7(b5,b9)`, or
  /// `Em/G`) intact.
  static List<({String token, int start, int end})> extractChordTokenSpans(
    String fragmentText, {
    required ChordsNotation notation,
  }) {
    if (fragmentText.trim().isEmpty) return const [];

    List<({String token, int start, int end})> parseWith(ChordsNotation n) {
      final fragments = ChordParser(n).parseChordFragments(
        fragmentText,
        <String>{},
      );
      final spans = <({String token, int start, int end})>[];
      var cursor = 0;
      for (final cf in fragments) {
        final end = cursor + cf.text.length;
        if (cf.type == ChordFragmentType.singleChord ||
            cf.type == ChordFragmentType.compoundChord) {
          spans.add((token: cf.text, start: cursor, end: end));
        }
        cursor = end;
      }
      return spans;
    }

    final primary = parseWith(notation);
    if (primary.isNotEmpty) return primary;

    if (notation != ChordsNotation.english) {
      final englishFallback = parseWith(ChordsNotation.english);
      if (englishFallback.isNotEmpty) return englishFallback;
    }

    final fallback = <({String token, int start, int end})>[];
    for (final match in RegExp(r'[^\s,/()\-]+').allMatches(fragmentText)) {
      final cleaned = sanitizeTappedChordToken(match.group(0)!);
      if (cleaned.isEmpty) continue;
      fallback.add((token: cleaned, start: match.start, end: match.end));
    }
    return fallback;
  }

  static bool _hasMatchingOuterParens(String s) {
    if (s.length < 2 || !s.startsWith('(') || !s.endsWith(')')) return false;
    var depth = 0;
    for (var i = 0; i < s.length; i++) {
      if (s[i] == '(') {
        depth++;
      } else if (s[i] == ')') {
        depth--;
        if (depth == 0 && i < s.length - 1) return false;
        if (depth < 0) return false;
      }
    }
    return depth == 0;
  }

  static int _parenBalance(String s) {
    var balance = 0;
    for (var i = 0; i < s.length; i++) {
      if (s[i] == '(') {
        balance++;
      } else if (s[i] == ')') {
        balance--;
      }
    }
    return balance;
  }

  @override
  State<LyricsCanvasWidget> createState() => _LyricsCanvasWidgetState();
}

class _LyricsCanvasWidgetState extends State<LyricsCanvasWidget>
    with TickerProviderStateMixin {
  static const double _horizontalPadding = 2.0;
  static const double _minFlingVelocity = 45.0;
  static const Duration _postPinchCooldown = Duration(milliseconds: 180);
  static final SpringDescription _bounceSpring =
      SpringDescription.withDampingRatio(
        mass: 0.5,
        stiffness: 180.0,
        ratio: 1.02,
      );

  late final AnimationController _verticalScrollAnim;
  late final AnimationController _horizontalScrollAnim;
  late final AnimationController _programmaticScrollAnim;
  double _programmaticFromY = 0.0;
  double _programmaticToY = 0.0;

  ArrangedLyricsResult? _cachedResult;
  FlutterTextWidthMeasurer? _cachedMeasurer;
  _ArrangeKey? _cachedKey;
  double _scaleStartFontSize = 20.0;
  Offset _lastFocalPoint = Offset.zero;
  bool _isPinching = false;
  bool _isDragging = false;
  bool _caughtFlingOnDown = false;
  bool _isHoveringChord = false;
  Rect? _tappedChordDocRect;
  Timer? _tapHighlightTimer;
  DateTime? _pinchEndedAt;
  double _verticalAnimTrailingExtent = 0.0;
  double _horizontalAnimTrailingExtent = 0.0;

  bool get _inPostPinchCooldown =>
      _pinchEndedAt != null &&
      DateTime.now().difference(_pinchEndedAt!) < _postPinchCooldown;

  bool get _isInteractingOrAnimating =>
      _isDragging ||
      _verticalScrollAnim.isAnimating ||
      _horizontalScrollAnim.isAnimating;

  @override
  void initState() {
    super.initState();
    _verticalScrollAnim = AnimationController.unbounded(vsync: this)
      ..addListener(_onVerticalAnimTick);
    _horizontalScrollAnim = AnimationController.unbounded(vsync: this)
      ..addListener(_onHorizontalAnimTick);
    _programmaticScrollAnim = AnimationController(vsync: this)
      ..addListener(_onProgrammaticScrollTick);
    widget.controller._attachAnimationCanceller(_stopScrollAnimations);
    widget.controller._attachScrollAnimator(_startProgrammaticScrollToY);
  }

  @override
  void didUpdateWidget(covariant LyricsCanvasWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._attachAnimationCanceller(null);
      oldWidget.controller._attachScrollAnimator(null);
      widget.controller._attachAnimationCanceller(_stopScrollAnimations);
      widget.controller._attachScrollAnimator(_startProgrammaticScrollToY);
    }
    if (oldWidget.rawContent != widget.rawContent ||
        oldWidget.separateTabs != widget.separateTabs) {
      _stopScrollAnimations();
    }
  }

  @override
  void dispose() {
    _tapHighlightTimer?.cancel();
    widget.controller._attachAnimationCanceller(null);
    widget.controller._attachScrollAnimator(null);
    _verticalScrollAnim.dispose();
    _horizontalScrollAnim.dispose();
    _programmaticScrollAnim.dispose();
    super.dispose();
  }

  bool _stopScrollAnimations() {
    var stoppedMoving = false;
    if (_verticalScrollAnim.isAnimating) {
      if (_verticalScrollAnim.velocity.abs() > 80.0) {
        stoppedMoving = true;
      }
      _verticalScrollAnim.stop();
    }
    if (_horizontalScrollAnim.isAnimating) {
      if (_horizontalScrollAnim.velocity.abs() > 80.0) {
        stoppedMoving = true;
      }
      _horizontalScrollAnim.stop();
    }
    if (_programmaticScrollAnim.isAnimating) {
      _programmaticScrollAnim.stop();
    }
    return stoppedMoving;
  }

  void _startProgrammaticScrollToY(double targetY, Duration? duration) {
    final ctrl = widget.controller;
    final clampedTarget = targetY.clamp(0.0, ctrl.maxScrollY);
    final startY = ctrl.scrollY.clamp(0.0, ctrl.maxScrollY);
    final deltaPx = (clampedTarget - startY).abs();
    if (deltaPx < 0.5) return;
    _stopScrollAnimations();
    _programmaticFromY = startY;
    _programmaticToY = clampedTarget;
    final effectiveDuration =
        duration ??
        Duration(
          milliseconds: (deltaPx / 1500.0 * 300.0).round().clamp(240, 450),
        );
    _programmaticScrollAnim
      ..duration = effectiveDuration
      ..value = 0.0;
    unawaited(_programmaticScrollAnim.forward());
  }

  void _onProgrammaticScrollTick() {
    final ctrl = widget.controller;
    final t = Curves.easeOutCubic.transform(_programmaticScrollAnim.value);
    final nextY = (_programmaticFromY + (_programmaticToY - _programmaticFromY) * t)
        .clamp(0.0, ctrl.maxScrollY);
    ctrl.setScrollFromSimulation(y: nextY);
  }

  void _onVerticalAnimTick() {
    final ctrl = widget.controller;
    final beforeY = ctrl.scrollY.clamp(0.0, ctrl.maxScrollY);
    final nextY = _verticalScrollAnim.value;
    ctrl.setScrollFromSimulation(y: nextY);
    final afterY = ctrl.scrollY.clamp(0.0, ctrl.maxScrollY);
    final deltaY = afterY - beforeY;
    final lineHeight = ctrl.lineHeightPx;
    if (deltaY.abs() > 0.5 && lineHeight > 0) {
      widget.onManualScrollLines?.call(deltaY / lineHeight);
    }
  }

  void _onHorizontalAnimTick() {
    widget.controller.setScrollFromSimulation(x: _horizontalScrollAnim.value);
  }

  void _settleOverscrollIfIdle() {
    final ctrl = widget.controller;
    if (!_isDragging &&
        !_isPinching &&
        !_verticalScrollAnim.isAnimating &&
        !_horizontalScrollAnim.isAnimating &&
        (ctrl.isOverscrolledY || ctrl.isOverscrolledX)) {
      _startBallisticOrBounce(scrollVelocityY: 0, scrollVelocityX: 0);
    }
  }

  void _startBallisticOrBounce({
    required double scrollVelocityY,
    required double scrollVelocityX,
  }) {
    final ctrl = widget.controller;
    final needVertical =
        ctrl.isOverscrolledY ||
        (scrollVelocityY.abs() >= _minFlingVelocity && ctrl.maxScrollY > 0);
    if (needVertical) {
      // If user flung while already overscrolled in the same direction, let
      // the spring pull smoothly back without launching far off-screen.
      var effectiveVy = scrollVelocityY;
      if ((ctrl.scrollY < 0 && effectiveVy < 0) ||
          (ctrl.scrollY > ctrl.maxScrollY && effectiveVy > 0)) {
        effectiveVy *= 0.25;
      }
      _verticalAnimTrailingExtent = ctrl.maxScrollY;
      final sim = BouncingScrollSimulation(
        position: ctrl.scrollY,
        velocity: effectiveVy,
        leadingExtent: 0.0,
        trailingExtent: ctrl.maxScrollY,
        spring: _bounceSpring,
      );
      unawaited(_verticalScrollAnim.animateWith(sim));
    } else if (ctrl.scrollY < 0 || ctrl.scrollY > ctrl.maxScrollY) {
      ctrl.scrollByPixels();
    }

    final needHorizontal =
        ctrl.maxScrollX > 0 &&
        (ctrl.isOverscrolledX || scrollVelocityX.abs() >= _minFlingVelocity);
    if (needHorizontal) {
      var effectiveVx = scrollVelocityX;
      if ((ctrl.scrollX < 0 && effectiveVx < 0) ||
          (ctrl.scrollX > ctrl.maxScrollX && effectiveVx > 0)) {
        effectiveVx *= 0.25;
      }
      _horizontalAnimTrailingExtent = ctrl.maxScrollX;
      final simX = BouncingScrollSimulation(
        position: ctrl.scrollX,
        velocity: effectiveVx,
        leadingExtent: 0.0,
        trailingExtent: ctrl.maxScrollX,
        spring: _bounceSpring,
      );
      unawaited(_horizontalScrollAnim.animateWith(simX));
    }
  }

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
      officialKey: widget.officialKey,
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
      officialKey: widget.officialKey,
      forceSharps: widget.forceSharps,
      trimWhitespaces: widget.trimWhitespaces,
      horizontalScroll: widget.horizontalScroll,
    );

    _cachedKey = key;
    _cachedResult = result;
    _cachedMeasurer = measurer;

    // Notify parent post-frame so unique chords / detected key stay synced.
    if (widget.onPipelineUpdated != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPipelineUpdated?.call(result);
      });
    }
    return result;
  }

  ({String token, Rect docRect})? _hitTestChordHit(
    Offset localPosition,
    LyricsModel arranged,
  ) {
    final lineHeight = widget.controller.lineHeightPx;
    if (lineHeight <= 0) return null;

    final topPadding = widget.controller.contentTopPaddingPx;
    final docY = localPosition.dy + widget.controller.scrollY - topPadding;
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
        final tokenHit = _extractTappedChordTokenWithSpan(
          frag.text,
          tapDocX - startX,
        );
        if (tokenHit == null) return null;
        final rectTop = topPadding + lineIdx * lineHeight;
        final rectLeft = _horizontalPadding + startX + tokenHit.spanStartPx;
        final rectRight = _horizontalPadding + startX + tokenHit.spanEndPx;
        return (
          token: tokenHit.token,
          docRect: Rect.fromLTRB(
            rectLeft - 4,
            rectTop + 1,
            rectRight + 4,
            rectTop + lineHeight - 1,
          ),
        );
      }
    }
    return null;
  }

  String? _hitTestChord(Offset localPosition, LyricsModel arranged) =>
      _hitTestChordHit(localPosition, arranged)?.token;

  ({String token, double spanStartPx, double spanEndPx})?
  _extractTappedChordTokenWithSpan(
    String fragmentText,
    double localX,
  ) {
    final tokenSpans = LyricsCanvasWidget.extractChordTokenSpans(
      fragmentText,
      notation: widget.targetNotation,
    );
    if (tokenSpans.isEmpty) return null;
    final measurer =
        _cachedMeasurer ??
        FlutterTextWidthMeasurer(
          fontFamily: widget.fontFamily.fontFamily,
          fontSize: widget.fontSize,
        );
    ({String token, double spanStartPx, double spanEndPx})? bestHit;
    var bestDistance = double.infinity;

    for (final span in tokenSpans) {
      final spanStartPx =
          measurer.stringWidth(
            LyricsTextType.chords,
            fragmentText.substring(0, span.start),
          ) *
          widget.fontSize;
      final spanEndPx =
          measurer.stringWidth(
            LyricsTextType.chords,
            fragmentText.substring(0, span.end),
          ) *
          widget.fontSize;

      if (localX >= spanStartPx && localX <= spanEndPx) {
        return (
          token: span.token,
          spanStartPx: spanStartPx,
          spanEndPx: spanEndPx,
        );
      }
      final dist = localX < spanStartPx
          ? spanStartPx - localX
          : localX - spanEndPx;
      if (dist < bestDistance) {
        bestDistance = dist;
        bestHit = (
          token: span.token,
          spanStartPx: spanStartPx,
          spanEndPx: spanEndPx,
        );
      }
    }
    return bestHit;
  }

  void _flashTappedChord(Rect docRect) {
    _tapHighlightTimer?.cancel();
    setState(() => _tappedChordDocRect = docRect);
    _tapHighlightTimer = Timer(const Duration(milliseconds: 180), () {
      if (mounted) {
        setState(() => _tappedChordDocRect = null);
      }
    });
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
          slideWindowLines: widget.slideWindowLines,
          clampScroll: !_isInteractingOrAnimating,
        );

        if (_verticalScrollAnim.isAnimating &&
            (widget.controller.maxScrollY < _verticalAnimTrailingExtent ||
                widget.controller.scrollY > widget.controller.maxScrollY)) {
          _verticalScrollAnim.stop();
          widget.controller.clampScrollBounds(
            vertical: true,
            horizontal: false,
          );
        }
        if (_horizontalScrollAnim.isAnimating &&
            (widget.controller.maxScrollX < _horizontalAnimTrailingExtent ||
                widget.controller.scrollX > widget.controller.maxScrollX)) {
          _horizontalScrollAnim.stop();
          widget.controller.clampScrollBounds(
            vertical: false,
            horizontal: true,
          );
        }

        return MouseRegion(
          cursor: _isHoveringChord
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          onHover: (event) {
            final hovering =
                widget.onChordTap != null &&
                _hitTestChord(event.localPosition, arranged) != null;
            if (hovering != _isHoveringChord) {
              setState(() => _isHoveringChord = hovering);
            }
          },
          onExit: (_) {
            if (_isHoveringChord) {
              setState(() => _isHoveringChord = false);
            }
          },
          child: Listener(
            onPointerDown: (_) {
              _caughtFlingOnDown = _stopScrollAnimations();
            },
            onPointerUp: (_) => _settleOverscrollIfIdle(),
            onPointerCancel: (_) => _settleOverscrollIfIdle(),
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                _stopScrollAnimations();
                final dy = event.scrollDelta.dy;
                final dx = event.scrollDelta.dx;
                final ctrl = widget.controller;
                final beforeRawY = ctrl.scrollY;
                final beforeY = beforeRawY.clamp(0.0, ctrl.maxScrollY);
                ctrl.scrollByPixels(dy: dy, dx: dx);
                final afterY = ctrl.scrollY.clamp(0.0, ctrl.maxScrollY);
                final actualDy = afterY - beforeY;
                if (actualDy.abs() > 0.01 && lineHeight > 0) {
                  widget.onManualScrollLines?.call(actualDy / lineHeight);
                }
                if (dy < 0 && afterY <= 0.0 && lineHeight > 0) {
                  final overscrollDy = beforeRawY > 0.0 ? (dy - actualDy) : dy;
                  if (overscrollDy < -0.01) {
                    widget.onOverscrollUpLines?.call(overscrollDy / lineHeight);
                  }
                }
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (details) {
                if (_caughtFlingOnDown) {
                  _caughtFlingOnDown = false;
                  return;
                }
                final hit = _hitTestChordHit(
                  details.localPosition,
                  arranged,
                );
                if (hit != null && widget.onChordTap != null) {
                  _flashTappedChord(hit.docRect);
                  widget.onChordTap!(hit.token);
                  return;
                }
                widget.onCanvasTap?.call();
              },
              onDoubleTap: widget.onCanvasDoubleTap,
              onScaleStart: (details) {
                _stopScrollAnimations();
                _caughtFlingOnDown = false;
                _scaleStartFontSize = widget.fontSize;
                _lastFocalPoint = details.localFocalPoint;
                _isPinching = details.pointerCount >= 2;
                _isDragging = !_isPinching && !_inPostPinchCooldown;
              },
              onScaleUpdate: (details) {
                if (details.pointerCount >= 2) {
                  _isPinching = true;
                  _isDragging = false;
                  _lastFocalPoint = details.localFocalPoint;
                  final nextSize = (_scaleStartFontSize * details.scale).clamp(
                    12.0,
                    40.0,
                  );
                  if ((nextSize - widget.fontSize).abs() >= 0.4) {
                    widget.onFontSizeChanged?.call(nextSize);
                  }
                  return;
                }

                if (_isPinching) {
                  _isDragging = false;
                  _pinchEndedAt = DateTime.now();
                  _lastFocalPoint = details.localFocalPoint;
                  return;
                }

                if (_inPostPinchCooldown) {
                  _isDragging = false;
                  _lastFocalPoint = details.localFocalPoint;
                  return;
                }

                _isDragging = true;
                final delta = details.localFocalPoint - _lastFocalPoint;
                _lastFocalPoint = details.localFocalPoint;
                final scrollDy = -delta.dy;
                final ctrl = widget.controller;
                final scrollDx = ctrl.maxScrollX > 0 ? -delta.dx : 0.0;
                final beforeRawY = ctrl.scrollY;
                final beforeY = beforeRawY.clamp(0.0, ctrl.maxScrollY);
                ctrl.applyDragDelta(dy: scrollDy, dx: scrollDx);
                final afterRawY = ctrl.scrollY;
                final afterY = afterRawY.clamp(0.0, ctrl.maxScrollY);
                final actualDy = afterY - beforeY;
                if (actualDy.abs() > 0.01 && lineHeight > 0) {
                  widget.onManualScrollLines?.call(actualDy / lineHeight);
                }
                if (scrollDy < 0 && afterRawY <= 0.0 && lineHeight > 0) {
                  final overscrollDy = beforeRawY > 0.0
                      ? (scrollDy - actualDy)
                      : scrollDy;
                  if (overscrollDy < -0.01) {
                    widget.onOverscrollUpLines?.call(overscrollDy / lineHeight);
                  }
                }
              },
              onScaleEnd: (details) {
                final wasDragging = _isDragging;
                final wasPinching = _isPinching;
                _isDragging = false;
                _isPinching = false;

                if (wasPinching) {
                  _pinchEndedAt = DateTime.now();
                  if (widget.controller.isOverscrolledY ||
                      widget.controller.isOverscrolledX) {
                    _startBallisticOrBounce(
                      scrollVelocityY: 0,
                      scrollVelocityX: 0,
                    );
                  }
                  return;
                }

                if (!wasDragging || _inPostPinchCooldown) {
                  if (widget.controller.isOverscrolledY ||
                      widget.controller.isOverscrolledX) {
                    _startBallisticOrBounce(
                      scrollVelocityY: 0,
                      scrollVelocityX: 0,
                    );
                  }
                  return;
                }

                final vx = details.velocity.pixelsPerSecond.dx;
                final vy = details.velocity.pixelsPerSecond.dy;

                _startBallisticOrBounce(
                  scrollVelocityY: -vy,
                  scrollVelocityX: widget.controller.maxScrollX > 0 ? -vx : 0.0,
                );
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
                    topPadding: widget.controller.contentTopPaddingPx,
                    bgColor: bgColor,
                    textColor: textColor,
                    chordColor: chordColor,
                    commentColor: commentColor,
                    tabBgColor: tabBgColor,
                    scrollColor: scrollColor,
                    showEyeFocus: widget.showEyeFocus,
                    slideWindowLines: widget.slideWindowLines,
                    highlightedChordDocRect: _tappedChordDocRect,
                  ),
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
    this.highlightedChordDocRect,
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
  final Rect? highlightedChordDocRect;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    final scrollY = controller.scrollY;
    final scrollX = controller.scrollX;

    // 0. Presenter Slides focus window (1 / 2 / 4 / 8 lines), rendered below
    // text: an unsnapped horizontal catch line inside the first line of the
    // centered zone, plus a snapped focus box hugging the caught lines.
    if (slideWindowLines != null && slideWindowLines! > 0) {
      const slideFillColor = Color(0x1E3A82C5);
      const slideBorderColor = Color(0x883A82C5);

      final indicatorY = controller.slideFocusIndicatorY;
      canvas.drawLine(
        Offset(0, indicatorY),
        Offset(size.width, indicatorY),
        Paint()
          ..color = slideBorderColor
          ..strokeWidth = 1.0,
      );

      final boxTop = controller.snappedSlideBoxTop(arranged.lines.length) - 2;
      final boxHeight = slideWindowLines! * lineHeight + 4;
      final slideRect = Rect.fromLTWH(4, boxTop, size.width - 8, boxHeight);
      canvas.drawRRect(
        RRect.fromRectAndRadius(slideRect, const Radius.circular(8)),
        Paint()..color = slideFillColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(slideRect, const Radius.circular(8)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = slideBorderColor,
      );
    }

    // 1. Eye-focus zone gradient on right edge (during autoscroll)
    if (showEyeFocus &&
        (controller.eyeFocusVisible || controller.eyeFocusLines > 0)) {
      final effectiveScrollY = math.max(0.0, scrollY);
      final topY =
          topPadding +
          (controller.eyeFocusLines - 1.0) * lineHeight -
          effectiveScrollY;
      final bottomY = topY + 2.0 * lineHeight;
      final rect = Rect.fromLTRB(size.width - 28, topY, size.width, bottomY);
      final paint = Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x003A82C5), Color(0xCC3A82C5)],
        ).createShader(rect);
      canvas.drawRect(rect, paint);
    }

    // 1b. Brief tap highlight pill behind tapped chord
    if (highlightedChordDocRect != null) {
      final screenRect = highlightedChordDocRect!.shift(
        Offset(-scrollX, -scrollY),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(screenRect, const Radius.circular(6)),
        Paint()..color = chordColor.withValues(alpha: 0.22),
      );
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
          final maxWrapX = size.width - tp.width - 2;
          final rawX = horizontalPadding + frag.x * fontSize - scrollX;
          final paintX = rawX
              .clamp(horizontalPadding, math.max(horizontalPadding, maxWrapX))
              .toDouble();
          tp.paint(
            canvas,
            Offset(paintX, y + (lineHeight - tp.height) / 2),
          );
          tp.dispose();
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
        tp.dispose();
      }
    }

    // 3. Sleek scrollbars (clamped to viewport even during rubber-band overscroll)
    const barThickness = 4.0;
    final barPaint = Paint()..color = scrollColor;
    final maxScrollY = controller.maxScrollY;
    if (maxScrollY > 0) {
      final clampedY = scrollY.clamp(0.0, maxScrollY);
      final overscrollY = scrollY < 0
          ? -scrollY
          : (scrollY > maxScrollY ? scrollY - maxScrollY : 0.0);
      final range = maxScrollY + size.height;
      final baseThumbHeight = math.max(
        24.0,
        (size.height / range) * size.height,
      );
      final shrink = (overscrollY * 0.4).clamp(0.0, baseThumbHeight * 0.5);
      final thumbHeight = math.max(16.0, baseThumbHeight - shrink);
      final topY = scrollY < 0
          ? 0.0
          : (scrollY > maxScrollY
                ? size.height - thumbHeight
                : (clampedY / maxScrollY) * (size.height - thumbHeight));
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          size.width - barThickness - 2,
          topY,
          size.width - 2,
          topY + thumbHeight,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(barRect, barPaint);
    }

    final maxScrollX = controller.maxScrollX;
    if (maxScrollX > 0) {
      final clampedX = scrollX.clamp(0.0, maxScrollX);
      final rangeX = maxScrollX + size.width;
      final thumbWidth = math.max(24.0, (size.width / rangeX) * size.width);
      final leftX = (clampedX / maxScrollX) * (size.width - thumbWidth);
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          leftX,
          size.height - barThickness - 2,
          leftX + thumbWidth,
          size.height - 2,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(barRect, barPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LyricsCustomPainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.arranged != arranged ||
      oldDelegate.fontFamily != fontFamily ||
      oldDelegate.fontSize != fontSize ||
      oldDelegate.lineHeight != lineHeight ||
      oldDelegate.topPadding != topPadding ||
      oldDelegate.bgColor != bgColor ||
      oldDelegate.textColor != textColor ||
      oldDelegate.chordColor != chordColor ||
      oldDelegate.commentColor != commentColor ||
      oldDelegate.tabBgColor != tabBgColor ||
      oldDelegate.scrollColor != scrollColor ||
      oldDelegate.showEyeFocus != showEyeFocus ||
      oldDelegate.slideWindowLines != slideWindowLines ||
      oldDelegate.highlightedChordDocRect != highlightedChordDocRect;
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
    this.officialKey,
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
  final int? officialKey;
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
          officialKey == other.officialKey &&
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
    officialKey,
    forceSharps,
    trimWhitespaces,
    horizontalScroll,
    widthBucket,
  );
}

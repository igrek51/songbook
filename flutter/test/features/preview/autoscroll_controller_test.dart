import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/features/preview/autoscroll_controller.dart';

class _FakeViewport implements AutoscrollViewport {
  _FakeViewport({
    this.scrollPx = 0,
    this.viewportHeightPx = 400,
    this.lineHeightPx = 20,
    this.totalLines = 40,
  });

  @override
  double scrollPx;

  @override
  double viewportHeightPx;

  @override
  double lineHeightPx;

  @override
  double totalLines;

  double get maxScrollPx =>
      (totalLines * lineHeightPx - viewportHeightPx).clamp(0.0, double.infinity);

  @override
  bool get canScrollDown => scrollPx < maxScrollPx - 0.1;

  @override
  double get visibleLinesAtEnd => viewportHeightPx / lineHeightPx;

  @override
  bool scrollByLines(double lines) {
    if (!canScrollDown) return false;
    final before = scrollPx;
    scrollPx = (scrollPx + lines * lineHeightPx).clamp(0.0, maxScrollPx);
    return (scrollPx - before).abs() > 0.001 && canScrollDown;
  }
}

void main() {
  test('5-state lifecycle: off -> waiting -> scrolling -> ending -> nextSongCountdown -> advance', () {
    fakeAsync((async) {
      final viewport = _FakeViewport(
        viewportHeightPx: 200, // 10 lines visible -> half screen = 5 lines
        lineHeightPx: 20,
        totalLines: 14, // maxScroll = 4 lines (80px)
      );
      var advanced = false;

      final ctrl = AutoscrollController(
        viewport: viewport,
        initialSpeed: 1.0, // 1 line/s for crisp timing
        forwardNextSong: true,
        hasNextSong: () => true,
        onAdvanceNextSong: () => advanced = true,
        clock: () => async.getClock(DateTime.utc(2026, 1, 1)).now(),
      );

      expect(ctrl.phase, AutoscrollPhase.off);

      // Starts at scroll=0 -> enters WAITING (5 lines / 1 line/s = 5s).
      ctrl.start();
      expect(ctrl.phase, AutoscrollPhase.waiting);
      expect(ctrl.eyeFocusLines, 0.0);

      async.elapse(const Duration(seconds: 2));
      expect(ctrl.phase, AutoscrollPhase.waiting);
      expect(ctrl.eyeFocusLines, greaterThan(1.5));

      // Complete waiting pause -> transitions to SCROLLING.
      async.elapse(const Duration(seconds: 4));
      expect(ctrl.phase, AutoscrollPhase.scrolling);
      expect(viewport.scrollPx, greaterThan(0));

      // Scroll through remaining 4 lines -> reaches bottom -> ENDING.
      async.elapse(const Duration(seconds: 5));
      expect(ctrl.phase, AutoscrollPhase.ending);

      // Eye focus finishes remaining bottom half of screen -> NEXT_SONG_COUNTDOWN.
      async.elapse(const Duration(seconds: 6));
      expect(ctrl.phase, AutoscrollPhase.nextSongCountdown);
      expect(advanced, isFalse);

      // Countdown completes -> advances to next song and stops.
      async.elapse(const Duration(seconds: 7));
      expect(advanced, isTrue);
      expect(ctrl.phase, AutoscrollPhase.off);

      ctrl.dispose();
    });
  });

  test('starts directly in scrolling when already scrolled past threshold', () {
    fakeAsync((async) {
      final viewport = _FakeViewport(scrollPx: 60); // 3 lines > 0.9
      final ctrl = AutoscrollController(
        viewport: viewport,
        initialSpeed: 0.5,
        clock: () => async.getClock(DateTime.utc(2026, 1, 1)).now(),
      );

      ctrl.start();
      expect(ctrl.phase, AutoscrollPhase.scrolling);
      ctrl.stop();
      expect(ctrl.phase, AutoscrollPhase.off);
      ctrl.dispose();
    });
  });

  test('manual scroll nudges speed and skips initial waiting pause', () {
    fakeAsync((async) {
      final viewport = _FakeViewport();
      double? persistedSpeed;
      final ctrl = AutoscrollController(
        viewport: viewport,
        initialSpeed: 0.2,
        autoSpeedAdjustment: true,
        onSpeedChanged: (s) => persistedSpeed = s,
        clock: () => async.getClock(DateTime.utc(2026, 1, 1)).now(),
      );

      ctrl.start();
      expect(ctrl.phase, AutoscrollPhase.waiting);

      // Scrolling forward during waiting skips initial pause.
      ctrl.onManualScroll(2.0);
      expect(ctrl.phase, AutoscrollPhase.scrolling);

      // Scrolling forward during scrolling speeds up.
      viewport.scrollPx = 40;
      ctrl.onManualScroll(10.0);
      expect(ctrl.speed, closeTo(0.21, 0.001));
      expect(persistedSpeed, closeTo(0.21, 0.001));

      // Scrolling backward slows down.
      ctrl.onManualScroll(-10.0);
      expect(ctrl.speed, closeTo(0.20, 0.001));

      // Volume buttons adjust speed cleanly.
      expect(ctrl.onVolumeUp(), isTrue);
      expect(ctrl.speed, closeTo(0.22, 0.001));
      expect(ctrl.onVolumeDown(), isTrue);
      expect(ctrl.speed, closeTo(0.20, 0.001));

      ctrl.dispose();
    });
  });

  test('overscrolling up starts/extends wait timer, positions eye focus between top and middle, and caps at maxWaitSeconds', () {
    fakeAsync((async) {
      final viewport = _FakeViewport(
        viewportHeightPx: 200, // 10 lines visible -> half screen = 5 lines
        lineHeightPx: 20,
        totalLines: 40,
      );
      final ctrl = AutoscrollController(
        viewport: viewport,
        initialSpeed: 0.5, // half screen (5 lines) / 0.5 = 10s max wait
        clock: () => async.getClock(DateTime.utc(2026, 1, 1)).now(),
      );

      expect(ctrl.maxWaitSeconds, 10);

      // Start waiting at top -> eyeFocusLines = 0, remaining = 10s.
      ctrl.start();
      expect(ctrl.phase, AutoscrollPhase.waiting);
      expect(ctrl.snapshot.remainingWaitSeconds, 10);

      // Advance 6 seconds -> eyeFocusLines = 3.0, remaining = 4s.
      async.elapse(const Duration(seconds: 6));
      expect(ctrl.eyeFocusLines, closeTo(3.0, 0.25));
      expect(ctrl.snapshot.remainingWaitSeconds, 4);

      // Overscroll up by 5 lines -> moves eyeFocusLines back by 2.0 (to ~1.0).
      ctrl.onManualScroll(-5.0);
      expect(ctrl.phase, AutoscrollPhase.waiting);
      expect(ctrl.eyeFocusLines, closeTo(1.0, 0.25));
      expect(ctrl.snapshot.remainingWaitSeconds, 8);

      // Huge overscroll up clamps eyeFocusLines at 0.0 and timer at max (10s).
      ctrl.onManualScroll(-100.0);
      expect(ctrl.eyeFocusLines, 0.0);
      expect(ctrl.snapshot.remainingWaitSeconds, 10);

      // Transition to scrolling at top, then overscroll up to re-enter waiting
      // with eye focus between top (0.0) and middle (5.0).
      ctrl.skipInitialPause();
      expect(ctrl.phase, AutoscrollPhase.scrolling);
      viewport.scrollPx = 0.0;
      ctrl.onManualScroll(-5.0);
      expect(ctrl.phase, AutoscrollPhase.waiting);
      expect(ctrl.eyeFocusLines, closeTo(3.0, 0.25));
      expect(ctrl.snapshot.remainingWaitSeconds, 4);

      // Pulling up past max caps at initial max timer again.
      ctrl.onManualScroll(-50.0);
      expect(ctrl.eyeFocusLines, 0.0);
      expect(ctrl.snapshot.remainingWaitSeconds, ctrl.maxWaitSeconds);

      ctrl.dispose();
    });
  });
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/storage/debounced_saver.dart';

void main() {
  test('coalesces rapid schedules into a single final save', () async {
    final saved = <int>[];
    final saver = DebouncedSaver<int>(
      delay: const Duration(milliseconds: 40),
      onSave: (value) async => saved.add(value),
    );

    saver.schedule(1);
    saver.schedule(2);
    saver.schedule(3);
    expect(saved, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(saved, [3]);

    await saver.dispose();
  });

  test('flush persists immediately and serializes overlapping async writes', () async {
    final events = <String>[];
    final firstWriteGate = Completer<void>();

    final saver = DebouncedSaver<String>(
      delay: const Duration(seconds: 10),
      onSave: (value) async {
        events.add('start:$value');
        if (value == 'first') {
          await firstWriteGate.future;
        }
        events.add('end:$value');
      },
    );

    saver.schedule('first');
    final firstFlush = saver.flush();

    saver.schedule('second');
    final secondFlush = saver.flush();

    // Second write must not begin until first write completes.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(events, ['start:first']);

    firstWriteGate.complete();
    await Future.wait([firstFlush, secondFlush]);

    expect(events, ['start:first', 'end:first', 'start:second', 'end:second']);
    await saver.dispose();
  });
}

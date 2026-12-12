import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

bool _fontsLoaded = false;

/// Golden comparator with a small pixel-diff tolerance so minor FreeType/Skia
/// anti-aliasing differences across Ubuntu releases do not flake CI.
class TolerantGoldenFileComparator extends LocalFileComparator {
  TolerantGoldenFileComparator(super.testFile, {this.precisionTolerance = 0.01});

  final double precisionTolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= precisionTolerance) {
      debugPrint(
        'Golden $golden within tolerance: '
        '${(result.diffPercent * 100).toStringAsFixed(3)}% <= '
        '${(precisionTolerance * 100).toStringAsFixed(2)}%',
      );
      return true;
    }
    if (!result.passed) {
      final error = await generateFailureOutput(result, golden, basedir);
      throw FlutterError(error);
    }
    return true;
  }
}

Future<void> loadAppFontsForGoldens() async {
  if (_fontsLoaded) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  final current = goldenFileComparator;
  if (current is LocalFileComparator &&
      current is! TolerantGoldenFileComparator) {
    goldenFileComparator = TolerantGoldenFileComparator(
      Uri.parse('${current.basedir}app_shell_golden_test.dart'),
    );
  }

  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final path in paths) {
      final bytes = await File(path).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await loadFamily('Roboto', [
    'assets/fonts/Roboto-Regular.ttf',
    'assets/fonts/Roboto-Medium.ttf',
    'assets/fonts/Roboto-Bold.ttf',
    'assets/fonts/Roboto-Italic.ttf',
    'assets/fonts/Roboto-BoldItalic.ttf',
  ]);
  await loadFamily('RobotoMono', [
    'assets/fonts/RobotoMono-Regular.ttf',
    'assets/fonts/RobotoMono-Bold.ttf',
  ]);
  await loadFamily('NotoSerif', [
    'assets/fonts/NotoSerif-Regular.ttf',
    'assets/fonts/NotoSerif-Bold.ttf',
    'assets/fonts/NotoSerif-Italic.ttf',
    'assets/fonts/NotoSerif-BoldItalic.ttf',
  ]);

  _fontsLoaded = true;
}

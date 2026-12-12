import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

bool _fontsLoaded = false;

Future<void> loadAppFontsForGoldens() async {
  if (_fontsLoaded) return;
  TestWidgetsFlutterBinding.ensureInitialized();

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

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform_bridge_interface.dart';
import 'platform_bridge_native.dart'
    if (dart.library.js_interop) 'platform_bridge_web.dart';

export 'deep_link_parser.dart';
export 'platform_bridge_interface.dart';

final platformBridgeProvider = Provider<PlatformBridge>((ref) {
  return createPlatformBridge();
});

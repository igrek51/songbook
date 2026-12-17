import '../features/shares/legacy_share_codec.dart';

/// Parses an external Songbook URL (HTTPS App Link, legacy `/song?d=`,
/// `/ui/cast/{id}/spectate`, `/app/#/...`, or `songbook://` URI) into an
/// internal `go_router` route path, or returns `null` if unrecognized.
String? parseSongbookDeepLink(String? rawUrl) {
  if (rawUrl == null || rawUrl.trim().isEmpty) return null;
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return null;

  // Handle legacy `/song?d=...` or Firebase Dynamic Links wrapper first.
  final legacyParam = LegacyShareCodec.extractEncodedParam(uri);
  if (legacyParam != null && legacyParam.isNotEmpty) {
    return '/song?d=${Uri.encodeQueryComponent(legacyParam)}';
  }

  // Handle `/app/#/cast/809102` or `/app/#/s/abc123` fragment routes.
  if (uri.fragment.isNotEmpty) {
    final frag = uri.fragment.startsWith('/') ? uri.fragment : '/${uri.fragment}';
    final fragUri = Uri.tryParse('https://songbook.igrek.dev$frag');
    if (fragUri != null) {
      final parsedFrag = _matchPath(fragUri);
      if (parsedFrag != null) return parsedFrag;
    }
  }

  return _matchPath(uri);
}

String? _matchPath(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  // Handle host-less custom-scheme links like `songbook://s/{id}` or `songbook://c/{id}`.
  if (uri.scheme == 'songbook' &&
      uri.host.isNotEmpty &&
      const {'s', 'c', 'cast', 'custom-songs'}.contains(uri.host)) {
    segments.insert(0, uri.host);
  }
  // Strip leading `/app/` prefix when links point into the Web PWA mount.
  if (segments.isNotEmpty && segments.first == 'app') {
    segments.removeAt(0);
  }
  if (segments.isEmpty) return null;

  // Unified share: /s/{short_id}
  if (segments[0] == 's' && segments.length >= 2) {
    return '/s/${Uri.encodeComponent(segments[1])}';
  }

  // SongCast short link: /c/{short_id} or /cast/{short_id}
  if ((segments[0] == 'c' || segments[0] == 'cast') && segments.length >= 2) {
    return '/cast/${Uri.encodeComponent(segments[1])}';
  }

  // Legacy web SongCast spectate link: /ui/cast/{short_id}/spectate
  if (segments[0] == 'ui' &&
      segments.length >= 3 &&
      segments[1] == 'cast') {
    return '/cast/${Uri.encodeComponent(segments[2])}';
  }

  // CrossTrack deep link: /custom-songs?crosstrack={session_id}
  if (segments[0] == 'custom-songs') {
    final ct = uri.queryParameters['crosstrack'];
    if (ct != null && ct.trim().isNotEmpty) {
      return '/custom-songs?crosstrack=${Uri.encodeQueryComponent(ct.trim())}';
    }
    return '/custom-songs';
  }

  return null;
}

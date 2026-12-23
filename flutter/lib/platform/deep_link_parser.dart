import '../features/shares/legacy_share_codec.dart';
import '../features/shares/sb1_share_codec.dart';

/// Parses an external Songbook URL (HTTPS App Link, Drive `/s2/{fileId}`,
/// self-contained `/s#SB1:...`, raw `SB1:...`, legacy `/song?d=`,
/// `/ui/cast/{id}/spectate`, `/app/#/...`, or `songbook://` URI) into an
/// internal `go_router` route path, or returns `null` if unrecognized.
String? parseSongbookDeepLink(String? rawUrl) {
  if (rawUrl == null || rawUrl.trim().isEmpty) return null;
  final trimmed = rawUrl.trim();

  // Handle direct pasted `SB1:...` share code or `/s2/` / `/s#SB1:...` links.
  final parsedShare = Sb1ShareCodec.parseShareInput(trimmed);
  if (parsedShare.driveFileId != null) {
    return '/s2/${Uri.encodeComponent(parsedShare.driveFileId!)}';
  }
  if (parsedShare.sb1Code != null) {
    return '/s?d=${Uri.encodeQueryComponent(parsedShare.sb1Code!)}';
  }
  if (parsedShare.legacyEncodedData != null) {
    return '/song?d=${Uri.encodeQueryComponent(parsedShare.legacyEncodedData!)}';
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;

  // Handle legacy `/song?d=...` or Firebase Dynamic Links wrapper.
  final legacyParam = LegacyShareCodec.extractEncodedParam(uri);
  if (legacyParam != null && legacyParam.isNotEmpty) {
    return '/song?d=${Uri.encodeQueryComponent(legacyParam)}';
  }

  // Handle `/app/#/cast/809102` or `/app/#/s2/<fileId>` fragment routes.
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
  // Handle host-less custom-scheme links like `songbook://s2/{id}` or `songbook://c/{id}`.
  if (uri.scheme == 'songbook' &&
      uri.host.isNotEmpty &&
      const {'s', 's2', 'c', 'cast', 'custom-songs'}.contains(uri.host)) {
    segments.insert(0, uri.host);
  }
  // Strip leading `/app/` prefix when links point into the Web PWA mount.
  if (segments.isNotEmpty && segments.first == 'app') {
    segments.removeAt(0);
  }
  if (segments.isEmpty) return null;

  // Drive-backed share: /s2/{fileId}
  if (segments[0] == 's2' && segments.length >= 2) {
    return '/s2/${Uri.encodeComponent(segments[1])}';
  }

  // Self-contained share: /s?d=SB1:... or /s#SB1:...
  if (segments[0] == 's' && segments.length == 1) {
    final d = uri.queryParameters['d']?.trim();
    if (d != null && d.isNotEmpty) {
      return '/s?d=${Uri.encodeQueryComponent(d)}';
    }
    if (uri.fragment.trim().isNotEmpty) {
      return '/s?d=${Uri.encodeQueryComponent(uri.fragment.trim())}';
    }
  }

  // Legacy share path: /s/{short_id}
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

  // My Songs deep link: /custom-songs
  if (segments[0] == 'custom-songs') {
    return '/custom-songs';
  }

  // Known internal app routes (e.g. from `/app/#/...` opened in native app).
  final host = uri.host.toLowerCase();
  if (host.isEmpty || host == 'songbook.igrek.dev' || uri.scheme == 'songbook') {
    final root = segments[0];
    if (_isKnownInternalRoute(segments)) {
      return _buildInternalRoute(segments, uri.hasQuery ? uri.query : null);
    }
    if (root == 'song' && segments.length >= 3) {
      return _buildInternalRoute(
        segments.sublist(0, 3),
        uri.hasQuery ? uri.query : null,
      );
    }
  }

  return null;
}

String _buildInternalRoute(List<String> segments, String? query) {
  final encodedPath = '/${segments.map(Uri.encodeComponent).join('/')}';
  if (query == null || query.isEmpty) return encodedPath;
  return '$encodedPath?$query';
}

bool _isKnownInternalRoute(List<String> segments) {
  final root = segments[0];
  if (const {
    'top',
    'search',
    'artists',
    'latest',
    'playlists',
    'custom-songs',
    'favourites',
    'history',
    'cast',
    'chord-diagrams',
    'tuner',
    'proposals',
    'feedback',
    'settings',
    'admin',
    'editor-tutorial',
  }.contains(root)) {
    return segments.length == 1 || (root == 'playlists' && segments.length == 2);
  }
  if (root == 'editor' && segments.length == 2) {
    return true;
  }
  return false;
}

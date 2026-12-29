import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/enums.dart';
import 'cast_models.dart';

typedef CastWebSocketConnector = WebSocketChannel Function(Uri uri);

/// KV key caching the user's Device Account display nickname locally so a
/// default Adjective-Animal name is always available offline and shared with SongCast.
const String kDeviceNicknameKvKey = 'device_account_nickname';

/// Connection lifecycle for the SongCast v2 raw WebSocket stream.
enum CastConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
}

/// Incoming notification event from `/api/v2/cast/{short_id}/events/ws`.
class CastWsEvent {
  const CastWsEvent({required this.type, this.data = const {}});

  final String type;
  final Map<String, Object?> data;
}

/// SongCast v2 REST + reliable raw WebSocket service.
class CastService {
  CastService({
    required this.dio,
    CastWebSocketConnector? webSocketConnector,
  }) : _connectWs =
           webSocketConnector ?? ((uri) => WebSocketChannel.connect(uri));

  final Dio dio;
  final CastWebSocketConnector _connectWs;

  static const List<String> _adjectives = [
    'Acoustic',
    'Bright',
    'Calm',
    'Clever',
    'Golden',
    'Happy',
    'Lively',
    'Mellow',
    'Nimble',
    'Sunny',
    'Swift',
    'Warm',
  ];

  static const List<String> _animals = [
    'Badger',
    'Dolphin',
    'Falcon',
    'Fox',
    'Koala',
    'Lynx',
    'Otter',
    'Owl',
    'Panda',
    'Robin',
    'Tiger',
    'Wolf',
  ];

  static String generateFriendlyName({math.Random? random, String? avoid}) {
    final rng = random ?? math.Random();
    final avoided = avoid?.trim();
    for (var attempt = 0; attempt < 8; attempt++) {
      final adj = _adjectives[rng.nextInt(_adjectives.length)];
      final animal = _animals[rng.nextInt(_animals.length)];
      final candidate = '$adj $animal';
      if (avoided == null || avoided.isEmpty || candidate != avoided) {
        return candidate;
      }
    }
    final adj = _adjectives[rng.nextInt(_adjectives.length)];
    final animal = _animals[rng.nextInt(_animals.length)];
    return '$adj $animal';
  }

  Map<String, Object?> _asMap(Object? data) {
    if (data is Map) {
      return data.map((k, v) => MapEntry(k.toString(), v));
    }
    return const {};
  }

  static String normalizeRoomCode(String raw) {
    final trimmed = raw.trim();
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && parsed.hasScheme) {
      final segs = parsed.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs.length >= 2 && (segs[0] == 'c' || segs[0] == 'cast')) {
        return _stripNonDigits(segs[1]);
      }
      if (segs.length >= 3 && segs[0] == 'ui' && segs[1] == 'cast') {
        return _stripNonDigits(segs[2]);
      }
      if (parsed.fragment.isNotEmpty) {
        final frag = parsed.fragment.startsWith('/')
            ? parsed.fragment
            : '/${parsed.fragment}';
        final fragUri = Uri.tryParse('https://songbook.igrek.dev$frag');
        final fSegs =
            fragUri?.pathSegments.where((s) => s.isNotEmpty).toList() ??
            const [];
        if (fSegs.length >= 2 && (fSegs[0] == 'c' || fSegs[0] == 'cast')) {
          return _stripNonDigits(fSegs[1]);
        }
      }
    }
    return _stripNonDigits(trimmed);
  }

  static String _stripNonDigits(String value) {
    return value.replaceAll(RegExp(r'[^0-9]'), '');
  }

  Uri buildWebSocketUri(String shortId) {
    final base = Uri.parse(dio.options.baseUrl);
    final wsScheme = base.scheme == 'http' ? 'ws' : 'wss';
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      scheme: wsScheme,
      path: '$basePath/cast/${Uri.encodeComponent(shortId)}/events/ws',
    );
  }

  WebSocketChannel openEventStream(String shortId) {
    return _connectWs(buildWebSocketUri(shortId));
  }

  Future<CastSessionJoined> createOrRejoinSession(String memberName) async {
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast',
        data: {'member_name': memberName},
      );
      return _asMap(resp.data);
    });
    return CastSessionJoined.fromJson(data);
  }

  Future<CastSessionJoined> rejoinSession() async {
    final data = await runApiRequest(() async {
      final resp = await dio.get<Object?>('/cast/rejoin');
      return _asMap(resp.data);
    });
    return CastSessionJoined.fromJson(data);
  }

  Future<void> promoteMember(String shortId, String memberPublicId) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$encRoom/member/${Uri.encodeComponent(memberPublicId)}/promote',
      );
    });
  }

  Future<CastSessionJoined> joinSession(
    String shortId,
    String memberName,
  ) async {
    final encRoom = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast/$encRoom/join',
        data: {'member_name': memberName},
      );
      return _asMap(resp.data);
    });
    return CastSessionJoined.fromJson(data);
  }

  Future<void> dropFromSession(String shortId) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.post<Object?>('/cast/$encRoom/drop');
    });
  }

  Future<CastSession> getSession(String shortId) async {
    final encRoom = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.get<Object?>('/cast/$encRoom');
      return _asMap(resp.data);
    });
    return CastSession.fromJson(data);
  }

  Future<void> selectSong(
    String shortId, {
    required String id,
    required String title,
    String? artist,
    required String content,
    required ChordsNotation chordsNotation,
    int? songTransposition,
    Map<String, Object?> metadata = const {},
  }) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$encRoom/song',
        data: {
          'id': id,
          'title': title,
          if (artist != null && artist.isNotEmpty) 'artist': artist,
          'content': content,
          'chords_notation_id': chordsNotation.id,
          'song_transposition': ?songTransposition,
          'metadata': metadata,
        },
      );
    });
  }

  Future<void> deselectSong(String shortId) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.delete<Object?>('/cast/$encRoom/song');
    });
  }

  Future<void> updateScroll(String shortId, CastScroll scroll) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$encRoom/scroll',
        data: scroll.toJson(),
      );
    });
  }

  Future<void> updateTransposition(String shortId, int transposedBy) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$encRoom/transpose',
        data: {'transposed_by': transposedBy},
      );
    });
  }

  Future<CastPlaylist> setPlaylist(
    String shortId, {
    required String name,
    required List<Map<String, Object?>> songs,
  }) async {
    final encRoom = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast/$encRoom/playlist',
        data: {'name': name, 'songs': songs},
      );
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<void> clearPlaylist(String shortId) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.delete<Object?>('/cast/$encRoom/playlist');
    });
  }

  Future<CastPlaylist> selectPlaylistItem(
    String shortId, {
    int? index,
    String? songId,
  }) async {
    final encRoom = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast/$encRoom/playlist/select',
        data: {
          'index': ?index,
          'song_id': ?songId,
        },
      );
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<CastPlaylist> nextPlaylistSong(String shortId) async {
    final encRoom = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>('/cast/$encRoom/playlist/next');
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<CastPlaylist> previousPlaylistSong(String shortId) async {
    final encRoom = Uri.encodeComponent(shortId);
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>('/cast/$encRoom/playlist/previous');
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<void> sendChatMessage(String shortId, String text) async {
    final encRoom = Uri.encodeComponent(shortId);
    await runApiRequest(() async {
      await dio.post<Object?>('/cast/$encRoom/chat', data: {'text': text});
    });
  }

  static CastWsEvent? parseWsMessage(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'ping' || trimmed == 'pong') {
      return null;
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final map = decoded.map((k, v) => MapEntry(k.toString(), v));
        final type = (map['type'] ?? '').toString();
        if (type.isEmpty) return null;
        final data = map['data'] is Map
            ? (map['data'] as Map).map((k, v) => MapEntry(k.toString(), v))
            : const <String, Object?>{};
        return CastWsEvent(type: type, data: data);
      }
    } catch (_) {}
    return null;
  }
}

final castServiceProvider = Provider<CastService>((ref) {
  return CastService(dio: ref.watch(songbookDioProvider));
});

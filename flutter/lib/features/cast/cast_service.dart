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

  static String generateFriendlyName([math.Random? random]) {
    final rng = random ?? math.Random();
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

  Uri buildWebSocketUri(String shortId) {
    final base = Uri.parse(dio.options.baseUrl);
    final wsScheme = base.scheme == 'http' ? 'ws' : 'wss';
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      scheme: wsScheme,
      path: '$basePath/cast/$shortId/events/ws',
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
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$shortId/member/${Uri.encodeComponent(memberPublicId)}/promote',
      );
    });
  }

  Future<CastSessionJoined> joinSession(
    String shortId,
    String memberName,
  ) async {
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast/$shortId/join',
        data: {'member_name': memberName},
      );
      return _asMap(resp.data);
    });
    return CastSessionJoined.fromJson(data);
  }

  Future<void> dropFromSession(String shortId) async {
    await runApiRequest(() async {
      await dio.post<Object?>('/cast/$shortId/drop');
    });
  }

  Future<CastSession> getSession(String shortId) async {
    final data = await runApiRequest(() async {
      final resp = await dio.get<Object?>('/cast/$shortId');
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
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$shortId/song',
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
    await runApiRequest(() async {
      await dio.delete<Object?>('/cast/$shortId/song');
    });
  }

  Future<void> updateScroll(String shortId, CastScroll scroll) async {
    await runApiRequest(() async {
      await dio.post<Object?>('/cast/$shortId/scroll', data: scroll.toJson());
    });
  }

  Future<void> updateTransposition(String shortId, int transposedBy) async {
    await runApiRequest(() async {
      await dio.post<Object?>(
        '/cast/$shortId/transpose',
        data: {'transposed_by': transposedBy},
      );
    });
  }

  Future<CastPlaylist> setPlaylistByShortId(
    String shortId,
    String playlistShortId,
  ) async {
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast/$shortId/playlist',
        data: {'playlist_short_id': playlistShortId},
      );
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<CastPlaylist> selectPlaylistItem(
    String shortId, {
    int? index,
    String? songId,
  }) async {
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>(
        '/cast/$shortId/playlist/select',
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
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>('/cast/$shortId/playlist/next');
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<CastPlaylist> previousPlaylistSong(String shortId) async {
    final data = await runApiRequest(() async {
      final resp = await dio.post<Object?>('/cast/$shortId/playlist/previous');
      return _asMap(resp.data);
    });
    return CastPlaylist.fromJson(data);
  }

  Future<void> sendChatMessage(String shortId, String text) async {
    await runApiRequest(() async {
      await dio.post<Object?>('/cast/$shortId/chat', data: {'text': text});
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

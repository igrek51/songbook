import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../platform/client_info.dart';
import '../../platform/secure_kv.dart';
import 'account_models.dart';

const String kSubmittedProposalHashesKvKey = 'submitted_proposal_hashes_v1';

Future<Set<String>> readCachedProposalHashes(SecureKvStore kv) async {
  try {
    final raw = await kv.read(kSubmittedProposalHashesKvKey);
    if (raw == null || raw.isEmpty) return <String>{};
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <String>{};
    return decoded
        .map((e) => e?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty)
        .toSet();
  } catch (_) {
    return <String>{};
  }
}

Future<Set<String>> saveCachedProposalHashes(
  SecureKvStore kv,
  Iterable<String> hashes,
) async {
  final list = hashes
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList(growable: false);
  final capped = list.length > 500 ? list.sublist(list.length - 500) : list;
  await kv.write(kSubmittedProposalHashesKvKey, jsonEncode(capped));
  return capped.toSet();
}

Future<Set<String>> addCachedProposalHashes(
  SecureKvStore kv,
  Iterable<String> newHashes,
) async {
  final existing = await readCachedProposalHashes(kv);
  return saveCachedProposalHashes(kv, {...existing, ...newHashes});
}

/// Client for passwordless Device Accounts (`/api/v2/accounts`),
/// 2-way Feedback Inbox (`/api/v2/feedback`), and Song Proposals (`/api/v2/proposals`).
class AccountService {
  AccountService(this._dio);

  final Dio _dio;

  Map<String, Object?> _asJsonMap(Object? data) {
    if (data is Map) {
      return data.map((k, v) => MapEntry(k.toString(), v));
    }
    throw const FormatException('Expected JSON object from API');
  }

  Future<AccountProfile> registerOrTouchAccount() {
    return runApiRequest(() async {
      final response = await _dio.post<Object?>('/accounts');
      return AccountProfile.fromJson(_asJsonMap(response.data));
    });
  }

  Future<AccountProfile> getMe() {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>('/accounts/me');
      return AccountProfile.fromJson(_asJsonMap(response.data));
    });
  }

  Future<AccountProfile> updateDisplayName(String displayName) {
    return runApiRequest(() async {
      final response = await _dio.patch<Object?>(
        '/accounts/me',
        data: <String, Object?>{'display_name': displayName.trim()},
      );
      return AccountProfile.fromJson(_asJsonMap(response.data));
    });
  }

  Future<void> deleteMyAccount() {
    return runApiRequest(() async {
      await _dio.delete<Object?>('/accounts/me');
    });
  }

  Future<ProposalListPage> listMyProposals({String? cursor, int limit = 50}) {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>(
        '/accounts/me/proposals',
        queryParameters: <String, Object?>{
          'limit': limit,
          'cursor': ?cursor,
        },
      );
      return ProposalListPage.fromJson(_asJsonMap(response.data));
    });
  }

  Future<SongProposal> submitProposal({
    required String title,
    required String content,
    String? artist,
    String? language,
    Map<String, Object?>? metadata,
    String? originalSongId,
    String? appVersion,
  }) {
    return runApiRequest(() async {
      final response = await _dio.post<Object?>(
        '/proposals',
        data: <String, Object?>{
          'title': title.trim(),
          'artist': artist?.trim() ?? '',
          'content': content,
          'language': ?language,
          'metadata': ?metadata,
          'original_song_id': ?originalSongId,
          'app_version': ?appVersion,
        },
      );
      return SongProposal.fromJson(_asJsonMap(response.data));
    });
  }

  Future<SongProposal> getProposal(String id) {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>('/proposals/$id');
      return SongProposal.fromJson(_asJsonMap(response.data));
    });
  }

  Future<MissingSongRequestListPage> listMySongRequests({
    String? cursor,
    int limit = 50,
  }) {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>(
        '/accounts/me/song-requests',
        queryParameters: <String, Object?>{
          'limit': limit,
          'cursor': ?cursor,
        },
      );
      return MissingSongRequestListPage.fromJson(_asJsonMap(response.data));
    });
  }

  Future<MissingSongRequest> submitSongRequest({
    required String title,
    required String artist,
  }) {
    return runApiRequest(() async {
      final response = await _dio.post<Object?>(
        '/song-requests',
        data: <String, Object?>{
          'title': title.trim(),
          'artist': artist.trim(),
        },
      );
      return MissingSongRequest.fromJson(_asJsonMap(response.data));
    });
  }

  Future<FeedbackThreadListPage> listFeedbackThreads({
    String? cursor,
    int limit = 50,
  }) {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>(
        '/feedback/threads',
        queryParameters: <String, Object?>{
          'limit': limit,
          'cursor': ?cursor,
        },
      );
      return FeedbackThreadListPage.fromJson(_asJsonMap(response.data));
    });
  }

  Future<FeedbackThread> createFeedbackThread({
    required String subject,
    required String message,
    String category = 'feedback',
    Map<String, Object?>? metadata,
  }) {
    final mergedMetadata = <String, Object?>{
      ...buildClientFeedbackMetadata(),
      ...?metadata,
    };
    return runApiRequest(() async {
      final response = await _dio.post<Object?>(
        '/feedback/threads',
        data: <String, Object?>{
          'subject': subject.trim(),
          'message': message.trim(),
          'category': category,
          'metadata': mergedMetadata,
        },
      );
      final map = _asJsonMap(response.data);
      final threadMap = map['thread'];
      if (threadMap is Map) {
        return FeedbackThread.fromJson(
          threadMap.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
      return FeedbackThread.fromJson(map);
    });
  }

  Future<FeedbackThread> getFeedbackThread(String id) {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>('/feedback/threads/$id');
      return FeedbackThread.fromJson(_asJsonMap(response.data));
    });
  }

  Future<FeedbackMessage> replyFeedbackThread(String id, String body) {
    return runApiRequest(() async {
      final response = await _dio.post<Object?>(
        '/feedback/threads/$id/messages',
        data: <String, Object?>{'body': body.trim()},
      );
      return FeedbackMessage.fromJson(_asJsonMap(response.data));
    });
  }

  Future<int> markFeedbackThreadRead(String id) {
    return runApiRequest(() async {
      final response = await _dio.post<Object?>('/feedback/threads/$id/read');
      final map = _asJsonMap(response.data);
      return (map['updated'] as num?)?.toInt() ?? 0;
    });
  }

  Future<void> deleteFeedbackThread(String id) {
    return runApiRequest(() async {
      await _dio.delete<Object?>('/feedback/threads/$id');
    });
  }
}

final accountServiceProvider = Provider<AccountService>((ref) {
  return AccountService(ref.watch(songbookDioProvider));
});

class UnreadFeedbackNotifier extends Notifier<int> {
  bool _disposed = false;

  @override
  int build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return 0;
  }

  void setCount(int count) {
    if (_disposed) return;
    state = count < 0 ? 0 : count;
  }

  Future<void> refresh() async {
    try {
      final page = await ref
          .read(accountServiceProvider)
          .listFeedbackThreads(limit: 20);
      if (_disposed) return;
      state = page.unreadTotal;
    } catch (_) {
      // Offline or unreachable — keep last known badge count.
    }
  }
}

final unreadFeedbackCountProvider =
    NotifierProvider<UnreadFeedbackNotifier, int>(UnreadFeedbackNotifier.new);

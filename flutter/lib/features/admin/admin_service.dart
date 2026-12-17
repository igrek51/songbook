import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
import '../account/account_models.dart';

DateTime? _parseDate(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw)?.toUtc();
  }
  return null;
}

Map<String, Object?> _asJsonMap(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  throw const FormatException('Expected JSON object from Admin API');
}

@immutable
class AdminTokenInfo {
  AdminTokenInfo({
    required this.id,
    required this.name,
    List<String> scopes = const [],
    this.createdAt,
    this.lastUsedAt,
    this.expiresAt,
  }) : scopes = List<String>.unmodifiable(scopes);

  final String id;
  final String name;
  final List<String> scopes;
  final DateTime? createdAt;
  final DateTime? lastUsedAt;
  final DateTime? expiresAt;

  bool hasScope(String scope) => scopes.contains(scope) || scopes.contains('*');

  factory AdminTokenInfo.fromJson(Map<String, Object?> json) {
    final rawScopes = (json['scopes'] as List<Object?>?) ?? const [];
    return AdminTokenInfo(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      scopes: [for (final s in rawScopes) s.toString()],
      createdAt: _parseDate(json['created_at']),
      lastUsedAt: _parseDate(json['last_used_at']),
      expiresAt: _parseDate(json['expires_at']),
    );
  }
}

@immutable
class AdminProposal {
  AdminProposal({
    required this.id,
    required this.title,
    required this.content,
    required this.status,
    required this.source,
    this.artist,
    this.language,
    this.key,
    Map<String, Object?> metadata = const {},
    this.submittedBy,
    this.submittedAt,
    this.updatedAt,
    this.reviewedAt,
    this.originalSongId,
  }) : metadata = Map<String, Object?>.unmodifiable(metadata);

  final String id;
  final String title;
  final String? artist;
  final String content;
  final String? language;
  final String? key;
  final Map<String, Object?> metadata;
  final String status;
  final String source;
  final String? submittedBy;
  final DateTime? submittedAt;
  final DateTime? updatedAt;
  final DateTime? reviewedAt;
  final String? originalSongId;

  bool get isPending => status.toLowerCase() == 'proposed';

  factory AdminProposal.fromJson(Map<String, Object?> json) {
    final meta = json['metadata'];
    return AdminProposal(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      artist: json['artist'] as String?,
      content: (json['content'] as String?) ?? '',
      language: json['language'] as String?,
      key: json['key'] as String?,
      metadata: meta is Map
          ? meta.map((k, v) => MapEntry(k.toString(), v))
          : const {},
      status: (json['status'] as String?) ?? 'proposed',
      source: (json['source'] as String?) ?? 'user',
      submittedBy: json['submitted_by'] as String?,
      submittedAt: _parseDate(json['submitted_at']),
      updatedAt: _parseDate(json['updated_at']),
      reviewedAt: _parseDate(json['reviewed_at']),
      originalSongId: json['original_song_id'] as String?,
    );
  }
}

@immutable
class AdminFeedbackThreadSummary {
  const AdminFeedbackThreadSummary({
    required this.id,
    required this.accountId,
    required this.status,
    this.subject,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.lastMessagePreview = '',
  });

  final String id;
  final String accountId;
  final String? subject;
  final String status;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final String lastMessagePreview;

  bool get isClosed => status.toLowerCase() == 'closed';

  factory AdminFeedbackThreadSummary.fromJson(Map<String, Object?> json) {
    return AdminFeedbackThreadSummary(
      id: (json['id'] as String?) ?? '',
      accountId: (json['account_id'] as String?) ?? '',
      subject: json['subject'] as String?,
      status: (json['status'] as String?) ?? 'open',
      lastMessageAt: _parseDate(json['last_message_at']),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      lastMessagePreview: (json['last_message_preview'] as String?) ?? '',
    );
  }
}

@immutable
class AdminFeedbackThread {
  AdminFeedbackThread({
    required this.id,
    required this.accountId,
    required this.status,
    this.subject,
    this.category,
    this.createdAt,
    this.updatedAt,
    List<FeedbackMessage> messages = const [],
  }) : messages = List<FeedbackMessage>.unmodifiable(messages);

  final String id;
  final String accountId;
  final String? subject;
  final String? category;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<FeedbackMessage> messages;

  bool get isClosed => status.toLowerCase() == 'closed';

  factory AdminFeedbackThread.fromJson(Map<String, Object?> json) {
    final rawMessages = (json['messages'] as List<Object?>?) ?? const [];
    return AdminFeedbackThread(
      id: (json['id'] as String?) ?? '',
      accountId: (json['account_id'] as String?) ?? '',
      subject: json['subject'] as String?,
      category: json['category'] as String?,
      status: (json['status'] as String?) ?? 'open',
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
      messages: [
        for (final m in rawMessages)
          if (m is Map)
            FeedbackMessage.fromJson(
              m.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
    );
  }
}

/// Client for scoped Songbook Admin API v2 (`/api/v2/admin/*`).
class AdminService {
  AdminService(this._dio, {this.onUnauthorized});

  final Dio _dio;
  final Future<void> Function()? onUnauthorized;

  Future<T> _runAdmin<T>(Future<T> Function() action) async {
    try {
      return await runApiRequest(action);
    } on ApiException catch (e) {
      if (e.statusCode == 401 && onUnauthorized != null) {
        await onUnauthorized!();
      }
      rethrow;
    }
  }

  Future<AdminTokenInfo> verifyToken({String? explicitToken}) {
    return runApiRequest(() async {
      final response = await _dio.get<Object?>(
        '/admin/me',
        options: explicitToken != null
            ? Options(
                headers: <String, Object?>{
                  'X-Auth-Token': explicitToken.trim(),
                },
              )
            : null,
      );
      return AdminTokenInfo.fromJson(_asJsonMap(response.data));
    });
  }

  Future<List<AdminProposal>> listProposals({
    String? status = 'proposed',
    int limit = 50,
  }) {
    return _runAdmin(() async {
      final response = await _dio.get<Object?>(
        '/admin/proposals',
        queryParameters: <String, Object?>{
          'status': ?status,
          'limit': limit,
        },
      );
      final map = _asJsonMap(response.data);
      final raw = (map['proposals'] as List<Object?>?) ?? const [];
      return [
        for (final item in raw)
          if (item is Map)
            AdminProposal.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ];
    });
  }

  Future<void> approveProposal(
    String id, {
    String? title,
    String? artist,
    String? language,
    String? key,
    Map<String, Object?>? metadata,
  }) {
    return _runAdmin(() async {
      await _dio.post<Object?>(
        '/admin/proposals/$id/approve',
        data: <String, Object?>{
          'title': ?title,
          'artist': ?artist,
          'language': ?language,
          'key': ?key,
          'metadata': ?metadata,
        },
      );
    });
  }

  Future<void> rejectProposal(String id) {
    return _runAdmin(() async {
      await _dio.post<Object?>('/admin/proposals/$id/reject');
    });
  }

  Future<void> deleteProposal(String id) {
    return _runAdmin(() async {
      await _dio.delete<Object?>('/admin/proposals/$id');
    });
  }

  Future<Song> updateSong(
    String id, {
    String? title,
    double? rank,
    List<String>? artistIds,
    Map<String, Object?>? metadata,
    List<Map<String, Object?>>? versions,
  }) {
    return _runAdmin(() async {
      final response = await _dio.put<Object?>(
        '/admin/songs/$id',
        data: <String, Object?>{
          'title': ?title,
          'rank': ?rank,
          'artist_ids': ?artistIds,
          'metadata': ?metadata,
          'versions': ?versions,
        },
      );
      return Song.fromJson(_asJsonMap(response.data));
    });
  }

  Future<void> deleteSong(String id) {
    return _runAdmin(() async {
      await _dio.delete<Object?>('/admin/songs/$id');
    });
  }

  Future<Artist> createArtist(String name) {
    return _runAdmin(() async {
      final response = await _dio.post<Object?>(
        '/admin/artists',
        data: <String, Object?>{'name': name.trim()},
      );
      return Artist.fromJson(_asJsonMap(response.data));
    });
  }

  Future<List<AdminFeedbackThreadSummary>> listFeedbackThreads({
    String? status,
    int limit = 50,
  }) {
    return _runAdmin(() async {
      final response = await _dio.get<Object?>(
        '/admin/feedback/threads',
        queryParameters: <String, Object?>{
          'status': ?status,
          'limit': limit,
        },
      );
      final map = _asJsonMap(response.data);
      final raw = (map['threads'] as List<Object?>?) ?? const [];
      return [
        for (final item in raw)
          if (item is Map)
            AdminFeedbackThreadSummary.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ];
    });
  }

  Future<AdminFeedbackThread> getFeedbackThread(String id) {
    return _runAdmin(() async {
      final response = await _dio.get<Object?>('/admin/feedback/threads/$id');
      return AdminFeedbackThread.fromJson(_asJsonMap(response.data));
    });
  }

  Future<FeedbackMessage> replyFeedbackThread(String id, String body) {
    return _runAdmin(() async {
      final response = await _dio.post<Object?>(
        '/admin/feedback/$id/messages',
        data: <String, Object?>{'body': body.trim()},
      );
      return FeedbackMessage.fromJson(_asJsonMap(response.data));
    });
  }

  Future<void> closeFeedbackThread(String id) {
    return _runAdmin(() async {
      await _dio.post<Object?>('/admin/feedback/$id/close');
    });
  }
}

@immutable
class AdminAuthState {
  const AdminAuthState({
    this.isChecking = false,
    this.tokenInfo,
    this.error,
  });

  final bool isChecking;
  final AdminTokenInfo? tokenInfo;
  final String? error;

  bool get isSignedIn => tokenInfo != null;
}

class AdminAuthNotifier extends Notifier<AdminAuthState> {
  bool _checkedStartup = false;

  @override
  AdminAuthState build() {
    if (!_checkedStartup) {
      _checkedStartup = true;
      Future<void>.microtask(restoreSession);
    }
    return const AdminAuthState();
  }

  Future<void> restoreSession() async {
    final identity = ref.read(deviceIdentityServiceProvider);
    final stored = await identity.getAdminToken();
    if (stored == null || stored.trim().isEmpty) {
      return;
    }
    state = const AdminAuthState(isChecking: true);
    try {
      final info = await ref
          .read(adminServiceProvider)
          .verifyToken(explicitToken: stored);
      state = AdminAuthState(tokenInfo: info);
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        await identity.setAdminToken(null);
      }
      state = const AdminAuthState();
    } catch (_) {
      state = const AdminAuthState();
    }
  }

  Future<AdminTokenInfo> signIn(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      throw const FormatException('Please enter an admin token.');
    }
    final previousState = state;
    state = AdminAuthState(tokenInfo: previousState.tokenInfo, isChecking: true);
    try {
      final info = await ref
          .read(adminServiceProvider)
          .verifyToken(explicitToken: token);
      await ref.read(deviceIdentityServiceProvider).setAdminToken(token);
      state = AdminAuthState(tokenInfo: info);
      return info;
    } catch (e) {
      state = AdminAuthState(
        tokenInfo: previousState.tokenInfo,
        error: e.toString(),
      );
      rethrow;
    }
  }

  Future<void> signOut() async {
    await ref.read(deviceIdentityServiceProvider).setAdminToken(null);
    state = const AdminAuthState();
  }
}

final adminServiceProvider = Provider<AdminService>((ref) {
  return AdminService(
    ref.watch(songbookDioProvider),
    onUnauthorized: () => ref.read(adminAuthProvider.notifier).signOut(),
  );
});

final adminAuthProvider = NotifierProvider<AdminAuthNotifier, AdminAuthState>(
  AdminAuthNotifier.new,
);

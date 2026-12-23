import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
import '../account/account_models.dart';
import '../catalog/library_controller.dart';
import '../settings/backup_service.dart';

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
    Map<String, Object?> metadata = const {},
    this.reviewerNote,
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
  final Map<String, Object?> metadata;
  final String status;
  final String? reviewerNote;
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
      metadata: meta is Map
          ? meta.map((k, v) => MapEntry(k.toString(), v))
          : const {},
      status: (json['status'] as String?) ?? 'proposed',
      reviewerNote: json['reviewer_note'] as String?,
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
class AdminSongHistoryEntry {
  AdminSongHistoryEntry({
    required this.id,
    required this.songId,
    required this.action,
    this.catalogRevision,
    this.adminTokenName,
    this.changeNote = '',
    Map<String, Object?>? beforeSnapshot,
    Map<String, Object?> afterSnapshot = const {},
    this.createdAt,
  }) : beforeSnapshot = beforeSnapshot == null
           ? null
           : Map<String, Object?>.unmodifiable(beforeSnapshot),
       afterSnapshot = Map<String, Object?>.unmodifiable(afterSnapshot);

  final String id;
  final String songId;
  final String action;
  final int? catalogRevision;
  final String? adminTokenName;
  final String changeNote;
  final Map<String, Object?>? beforeSnapshot;
  final Map<String, Object?> afterSnapshot;
  final DateTime? createdAt;

  String? get beforeContent => _extractDefaultContent(beforeSnapshot);
  String? get afterContent => _extractDefaultContent(afterSnapshot);
  String? get beforeTitle => beforeSnapshot?['title']?.toString();
  String? get afterTitle => afterSnapshot['title']?.toString();

  static String? _extractDefaultContent(Map<String, Object?>? snapshot) {
    if (snapshot == null) return null;
    final versions = snapshot['versions'];
    if (versions is! List || versions.isEmpty) return null;
    final defaultId = snapshot['default_version_id']?.toString();
    Map<Object?, Object?>? fallback;
    for (final raw in versions) {
      if (raw is! Map) continue;
      fallback ??= raw;
      if (raw['is_default'] == true ||
          (defaultId != null && raw['id']?.toString() == defaultId)) {
        return raw['content']?.toString();
      }
    }
    return fallback?['content']?.toString();
  }

  factory AdminSongHistoryEntry.fromJson(Map<String, Object?> json) {
    final beforeRaw = json['before_snapshot'];
    final afterRaw = json['after_snapshot'];
    return AdminSongHistoryEntry(
      id: (json['id'] as String?) ?? '',
      songId: (json['song_id'] as String?) ?? '',
      action: (json['action'] as String?) ?? 'update',
      catalogRevision: (json['catalog_revision'] as num?)?.toInt(),
      adminTokenName: json['admin_token_name'] as String?,
      changeNote: (json['change_note'] as String?) ?? '',
      beforeSnapshot: beforeRaw is Map
          ? beforeRaw.map((k, v) => MapEntry(k.toString(), v))
          : null,
      afterSnapshot: afterRaw is Map
          ? afterRaw.map((k, v) => MapEntry(k.toString(), v))
          : const {},
      createdAt: _parseDate(json['created_at']),
    );
  }
}

@immutable
class AdminFeedbackThreadSummary {
  AdminFeedbackThreadSummary({
    required this.id,
    required this.accountId,
    required this.status,
    this.subject,
    this.category,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.lastMessagePreview = '',
    Map<String, Object?> metadata = const {},
  }) : metadata = Map<String, Object?>.unmodifiable(metadata);

  final String id;
  final String accountId;
  final String? subject;
  final String? category;
  final String status;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final String lastMessagePreview;
  final Map<String, Object?> metadata;

  bool get isClosed => status.toLowerCase() == 'closed';

  String? get appVersion {
    final v = metadata['app_version']?.toString().trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  String? get platform {
    final p = metadata['platform']?.toString().trim();
    return (p == null || p.isEmpty) ? null : p;
  }

  factory AdminFeedbackThreadSummary.fromJson(Map<String, Object?> json) {
    final rawMeta = json['metadata'];
    return AdminFeedbackThreadSummary(
      id: (json['id'] as String?) ?? '',
      accountId: (json['account_id'] as String?) ?? '',
      subject: json['subject'] as String?,
      category: json['category'] as String?,
      status: (json['status'] as String?) ?? 'open',
      lastMessageAt: _parseDate(json['last_message_at']),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      lastMessagePreview: (json['last_message_preview'] as String?) ?? '',
      metadata: rawMeta is Map
          ? rawMeta.map((k, v) => MapEntry(k.toString(), v))
          : const {},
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
    Map<String, Object?> metadata = const {},
    List<FeedbackMessage> messages = const [],
  }) : metadata = Map<String, Object?>.unmodifiable(metadata),
       messages = List<FeedbackMessage>.unmodifiable(messages);

  final String id;
  final String accountId;
  final String? subject;
  final String? category;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final Map<String, Object?> metadata;
  final List<FeedbackMessage> messages;

  bool get isClosed => status.toLowerCase() == 'closed';

  String? get appVersion {
    final v = metadata['app_version']?.toString().trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  String? get platform {
    final p = metadata['platform']?.toString().trim();
    return (p == null || p.isEmpty) ? null : p;
  }

  factory AdminFeedbackThread.fromJson(Map<String, Object?> json) {
    final rawMessages = (json['messages'] as List<Object?>?) ?? const [];
    final rawMeta = json['metadata'];
    return AdminFeedbackThread(
      id: (json['id'] as String?) ?? '',
      accountId: (json['account_id'] as String?) ?? '',
      subject: json['subject'] as String?,
      category: json['category'] as String?,
      status: (json['status'] as String?) ?? 'open',
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
      metadata: rawMeta is Map
          ? rawMeta.map((k, v) => MapEntry(k.toString(), v))
          : const {},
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

  Future<AdminProposal> updateProposal(
    String id, {
    String? title,
    String? artist,
    String? content,
    String? language,
    Map<String, Object?>? metadata,
    String? reviewerNote,
    String? originalSongId,
  }) {
    return _runAdmin(() async {
      final response = await _dio.put<Object?>(
        '/admin/proposals/$id',
        data: <String, Object?>{
          'title': ?title,
          'artist': ?artist,
          'content': ?content,
          'language': ?language,
          'metadata': ?metadata,
          'reviewer_note': ?reviewerNote,
          'original_song_id': ?originalSongId,
        },
      );
      return AdminProposal.fromJson(_asJsonMap(response.data));
    });
  }

  Future<AdminProposal> approveProposal(
    String id, {
    String? title,
    String? artist,
    List<String>? artistIds,
    String? content,
    String? language,
    double? rank,
    Map<String, Object?>? metadata,
    String? reviewerNote,
    String? targetSongId,
    String versionMode = 'new_version',
  }) {
    return _runAdmin(() async {
      final response = await _dio.post<Object?>(
        '/admin/proposals/$id/approve',
        data: <String, Object?>{
          'title': ?title,
          'artist': ?artist,
          'artist_ids': ?artistIds,
          'content': ?content,
          'language': ?language,
          'rank': ?rank,
          'metadata': ?metadata,
          'reviewer_note': ?reviewerNote,
          'target_song_id': ?targetSongId,
          'version_mode': versionMode,
        },
      );
      return AdminProposal.fromJson(_asJsonMap(response.data));
    });
  }

  Future<AdminProposal> rejectProposal(String id, {String? reviewerNote}) {
    return _runAdmin(() async {
      final response = await _dio.post<Object?>(
        '/admin/proposals/$id/reject',
        data: <String, Object?>{'reviewer_note': ?reviewerNote},
      );
      return AdminProposal.fromJson(_asJsonMap(response.data));
    });
  }

  Future<void> deleteProposal(String id) {
    return _runAdmin(() async {
      await _dio.delete<Object?>('/admin/proposals/$id');
    });
  }

  Future<List<MissingSongRequest>> listSongRequests({
    String? status,
    int limit = 100,
  }) {
    return _runAdmin(() async {
      final response = await _dio.get<Object?>(
        '/admin/song-requests',
        queryParameters: <String, Object?>{
          'status': ?status,
          'limit': limit,
        },
      );
      final map = _asJsonMap(response.data);
      final raw = (map['requests'] as List<Object?>?) ?? const [];
      return [
        for (final item in raw)
          if (item is Map)
            MissingSongRequest.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ];
    });
  }

  Future<MissingSongRequest> updateSongRequestStatus(
    String id,
    String status,
  ) {
    return _runAdmin(() async {
      final response = await _dio.put<Object?>(
        '/admin/song-requests/$id',
        data: <String, Object?>{'status': status},
      );
      return MissingSongRequest.fromJson(_asJsonMap(response.data));
    });
  }

  Future<Song> createSong({
    required String title,
    List<String> artistIds = const [],
    double? rank,
    Map<String, Object?> metadata = const {},
    required List<Map<String, Object?>> versions,
    String? changeNote,
    String? fulfillRequestId,
  }) {
    return _runAdmin(() async {
      final response = await _dio.post<Object?>(
        '/admin/songs',
        data: <String, Object?>{
          'title': title,
          'artist_ids': artistIds,
          'rank': ?rank,
          'metadata': metadata,
          'versions': versions,
          'change_note': ?changeNote,
          'fulfill_request_id': ?fulfillRequestId,
        },
      );
      return Song.fromJson(_asJsonMap(response.data));
    });
  }

  Future<Song> updateSong(
    String id, {
    String? title,
    double? rank,
    List<String>? artistIds,
    Map<String, Object?>? metadata,
    List<Map<String, Object?>>? versions,
    String? changeNote,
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
          'change_note': ?changeNote,
        },
      );
      return Song.fromJson(_asJsonMap(response.data));
    });
  }

  Future<List<AdminSongHistoryEntry>> listSongHistory(
    String songId, {
    int limit = 30,
  }) {
    return _runAdmin(() async {
      final response = await _dio.get<Object?>(
        '/admin/songs/$songId/history',
        queryParameters: <String, Object?>{'limit': limit},
      );
      final map = _asJsonMap(response.data);
      final raw = (map['entries'] as List<Object?>?) ?? const [];
      return [
        for (final item in raw)
          if (item is Map)
            AdminSongHistoryEntry.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ];
    });
  }

  Future<Song> revertSongToHistory(
    String songId,
    String historyId, {
    String target = 'before',
    String? changeNote,
  }) {
    return _runAdmin(() async {
      final response = await _dio.post<Object?>(
        '/admin/songs/$songId/revert/$historyId',
        data: <String, Object?>{
          'target': target,
          'change_note': ?changeNote,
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
  int _authGeneration = 0;

  @override
  AdminAuthState build() {
    final sub = ref.read(driveBackupClientProvider).adminTokenSynced.listen((_) {
      unawaited(restoreSession());
    });
    ref.onDispose(sub.cancel);
    if (!_checkedStartup) {
      _checkedStartup = true;
      Future<void>.microtask(restoreSession);
    }
    return const AdminAuthState();
  }

  Future<void> restoreSession() async {
    final gen = ++_authGeneration;
    final identity = ref.read(deviceIdentityServiceProvider);
    final stored = await identity.getAdminToken();
    if (!ref.mounted || gen != _authGeneration) return;
    if (stored == null || stored.trim().isEmpty) {
      state = const AdminAuthState();
      return;
    }
    state = const AdminAuthState(isChecking: true);
    try {
      final info = await ref
          .read(adminServiceProvider)
          .verifyToken(explicitToken: stored);
      if (!ref.mounted || gen != _authGeneration) return;
      state = AdminAuthState(tokenInfo: info);
    } on ApiException catch (e) {
      if (!ref.mounted || gen != _authGeneration) return;
      if (e.statusCode == 401 || e.statusCode == 403) {
        await identity.setAdminToken(null);
        if (!ref.mounted || gen != _authGeneration) return;
      }
      state = const AdminAuthState();
    } catch (_) {
      if (!ref.mounted || gen != _authGeneration) return;
      state = const AdminAuthState();
    }
  }

  Future<AdminTokenInfo> signIn(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      throw const FormatException('Please enter an admin token.');
    }
    final gen = ++_authGeneration;
    final previousState = state;
    state = AdminAuthState(tokenInfo: previousState.tokenInfo, isChecking: true);
    try {
      final info = await ref
          .read(adminServiceProvider)
          .verifyToken(explicitToken: token);
      if (!ref.mounted || gen != _authGeneration) return info;
      await ref.read(deviceIdentityServiceProvider).setAdminToken(token);
      if (!ref.mounted || gen != _authGeneration) return info;
      await ref
          .read(driveBackupClientProvider)
          .markLocalSettingsKeysModified(const ['admin_token']);
      if (!ref.mounted || gen != _authGeneration) return info;
      ref.read(libraryControllerProvider.notifier).scheduleDriveSettingsSync();
      state = AdminAuthState(tokenInfo: info);
      return info;
    } catch (e) {
      if (!ref.mounted || gen != _authGeneration) rethrow;
      state = AdminAuthState(
        tokenInfo: previousState.tokenInfo,
        error: e.toString(),
      );
      rethrow;
    }
  }

  Future<void> signOut() async {
    final gen = ++_authGeneration;
    await ref.read(deviceIdentityServiceProvider).setAdminToken(null);
    if (!ref.mounted || gen != _authGeneration) return;
    await ref
        .read(driveBackupClientProvider)
        .markLocalSettingsKeysModified(const ['admin_token']);
    if (!ref.mounted || gen != _authGeneration) return;
    ref.read(libraryControllerProvider.notifier).scheduleDriveSettingsSync();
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

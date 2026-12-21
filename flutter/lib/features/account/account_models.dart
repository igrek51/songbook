import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../core/models/models.dart';

DateTime? _parseIsoDate(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw)?.toUtc();
  }
  return null;
}

Map<String, Object?> _asMap(Object? raw) {
  if (raw is Map) {
    return Map<String, Object?>.unmodifiable(
      raw.map((k, v) => MapEntry(k.toString(), v)),
    );
  }
  return const <String, Object?>{};
}

@immutable
class AccountProfile {
  const AccountProfile({
    required this.id,
    this.displayName = '',
    this.createdAt,
    this.lastSeenAt,
    this.proposalCount = 0,
    this.shareCount = 0,
    this.unreadFeedbackCount = 0,
  });

  final String id;
  final String displayName;
  final DateTime? createdAt;
  final DateTime? lastSeenAt;
  final int proposalCount;
  final int shareCount;
  final int unreadFeedbackCount;

  factory AccountProfile.fromJson(Map<String, Object?> json) {
    return AccountProfile(
      id: (json['id'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? '',
      createdAt: _parseIsoDate(json['created_at']),
      lastSeenAt: _parseIsoDate(json['last_seen_at']),
      proposalCount: (json['proposal_count'] as num?)?.toInt() ?? 0,
      shareCount: (json['share_count'] as num?)?.toInt() ?? 0,
      unreadFeedbackCount:
          (json['unread_feedback_count'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class FeedbackMessage {
  const FeedbackMessage({
    required this.id,
    required this.authorType,
    required this.authorName,
    required this.body,
    this.createdAt,
    this.readAt,
  });

  final String id;
  final String authorType;
  final String authorName;
  final String body;
  final DateTime? createdAt;
  final DateTime? readAt;

  bool get isFromAdmin => authorType.toLowerCase() == 'admin';

  factory FeedbackMessage.fromJson(Map<String, Object?> json) {
    return FeedbackMessage(
      id: (json['id'] as String?) ?? '',
      authorType: (json['author_type'] as String?) ?? 'user',
      authorName: (json['author_name'] as String?) ?? '',
      body: (json['body'] as String?) ?? '',
      createdAt: _parseIsoDate(json['created_at']),
      readAt: _parseIsoDate(json['read_at']),
    );
  }
}

@immutable
class FeedbackThreadSummary {
  const FeedbackThreadSummary({
    required this.id,
    required this.subject,
    required this.category,
    required this.status,
    this.createdAt,
    this.updatedAt,
    this.unreadCount = 0,
    this.lastMessagePreview,
  });

  final String id;
  final String subject;
  final String category;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int unreadCount;
  final String? lastMessagePreview;

  bool get isClosed => status.toLowerCase() == 'closed';

  factory FeedbackThreadSummary.fromJson(Map<String, Object?> json) {
    return FeedbackThreadSummary(
      id: (json['id'] as String?) ?? '',
      subject: (json['subject'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'feedback',
      status: (json['status'] as String?) ?? 'open',
      createdAt: _parseIsoDate(json['created_at']),
      updatedAt: _parseIsoDate(json['last_message_at'] ?? json['updated_at']),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      lastMessagePreview: json['last_message_preview'] as String?,
    );
  }
}

@immutable
class FeedbackThread {
  FeedbackThread({
    required this.id,
    required this.subject,
    required this.category,
    required this.status,
    this.createdAt,
    this.updatedAt,
    this.unreadCount = 0,
    List<FeedbackMessage> messages = const [],
  }) : messages = List<FeedbackMessage>.unmodifiable(messages);

  final String id;
  final String subject;
  final String category;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int unreadCount;
  final List<FeedbackMessage> messages;

  bool get isClosed => status.toLowerCase() == 'closed';

  factory FeedbackThread.fromJson(Map<String, Object?> json) {
    final rawMessages = (json['messages'] as List<Object?>?) ?? const [];
    return FeedbackThread(
      id: (json['id'] as String?) ?? '',
      subject: (json['subject'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'feedback',
      status: (json['status'] as String?) ?? 'open',
      createdAt: _parseIsoDate(json['created_at']),
      updatedAt: _parseIsoDate(json['last_message_at'] ?? json['updated_at']),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      messages: [
        for (final item in rawMessages)
          if (item is Map)
            FeedbackMessage.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
    );
  }
}

@immutable
class FeedbackThreadListPage {
  FeedbackThreadListPage({
    required List<FeedbackThreadSummary> threads,
    this.hasMore = false,
    this.nextCursor,
    this.unreadTotal = 0,
  }) : threads = List<FeedbackThreadSummary>.unmodifiable(threads);

  final List<FeedbackThreadSummary> threads;
  final bool hasMore;
  final String? nextCursor;
  final int unreadTotal;

  factory FeedbackThreadListPage.fromJson(Map<String, Object?> json) {
    final rawThreads = (json['threads'] as List<Object?>?) ?? const [];
    return FeedbackThreadListPage(
      threads: [
        for (final item in rawThreads)
          if (item is Map)
            FeedbackThreadSummary.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
      unreadTotal: (json['unread_total'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class SongProposal {
  SongProposal({
    required this.id,
    required this.title,
    required this.artist,
    required this.content,
    required this.status,
    this.language,
    Map<String, Object?> metadata = const {},
    this.originalSongId,
    this.approvedSongId,
    this.reviewerNote,
    this.appVersion,
    this.createdAt,
    this.updatedAt,
  }) : metadata = Map<String, Object?>.unmodifiable(metadata);

  final String id;
  final String title;
  final String artist;
  final String content;
  final String status;
  final String? language;
  final Map<String, Object?> metadata;
  final String? originalSongId;
  final String? approvedSongId;
  final String? reviewerNote;
  final String? appVersion;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isPending => status.toLowerCase() == 'proposed';
  bool get isApproved => status.toLowerCase() == 'approved';
  bool get isRejected => status.toLowerCase() == 'rejected';

  /// Deterministic SHA-256 fingerprint for local duplicate-proposal detection.
  String get contentHash => computeProposalHash(
    title: title,
    artist: artist,
    content: content,
    originalSongId: originalSongId,
  );

  factory SongProposal.fromJson(Map<String, Object?> json) {
    return SongProposal(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      artist: (json['artist'] as String?) ?? '',
      content: (json['content'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'proposed',
      language: json['language'] as String?,
      metadata: _asMap(json['metadata']),
      originalSongId: json['original_song_id'] as String?,
      approvedSongId: json['approved_song_id'] as String?,
      reviewerNote: json['reviewer_note'] as String?,
      appVersion: json['app_version'] as String?,
      createdAt: _parseIsoDate(json['submitted_at'] ?? json['created_at']),
      updatedAt: _parseIsoDate(json['updated_at']),
    );
  }
}

String _normalizeProposalText(String value) =>
    value.replaceAll('\r\n', '\n').trim();

/// Computes a deterministic SHA-256 hash of a proposal's canonical payload
/// (title, artist, lyrics/chords content, and optional original catalog song ID).
String computeProposalHash({
  required String title,
  required String artist,
  required String content,
  String? originalSongId,
}) {
  final canonical = <String, String>{
    'title': title.trim(),
    'artist': artist.trim(),
    'content': _normalizeProposalText(content),
    'original_song_id': (originalSongId ?? '').trim(),
  };
  return sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
}

/// Returns `true` when an improvement proposal makes no changes compared to
/// the original official catalog [original] song (content, title, artist, or
/// official key/capo/strumming metadata).
bool isProposalIdenticalToOriginal({
  required Song original,
  required String proposedTitle,
  required String proposedArtist,
  required String proposedContent,
  Map<String, Object?> proposedMetadata = const {},
}) {
  if (_normalizeProposalText(proposedContent) !=
      _normalizeProposalText(original.defaultVersion?.content ?? '')) {
    return false;
  }
  if (proposedTitle.trim() != original.title.trim()) {
    return false;
  }
  if (proposedArtist.trim() != original.artistsDisplay.trim()) {
    return false;
  }
  for (final field in const ['key', 'capo', 'strumming']) {
    final nextVal = proposedMetadata[field]?.toString().trim() ?? '';
    final origVal = original.metadata[field]?.toString().trim() ?? '';
    if (nextVal != origVal) return false;
  }
  return true;
}

@immutable
class ProposalListPage {
  ProposalListPage({
    required List<SongProposal> proposals,
    this.hasMore = false,
    this.nextCursor,
  }) : proposals = List<SongProposal>.unmodifiable(proposals);

  final List<SongProposal> proposals;
  final bool hasMore;
  final String? nextCursor;

  factory ProposalListPage.fromJson(Map<String, Object?> json) {
    final raw = (json['proposals'] as List<Object?>?) ?? const [];
    return ProposalListPage(
      proposals: [
        for (final item in raw)
          if (item is Map)
            SongProposal.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
    );
  }
}

@immutable
class MissingSongRequest {
  const MissingSongRequest({
    required this.id,
    required this.title,
    required this.artist,
    required this.status,
    this.requestCount = 1,
    this.requestedAt,
    this.lastRequestedAt,
  });

  final String id;
  final String title;
  final String artist;
  final String status;
  final int requestCount;
  final DateTime? requestedAt;
  final DateTime? lastRequestedAt;

  bool get isFulfilled => status.toLowerCase() == 'fulfilled';
  bool get isDismissed => status.toLowerCase() == 'dismissed';

  factory MissingSongRequest.fromJson(Map<String, Object?> json) {
    return MissingSongRequest(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      artist: (json['artist'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'open',
      requestCount: (json['request_count'] as num?)?.toInt() ?? 1,
      requestedAt: _parseIsoDate(json['requested_at'] ?? json['created_at']),
      lastRequestedAt: _parseIsoDate(json['last_requested_at']),
    );
  }
}

@immutable
class MissingSongRequestListPage {
  MissingSongRequestListPage({
    required List<MissingSongRequest> requests,
    this.hasMore = false,
    this.nextCursor,
  }) : requests = List<MissingSongRequest>.unmodifiable(requests);

  final List<MissingSongRequest> requests;
  final bool hasMore;
  final String? nextCursor;

  factory MissingSongRequestListPage.fromJson(Map<String, Object?> json) {
    final raw = (json['requests'] as List<Object?>?) ?? const [];
    return MissingSongRequestListPage(
      requests: [
        for (final item in raw)
          if (item is Map)
            MissingSongRequest.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
      ],
      hasMore: (json['has_more'] as bool?) ?? false,
      nextCursor: json['next_cursor'] as String?,
    );
  }
}

enum DiffKind { unchanged, added, removed }

@immutable
class DiffLine {
  const DiffLine({
    required this.kind,
    required this.text,
    this.oldLineNumber,
    this.newLineNumber,
  });

  final DiffKind kind;
  final String text;
  final int? oldLineNumber;
  final int? newLineNumber;

  String get prefix => switch (kind) {
    DiffKind.added => '+',
    DiffKind.removed => '-',
    DiffKind.unchanged => ' ',
  };
}

/// Computes a line-by-line LCS diff between [oldText] and [newText].
List<DiffLine> computeLineDiff(String oldText, String newText) {
  final oldLines = oldText.isEmpty
      ? const <String>[]
      : oldText.replaceAll('\r\n', '\n').split('\n');
  final newLines = newText.isEmpty
      ? const <String>[]
      : newText.replaceAll('\r\n', '\n').split('\n');

  final m = oldLines.length;
  final n = newLines.length;

  // Guard against quadratic blowup on huge inputs.
  if (m * n > 250000) {
    return [
      for (var i = 0; i < m; i++)
        DiffLine(
          kind: DiffKind.removed,
          text: oldLines[i],
          oldLineNumber: i + 1,
        ),
      for (var j = 0; j < n; j++)
        DiffLine(
          kind: DiffKind.added,
          text: newLines[j],
          newLineNumber: j + 1,
        ),
    ];
  }

  final dp = List<List<int>>.generate(
    m + 1,
    (_) => List<int>.filled(n + 1, 0),
  );

  for (var i = m - 1; i >= 0; i--) {
    for (var j = n - 1; j >= 0; j--) {
      if (oldLines[i] == newLines[j]) {
        dp[i][j] = dp[i + 1][j + 1] + 1;
      } else {
        final down = dp[i + 1][j];
        final right = dp[i][j + 1];
        dp[i][j] = down >= right ? down : right;
      }
    }
  }

  final result = <DiffLine>[];
  var i = 0;
  var j = 0;
  while (i < m && j < n) {
    if (oldLines[i] == newLines[j]) {
      result.add(
        DiffLine(
          kind: DiffKind.unchanged,
          text: oldLines[i],
          oldLineNumber: i + 1,
          newLineNumber: j + 1,
        ),
      );
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      result.add(
        DiffLine(
          kind: DiffKind.removed,
          text: oldLines[i],
          oldLineNumber: i + 1,
        ),
      );
      i++;
    } else {
      result.add(
        DiffLine(
          kind: DiffKind.added,
          text: newLines[j],
          newLineNumber: j + 1,
        ),
      );
      j++;
    }
  }
  while (i < m) {
    result.add(
      DiffLine(
        kind: DiffKind.removed,
        text: oldLines[i],
        oldLineNumber: i + 1,
      ),
    );
    i++;
  }
  while (j < n) {
    result.add(
      DiffLine(
        kind: DiffKind.added,
        text: newLines[j],
        newLineNumber: j + 1,
      ),
    );
    j++;
  }

  return result;
}

/// Lightweight heuristic language auto-detector for song proposals.
/// Strips bracketed chords before scanning diacritics and high-frequency words.
String detectSongLanguage(String title, String content) {
  final stripped = '$title\n$content'
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .toLowerCase();

  final plChars = RegExp(r'[ąćęłńóśźż]').allMatches(stripped).length;
  final deChars = RegExp(r'[äöüß]').allMatches(stripped).length;
  final frChars = RegExp(r'[àâæçéèêëîïôœùûüÿ]').allMatches(stripped).length;
  final esChars = RegExp(r'[ñ¡¿áéíóú]').allMatches(stripped).length;
  final csChars = RegExp(r'[čďěňřšťůž]').allMatches(stripped).length;

  if (plChars >= 2) return 'pl';
  if (csChars >= 2) return 'cs';
  if (deChars >= 2) return 'de';
  if (frChars >= 3) return 'fr';
  if (esChars >= 3) return 'es';

  // Fallback word checks when lyrics lack diacritics.
  final plWords = RegExp(
    r'\b(nie|jest|tak|sie|tylko|juz|mnie|cie|kiedy|gdzie|jak)\b',
  ).allMatches(stripped).length;
  final enWords = RegExp(
    r'\b(the|and|you|that|for|with|this|have|from|your|every)\b',
  ).allMatches(stripped).length;

  if (plWords >= 3 && plWords > enWords) return 'pl';
  return 'en';
}

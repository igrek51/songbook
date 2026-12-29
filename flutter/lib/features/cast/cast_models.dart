import 'package:flutter/foundation.dart';

import '../../core/models/enums.dart';
import '../../core/models/user_models.dart';

Map<String, Object?> _asMap(Object? raw) {
  if (raw is Map) {
    return Map<String, Object?>.unmodifiable(
      raw.map((k, v) => MapEntry(k.toString(), v)),
    );
  }
  return const {};
}

@immutable
class CastSessionJoined {
  const CastSessionJoined({
    required this.shortId,
    required this.publicMemberId,
    required this.memberName,
    this.rejoined = false,
  });

  final String shortId;
  final String publicMemberId;
  final String memberName;
  final bool rejoined;

  factory CastSessionJoined.fromJson(Map<String, Object?> json) {
    return CastSessionJoined(
      shortId: (json['short_id'] ?? '').toString(),
      publicMemberId: (json['public_member_id'] ?? '').toString(),
      memberName: (json['member_name'] ?? '').toString(),
      rejoined: json['rejoined'] == true,
    );
  }
}

@immutable
class CastMember {
  const CastMember({
    required this.publicMemberId,
    required this.name,
    required this.type,
  });

  final String publicMemberId;
  final String name;
  final String type; // 'owner' | 'guest'

  bool get isOwner => type == 'owner';

  factory CastMember.fromJson(Map<String, Object?> json) {
    return CastMember(
      publicMemberId: (json['public_member_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      type: (json['type'] ?? 'guest').toString(),
    );
  }
}

@immutable
class CastSong {
  const CastSong({
    required this.id,
    this.chosenBy = '',
    required this.title,
    this.artist,
    required this.content,
    this.chordsNotation = ChordsNotation.english,
    this.metadata = const {},
  });

  final String id;
  final String chosenBy;
  final String title;
  final String? artist;
  final String content;
  final ChordsNotation chordsNotation;
  final Map<String, Object?> metadata;

  String? get strummingPattern => metadata['strumming_pattern'] as String?;
  int? get tempoBpm => (metadata['tempo_bpm'] as num?)?.toInt();
  String? get metre => metadata['metre'] as String?;
  String? get tabs => metadata['tabs'] as String?;
  String? get language => metadata['language'] as String?;

  CustomSong toCustomSong({required String newId, int? nowMs}) {
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return CustomSong(
      id: newId,
      title: title,
      artist: artist,
      content: content,
      createTimeMs: ts,
      updateTimeMs: ts,
      chordsNotation: chordsNotation,
      language: language,
      metadata: metadata,
    );
  }

  factory CastSong.fromJson(Map<String, Object?> json) {
    final notationId = (json['chords_notation_id'] as num?)?.toInt();
    return CastSong(
      id: (json['id'] ?? '').toString(),
      chosenBy: (json['chosen_by'] ?? '').toString(),
      title: (json['title'] as String?) ?? '',
      artist: json['artist'] as String?,
      content: (json['content'] as String?) ?? '',
      chordsNotation: ChordsNotation.fromId(notationId) ?? ChordsNotation.english,
      metadata: _asMap(json['metadata']),
    );
  }
}

@immutable
class CastPlaylist {
  const CastPlaylist({
    required this.name,
    this.playlistShortId,
    required this.currentIndex,
    required this.songs,
  });

  final String name;
  final String? playlistShortId;
  final int currentIndex;
  final List<CastSong> songs;

  bool get hasNext => songs.isNotEmpty && currentIndex + 1 < songs.length;
  bool get hasPrevious => songs.isNotEmpty && currentIndex > 0;

  factory CastPlaylist.fromJson(Map<String, Object?> json) {
    final rawSongs = (json['songs'] as List<Object?>?) ?? const [];
    return CastPlaylist(
      name: (json['name'] as String?) ?? 'Playlist',
      playlistShortId: json['playlist_short_id']?.toString(),
      currentIndex: (json['current_index'] as num?)?.toInt() ?? 0,
      songs: [
        for (final item in rawSongs)
          if (item is Map) CastSong.fromJson(_asMap(item)),
      ],
    );
  }
}

@immutable
class CastScroll {
  const CastScroll({
    required this.viewStart,
    required this.viewEnd,
    this.visibleText,
    this.mode = CastScrollControl.shareScroll,
    this.scrollFraction,
  });

  final double viewStart;
  final double viewEnd;
  final String? visibleText;
  final CastScrollControl mode;
  final double? scrollFraction;

  factory CastScroll.fromJson(Map<String, Object?> json) {
    final rawFraction = json['scroll_fraction'];
    return CastScroll(
      viewStart: (json['view_start'] as num?)?.toDouble() ?? 0.0,
      viewEnd: (json['view_end'] as num?)?.toDouble() ?? 0.0,
      visibleText: json['visible_text'] as String?,
      mode: CastScrollControl.fromId((json['mode'] as num?)?.toInt()),
      scrollFraction: rawFraction is num
          ? rawFraction.toDouble().clamp(0.0, 1.0)
          : null,
    );
  }

  Map<String, Object?> toJson() => {
    'view_start': viewStart,
    'view_end': viewEnd,
    'visible_text': visibleText,
    'mode': mode.id,
    if (scrollFraction != null) 'scroll_fraction': scrollFraction,
  };
}

@immutable
class CastChatMessage {
  const CastChatMessage({
    required this.timestampSec,
    required this.author,
    required this.text,
  });

  final int timestampSec;
  final String author;
  final String text;

  factory CastChatMessage.fromJson(Map<String, Object?> json) {
    return CastChatMessage(
      timestampSec: (json['timestamp'] as num?)?.toInt() ?? 0,
      author: (json['author'] as String?) ?? '',
      text: (json['text'] as String?) ?? '',
    );
  }
}

@immutable
class CastSession {
  const CastSession({
    required this.shortId,
    required this.createTimestampSec,
    required this.updateTimestampSec,
    required this.ttlSec,
    required this.members,
    this.song,
    this.playlist,
    this.scroll,
    this.chatMessages = const [],
    this.songTransposition,
  });

  final String shortId;
  final int createTimestampSec;
  final int updateTimestampSec;
  final int ttlSec;
  final List<CastMember> members;
  final CastSong? song;
  final CastPlaylist? playlist;
  final CastScroll? scroll;
  final List<CastChatMessage> chatMessages;
  final int? songTransposition;

  bool isOwner(String publicMemberId) {
    return members.any((m) => m.publicMemberId == publicMemberId && m.isOwner);
  }

  factory CastSession.fromJson(Map<String, Object?> json) {
    final rawMembers = (json['members'] as List<Object?>?) ?? const [];
    final rawChat = (json['chat_messages'] as List<Object?>?) ?? const [];
    return CastSession(
      shortId: (json['short_id'] ?? '').toString(),
      createTimestampSec: (json['create_timestamp'] as num?)?.toInt() ?? 0,
      updateTimestampSec: (json['update_timestamp'] as num?)?.toInt() ?? 0,
      ttlSec: (json['ttl'] as num?)?.toInt() ?? 3600,
      members: [
        for (final item in rawMembers)
          if (item is Map) CastMember.fromJson(_asMap(item)),
      ],
      song: json['song'] is Map ? CastSong.fromJson(_asMap(json['song'])) : null,
      playlist: json['playlist'] is Map
          ? CastPlaylist.fromJson(_asMap(json['playlist']))
          : null,
      scroll: json['scroll'] is Map
          ? CastScroll.fromJson(_asMap(json['scroll']))
          : null,
      chatMessages: [
        for (final item in rawChat)
          if (item is Map) CastChatMessage.fromJson(_asMap(item)),
      ],
      songTransposition: (json['song_transposition'] as num?)?.toInt(),
    );
  }
}

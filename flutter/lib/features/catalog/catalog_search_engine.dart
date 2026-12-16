import 'package:flutter/foundation.dart';

import '../../core/models/models.dart';
import 'string_simplifier.dart';

/// Unified view item representing either an official catalog [Song] or a user
/// [CustomSong] in discovery/library lists.
@immutable
class SongListItem {
  const SongListItem._({
    required this.ref,
    required this.title,
    required this.artistDisplay,
    required this.artistNames,
    required this.languages,
    required this.keys,
    required this.tags,
    required this.hasTabs,
    required this.hasStrumming,
    required this.searchableLyrics,
    this.primaryKey,
    this.tempoBpm,
    this.capo,
    this.rank,
    this.updatedAtMs = 0,
    this.publicSong,
    this.customSong,
  });

  factory SongListItem.fromPublic(Song song) {
    final langs = <String>{};
    final keys = <String>{};
    var hasTabs = false;
    var hasStrumming = false;
    final lyricsBuf = StringBuffer();
    final defaultVer = song.defaultVersion;

    for (final v in song.versions) {
      if (v.language != null && v.language!.trim().isNotEmpty) {
        langs.add(v.language!.trim().toLowerCase());
      }
      if (v.key != null && v.key!.trim().isNotEmpty) {
        keys.add(v.key!.trim());
      }
      if ((v.tabs != null && v.tabs!.trim().isNotEmpty) ||
          v.content.contains('{section:tab}') ||
          v.content.contains('{start_of_tab}') ||
          v.content.contains('{sot}')) {
        hasTabs = true;
      }
      if (v.strummingPattern != null && v.strummingPattern!.trim().isNotEmpty) {
        hasStrumming = true;
      }
      if (v.content.isNotEmpty) {
        lyricsBuf
          ..write(v.content)
          ..write('\n');
      }
    }

    final primaryKey = defaultVer?.key?.trim().isNotEmpty == true
        ? defaultVer!.key!.trim()
        : (keys.isNotEmpty ? keys.first : null);

    return SongListItem._(
      ref: SongRef(
        songId: song.id,
        isCustom: false,
        legacyPublicId: song.legacyId,
      ),
      title: song.title,
      artistDisplay: song.artistsDisplay,
      artistNames: [for (final a in song.artists) a.name],
      languages: langs.toList(growable: false),
      keys: keys.toList(growable: false),
      tags: song.tags,
      hasTabs: hasTabs,
      hasStrumming: hasStrumming,
      searchableLyrics: lyricsBuf.toString(),
      primaryKey: primaryKey,
      tempoBpm: defaultVer?.tempoBpm,
      capo: defaultVer?.capo,
      rank: song.rank,
      updatedAtMs: song.updatedAt?.millisecondsSinceEpoch ?? 0,
      publicSong: song,
    );
  }

  factory SongListItem.fromCustom(CustomSong song) {
    final lang = song.language?.trim().toLowerCase();
    final key = song.key?.trim();
    final hasTabs =
        song.content.contains('{section:tab}') ||
        song.content.contains('{start_of_tab}') ||
        song.content.contains('{sot}');
    final hasStrumming =
        song.strummingPattern != null && song.strummingPattern!.trim().isNotEmpty;

    return SongListItem._(
      ref: SongRef(songId: song.id, isCustom: true),
      title: song.title,
      artistDisplay: song.artist ?? '',
      artistNames: song.artist != null && song.artist!.trim().isNotEmpty
          ? [song.artist!.trim()]
          : const [],
      languages: lang != null && lang.isNotEmpty ? [lang] : const [],
      keys: key != null && key.isNotEmpty ? [key] : const [],
      tags: const [],
      hasTabs: hasTabs,
      hasStrumming: hasStrumming,
      searchableLyrics: song.content,
      primaryKey: key != null && key.isNotEmpty ? key : null,
      tempoBpm: song.tempoBpm,
      capo: (song.metadata['capo'] as num?)?.toInt(),
      rank: null,
      updatedAtMs: song.updateTimeMs,
      customSong: song,
    );
  }

  final SongRef ref;
  final String title;
  final String artistDisplay;
  final List<String> artistNames;
  final List<String> languages;
  final List<String> keys;
  final List<String> tags;
  final bool hasTabs;
  final bool hasStrumming;
  final String searchableLyrics;
  final String? primaryKey;
  final int? tempoBpm;
  final int? capo;
  final double? rank;
  final int updatedAtMs;
  final Song? publicSong;
  final CustomSong? customSong;

  bool get isCustom => ref.isCustom;

  String get displayName =>
      artistDisplay.isNotEmpty ? '$title - $artistDisplay' : title;

  bool matchesLanguageExclusions(Set<String> excludedLanguages) {
    if (excludedLanguages.isEmpty || languages.isEmpty) return true;
    return languages.any((lang) => !excludedLanguages.contains(lang));
  }
}

@immutable
class SongSearchFilter {
  const SongSearchFilter({
    this.query = '',
    this.language,
    this.key,
    this.tag,
    this.hasTabsOnly = false,
    this.hasStrummingOnly = false,
    this.includeLyricsSearch = true,
  });

  final String query;
  final String? language;
  final String? key;
  final String? tag;
  final bool hasTabsOnly;
  final bool hasStrummingOnly;
  final bool includeLyricsSearch;

  bool get hasActiveFilters =>
      language != null ||
      key != null ||
      tag != null ||
      hasTabsOnly ||
      hasStrummingOnly;

  SongSearchFilter copyWith({
    String? query,
    String? language,
    bool clearLanguage = false,
    String? key,
    bool clearKey = false,
    String? tag,
    bool clearTag = false,
    bool? hasTabsOnly,
    bool? hasStrummingOnly,
    bool? includeLyricsSearch,
  }) {
    return SongSearchFilter(
      query: query ?? this.query,
      language: clearLanguage ? null : (language ?? this.language),
      key: clearKey ? null : (key ?? this.key),
      tag: clearTag ? null : (tag ?? this.tag),
      hasTabsOnly: hasTabsOnly ?? this.hasTabsOnly,
      hasStrummingOnly: hasStrummingOnly ?? this.hasStrummingOnly,
      includeLyricsSearch: includeLyricsSearch ?? this.includeLyricsSearch,
    );
  }
}

@immutable
class ArtistGroup {
  const ArtistGroup({
    required this.name,
    required this.songs,
    this.isOthers = false,
  });

  final String name;
  final List<SongListItem> songs;
  final bool isOthers;
}

/// Pure-Dart discovery, search, relevance scoring, and artist grouping engine.
abstract final class CatalogSearchEngine {
  static final RegExp _bracketsRegex = RegExp(r'\[[^\]]*\]');

  static List<String> extractAvailableLanguages(List<SongListItem> items) {
    final counts = <String, int>{};
    for (final item in items) {
      for (final lang in item.languages) {
        counts[lang] = (counts[lang] ?? 0) + 1;
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return a.key.compareTo(b.key);
      });
    return sorted.map((e) => e.key).toList(growable: false);
  }

  static List<String> extractAvailableKeys(List<SongListItem> items) {
    final set = <String>{};
    for (final item in items) {
      set.addAll(item.keys);
    }
    final list = set.toList()..sort();
    return list;
  }

  static List<String> extractAvailableTags(List<SongListItem> items) {
    final counts = <String, int>{};
    for (final item in items) {
      for (final tag in item.tags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final list = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list.map((e) => e.key).toList(growable: false);
  }

  static List<SongListItem> sortTopSongs(
    List<SongListItem> items, {
    Set<String> excludedLanguages = const {},
  }) {
    final filtered = items
        .where((i) => i.matchesLanguageExclusions(excludedLanguages))
        .toList();
    filtered.sort((a, b) {
      final rankA = a.rank ?? -1.0;
      final rankB = b.rank ?? -1.0;
      final byRank = rankB.compareTo(rankA);
      if (byRank != 0) return byRank;
      return StringSimplifier.compareStrings(a.title, b.title);
    });
    return filtered;
  }

  static List<SongListItem> sortLatestSongs(
    List<SongListItem> items, {
    Set<String> excludedLanguages = const {},
  }) {
    final filtered = items
        .where(
          (i) => !i.isCustom && i.matchesLanguageExclusions(excludedLanguages),
        )
        .toList();
    filtered.sort((a, b) {
      final byDate = b.updatedAtMs.compareTo(a.updatedAtMs);
      if (byDate != 0) return byDate;
      return StringSimplifier.compareStrings(a.title, b.title);
    });
    return filtered;
  }

  static List<ArtistGroup> groupByArtist(
    List<SongListItem> items, {
    Set<String> excludedLanguages = const {},
  }) {
    final byArtist = <String, List<SongListItem>>{};
    final others = <SongListItem>[];

    for (final item in items) {
      if (!item.matchesLanguageExclusions(excludedLanguages)) continue;
      if (item.artistNames.isEmpty) {
        others.add(item);
      } else {
        for (final name in item.artistNames) {
          byArtist.putIfAbsent(name, () => <SongListItem>[]).add(item);
        }
      }
    }

    final artistNames = byArtist.keys.toList()
      ..sort(StringSimplifier.compareStrings);

    final groups = <ArtistGroup>[
      for (final name in artistNames)
        ArtistGroup(
          name: name,
          songs: byArtist[name]!
            ..sort((a, b) => StringSimplifier.compareStrings(a.title, b.title)),
        ),
    ];

    if (others.isNotEmpty) {
      others.sort((a, b) => StringSimplifier.compareStrings(a.title, b.title));
      groups.add(ArtistGroup(name: 'Others', songs: others, isOthers: true));
    }

    return groups;
  }

  static List<SongListItem> search(
    List<SongListItem> items,
    SongSearchFilter filter, {
    Set<String> excludedLanguages = const {},
  }) {
    final simplifiedQuery = StringSimplifier.simplify(filter.query).trim();
    final queryTokens = simplifiedQuery
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final scored = <(SongListItem, int)>[];

    for (final item in items) {
      // Explicit language filter overrides excludedLanguages; otherwise apply exclusions.
      if (filter.language != null) {
        if (!item.languages.contains(filter.language!.toLowerCase())) continue;
      } else if (!item.matchesLanguageExclusions(excludedLanguages)) {
        continue;
      }

      if (filter.key != null && !item.keys.contains(filter.key)) continue;
      if (filter.tag != null && !item.tags.contains(filter.tag)) continue;
      if (filter.hasTabsOnly && !item.hasTabs) continue;
      if (filter.hasStrummingOnly && !item.hasStrumming) continue;

      if (simplifiedQuery.isEmpty) {
        scored.add((item, 0));
        continue;
      }

      final score = _relevanceScore(
        item,
        simplifiedQuery,
        queryTokens,
        includeLyrics: filter.includeLyricsSearch,
      );
      if (score > 0) {
        scored.add((item, score));
      }
    }

    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      final byRank = (b.$1.rank ?? -1.0).compareTo(a.$1.rank ?? -1.0);
      if (byRank != 0) return byRank;
      return StringSimplifier.compareStrings(a.$1.title, b.$1.title);
    });

    return scored.map((e) => e.$1).toList(growable: false);
  }

  /// Searches artist groups matching [filter.query] (and active facet filters).
  /// Returns an empty list when the query is blank.
  static List<ArtistGroup> searchArtists(
    List<SongListItem> items,
    SongSearchFilter filter, {
    Set<String> excludedLanguages = const {},
  }) {
    final simplifiedQuery = StringSimplifier.simplify(filter.query).trim();
    if (simplifiedQuery.isEmpty) return const [];
    final queryTokens = simplifiedQuery
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final byArtist = <String, List<SongListItem>>{};
    for (final item in items) {
      if (filter.language != null) {
        if (!item.languages.contains(filter.language!.toLowerCase())) continue;
      } else if (!item.matchesLanguageExclusions(excludedLanguages)) {
        continue;
      }
      if (filter.key != null && !item.keys.contains(filter.key)) continue;
      if (filter.tag != null && !item.tags.contains(filter.tag)) continue;
      if (filter.hasTabsOnly && !item.hasTabs) continue;
      if (filter.hasStrummingOnly && !item.hasStrumming) continue;

      for (final name in item.artistNames) {
        byArtist.putIfAbsent(name, () => <SongListItem>[]).add(item);
      }
    }

    final scored = <(ArtistGroup, int)>[];
    for (final entry in byArtist.entries) {
      final simplifiedName = StringSimplifier.simplify(entry.key);
      var score = 0;
      if (simplifiedName.startsWith(simplifiedQuery)) {
        score = 1000;
      } else if (simplifiedName.contains(simplifiedQuery)) {
        score = 100;
      } else if (queryTokens.every(simplifiedName.contains)) {
        score = 10;
      }
      if (score > 0) {
        final songs = entry.value
          ..sort((a, b) => StringSimplifier.compareStrings(a.title, b.title));
        scored.add((ArtistGroup(name: entry.key, songs: songs), score));
      }
    }

    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      final byCount = b.$1.songs.length.compareTo(a.$1.songs.length);
      if (byCount != 0) return byCount;
      return StringSimplifier.compareStrings(a.$1.name, b.$1.name);
    });

    return scored.map((e) => e.$1).toList(growable: false);
  }

  static int _relevanceScore(
    SongListItem item,
    String simplifiedQuery,
    List<String> tokens, {
    required bool includeLyrics,
  }) {
    final title = StringSimplifier.simplify(item.title);
    final displayName = StringSimplifier.simplify(item.displayName);

    if (title.startsWith(simplifiedQuery)) return 1000;
    if (title.contains(simplifiedQuery)) return 100;
    if (tokens.every(displayName.contains)) return 10;

    if (includeLyrics && simplifiedQuery.length >= 4) {
      final plainLyrics = StringSimplifier.simplify(
        item.searchableLyrics.replaceAll(_bracketsRegex, ''),
      );
      if (plainLyrics.contains(simplifiedQuery)) return 1;
    }

    return 0;
  }
}

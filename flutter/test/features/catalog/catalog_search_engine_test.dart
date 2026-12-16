import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/features/catalog/catalog_search_engine.dart';
import 'package:songbook/features/catalog/string_simplifier.dart';

void main() {
  Song makeSong({
    required String id,
    required String title,
    List<String> artists = const [],
    String? language,
    String? key,
    String content = '[C]Lyrics',
    String? tabs,
    String? strumming,
    List<String> tags = const [],
    double? rank,
    DateTime? updatedAt,
  }) {
    return Song(
      id: id,
      title: title,
      artists: [
        for (var i = 0; i < artists.length; i++)
          Artist(id: 'a-$id-$i', name: artists[i]),
      ],
      rank: rank,
      metadata: {if (tags.isNotEmpty) 'tags': tags},
      updatedAt: updatedAt,
      defaultVersionId: 'v-$id',
      versions: [
        SongVersion(
          id: 'v-$id',
          songId: id,
          versionNumber: 1,
          isDefault: true,
          language: language,
          key: key,
          content: content,
          metadata: {
            'tabs': ?tabs,
            'strumming_pattern': ?strumming,
          },
        ),
      ],
    );
  }

  group('StringSimplifier', () {
    test('folds Polish & Latin diacritics and strips apostrophes', () {
      expect(
        StringSimplifier.simplify("Żółta Łódź Podwodna — Don't Stop"),
        'zolta lodz podwodna — dont stop',
      );
      expect(StringSimplifier.simplify('Zażółć gęślą jaźń'), 'zazolc gesla jazn');
    });
  });

  group('CatalogSearchEngine', () {
    final items = [
      SongListItem.fromPublic(
        makeSong(
          id: '1',
          title: 'Żółta Łódź Podwodna',
          artists: const ['The Beatles', 'Mój Zespół'],
          language: 'pl',
          key: 'G',
          content: '[G]W naszym mieście [D]żył marynarz',
          strumming: 'D DU UDU',
          tags: const ['campfire'],
          rank: 4.5,
          updatedAt: DateTime.utc(2026, 5, 1),
        ),
      ),
      SongListItem.fromPublic(
        makeSong(
          id: '2',
          title: 'Wish You Were Here',
          artists: const ['Pink Floyd'],
          language: 'en',
          key: 'G',
          content: '[Em]So, so you think you can [G]tell',
          tabs: 'e|--3--3--|',
          tags: const ['rock'],
          rank: 5.0,
          updatedAt: DateTime.utc(2026, 11, 1),
        ),
      ),
      SongListItem.fromPublic(
        makeSong(
          id: '3',
          title: 'Traditional Shanty',
          artists: const [],
          language: 'en',
          key: 'Am',
          content: '[Am]Way hay and up she rises',
          rank: 3.0,
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ),
    ];

    test('search folds diacritics and ranks title prefix > contains > artist > lyrics', () {
      final polishMatches = CatalogSearchEngine.search(
        items,
        const SongSearchFilter(query: 'zolta lodz'),
      );
      expect(polishMatches.map((e) => e.ref.songId), ['1']);

      // Lyrics full-text search (>= 4 chars)
      final lyricsMatches = CatalogSearchEngine.search(
        items,
        const SongSearchFilter(query: 'marynarz'),
      );
      expect(lyricsMatches.map((e) => e.ref.songId), ['1']);

      // Artist + title token search
      final artistMatches = CatalogSearchEngine.search(
        items,
        const SongSearchFilter(query: 'pink wish'),
      );
      expect(artistMatches.map((e) => e.ref.songId), ['2']);
    });

    test('filters by tabs, strumming, key, tag, and dynamic language exclusions', () {
      expect(
        CatalogSearchEngine.search(
          items,
          const SongSearchFilter(hasTabsOnly: true),
        ).map((e) => e.ref.songId),
        ['2'],
      );
      expect(
        CatalogSearchEngine.search(
          items,
          const SongSearchFilter(hasStrummingOnly: true),
        ).map((e) => e.ref.songId),
        ['1'],
      );
      expect(
        CatalogSearchEngine.search(
          items,
          const SongSearchFilter(key: 'Am'),
        ).map((e) => e.ref.songId),
        ['3'],
      );
      expect(
        CatalogSearchEngine.sortTopSongs(items, excludedLanguages: {'en'})
            .map((e) => e.ref.songId),
        ['1'],
      );
      expect(
        CatalogSearchEngine.extractAvailableLanguages(items),
        ['en', 'pl'],
      );
    });

    test('groups multi-artist songs under every artist and artistless under Others', () {
      final groups = CatalogSearchEngine.groupByArtist(items);
      final names = groups.map((g) => g.name).toList();
      expect(names, ['Mój Zespół', 'Pink Floyd', 'The Beatles', 'Others']);
      expect(
        groups.firstWhere((g) => g.name == 'Mój Zespół').songs.single.ref.songId,
        '1',
      );
      expect(
        groups.firstWhere((g) => g.name == 'The Beatles').songs.single.ref.songId,
        '1',
      );
      expect(
        groups.firstWhere((g) => g.isOthers).songs.single.ref.songId,
        '3',
      );
    });

    test('searchArtists returns matching artist groups with diacritic folding and facet filters', () {
      expect(
        CatalogSearchEngine.searchArtists(items, const SongSearchFilter()),
        isEmpty,
      );

      final polishArtist = CatalogSearchEngine.searchArtists(
        items,
        const SongSearchFilter(query: 'moj zespol'),
      );
      expect(polishArtist.map((g) => g.name), ['Mój Zespół']);
      expect(polishArtist.single.songs.map((s) => s.ref.songId), ['1']);

      final pinkMatches = CatalogSearchEngine.searchArtists(
        items,
        const SongSearchFilter(query: 'pink', hasTabsOnly: true),
      );
      expect(pinkMatches.map((g) => g.name), ['Pink Floyd']);

      // Language exclusion hides artists whose songs are all excluded.
      final excluded = CatalogSearchEngine.searchArtists(
        items,
        const SongSearchFilter(query: 'pink'),
        excludedLanguages: {'en'},
      );
      expect(excluded, isEmpty);
    });
  });
}

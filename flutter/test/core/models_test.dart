import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/models/models.dart';

void main() {
  group('Catalog models', () {
    test('Song and SongVersion round-trip JSON and preserve unknown metadata', () {
      final apiPayload = <String, Object?>{
        'id': '5b0f8f1e-5e3a-4c3b-9d2a-1f0e6b7c8d90',
        'legacy_id': 653,
        'title': 'Wish You Were Here',
        'artists': [
          {'id': 'd0a1c2b3-4e5f-4a6b-8c7d-9e0f1a2b3c4d', 'name': 'Pink Floyd'},
        ],
        'rank': 4.8,
        'metadata': {
          'author': 'Roger Waters',
          'comment': 'Acoustic intro',
          'tags': ['rock', 'classic'],
          'future_custom_key': {'nested': 123},
        },
        'created_at': '2024-01-01T00:00:00Z',
        'updated_at': '2026-11-06T11:59:00Z',
        'default_version_id': '9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b',
        'versions': [
          {
            'id': '9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b',
            'legacy_id': 653,
            'version_number': 2,
            'language': 'en',
            'key': 'G',
            'content': '[C]So, so you think you can [D]tell',
            'metadata': {
              'chords_notation': 3,
              'tempo_bpm': 60,
              'strumming_pattern': 'D DU UDU',
              'metre': '4/4',
              'capo': 0,
              'experimental_flag': true,
            },
            'created_at': '2024-01-01T00:00:00Z',
            'updated_at': '2026-11-06T11:59:00Z',
          },
        ],
      };

      final song = Song.fromJson(apiPayload);
      expect(song.legacyId, 653);
      expect(song.artistsDisplay, 'Pink Floyd');
      expect(song.tags, ['rock', 'classic']);
      expect(song.metadata['future_custom_key'], {'nested': 123});
      expect(song.defaultVersion?.chordsNotation, ChordsNotation.english);
      expect(song.defaultVersion?.tempoBpm, 60);
      expect(song.defaultVersion?.strummingPattern, 'D DU UDU');
      expect(song.defaultVersion?.metadata['experimental_flag'], true);

      final roundTripped = Song.fromJson(song.toJson());
      expect(roundTripped, song);
    });
  });

  group('User models & AppSettings', () {
    test('AppSettings serializes and restores all fields cleanly', () {
      expect(AppSettings().chordsDisplayStyle, ChordsDisplayStyle.chordsInline);
      expect(ChordsDisplayStyle.fromId(null), ChordsDisplayStyle.chordsInline);
      expect(AppSettings().chordDiagramStyle, ChordDiagramStyle.horizontal);
      expect(ChordDiagramStyle.fromId(null), ChordDiagramStyle.horizontal);

      final settings = AppSettings(
        appLanguage: 'pl',
        chordsNotation: ChordsNotation.german,
        colorScheme: ColorSchemePreference.bright,
        chordsInstrument: ChordsInstrument.ukulele,
        chordsDisplayStyle: ChordsDisplayStyle.chordsInline,
        chordDiagramStyle: ChordDiagramStyle.horizontal,
        fontFamily: FontFamilyPreference.serif,
        editorFontFamily: FontFamilyPreference.monospace,
        fontSize: 23.5,
        autoscrollSpeed: 0.35,
        excludedLanguages: const ['de', 'fr'],
        previewTopBarActions: const [
          PreviewTopBarAction.randomSong,
          PreviewTopBarAction.transpose,
        ],
      );

      final decoded = AppSettings.fromJson(settings.toJson());
      expect(decoded, settings);

      // Empty shortcuts list (0 shortcuts -> toolbar hidden) round-trips cleanly.
      final zeroShortcuts = AppSettings(previewTopBarActions: const []);
      final decodedZero = AppSettings.fromJson(zeroShortcuts.toJson());
      expect(decodedZero.previewTopBarActions, isEmpty);

      // Legacy 'favourite' shortcut ID migrates & deduplicates to managePlaylists.
      final migrated = AppSettings.fromJson({
        'preview_top_bar_actions': ['favourite', 'manage_playlists', 'transpose'],
      });
      expect(migrated.previewTopBarActions, [
        PreviewTopBarAction.managePlaylists,
        PreviewTopBarAction.transpose,
      ]);

      // Default top bar shortcuts order matches canonical sequence.
      expect(AppSettings().previewTopBarActions, const [
        PreviewTopBarAction.transpose,
        PreviewTopBarAction.autoscroll,
        PreviewTopBarAction.chordDiagrams,
        PreviewTopBarAction.managePlaylists,
        PreviewTopBarAction.cast,
        PreviewTopBarAction.fullscreen,
        PreviewTopBarAction.quickSettings,
        PreviewTopBarAction.randomSong,
      ]);
    });

    test('SongRef flags legacy numeric public IDs for deferred remap', () {
      const legacyPublic = SongRef(
        songId: '653',
        isCustom: false,
        legacyPublicId: 653,
      );
      expect(legacyPublic.needsLegacyRemap, isTrue);

      final resolved = legacyPublic.resolveToPublicUuid('uuid-653');
      expect(resolved.needsLegacyRemap, isFalse);
      expect(resolved.songId, 'uuid-653');
      expect(resolved.legacyPublicId, 653);

      const customRef = SongRef(songId: 'abc123', isCustom: true);
      expect(customRef.needsLegacyRemap, isFalse);
    });

    test('SongTweak supports capo, isDefault, copyWith(clearCapo), and JSON round-trip', () {
      const ref = SongRef(songId: 'song-1', isCustom: false);
      const empty = SongTweak(songRef: ref);
      expect(empty.isDefault, isTrue);
      expect(empty.toJson().containsKey('capo'), isFalse);

      // Explicit capo: 0 is non-default (overrides an official song metadata capo).
      const zeroCapo = SongTweak(songRef: ref, capo: 0);
      expect(zeroCapo.isDefault, isFalse);
      expect(zeroCapo.toJson()['capo'], 0);
      expect(SongTweak.fromJson(zeroCapo.toJson()), zeroCapo);

      const withCapo = SongTweak(
        songRef: ref,
        transposition: -2,
        capo: 3,
        autoscrollSpeed: 0.25,
      );
      expect(withCapo.isDefault, isFalse);
      final json = withCapo.toJson();
      expect(json['capo'], 3);
      expect(SongTweak.fromJson(json), withCapo);

      final cleared = withCapo.copyWith(clearCapo: true);
      expect(cleared.capo, isNull);
      expect(cleared.transposition, -2);
      expect(cleared.autoscrollSpeed, 0.25);

      // Capo-only tweak is non-default.
      const capoOnly = SongTweak(songRef: ref, capo: 4);
      expect(capoOnly.isDefault, isFalse);
      expect(SongTweak.fromJson(capoOnly.toJson()), capoOnly);
    });

    test('Song, SongVersion, and CustomSong expose validated key (0..11) and capo (1..12)', () {
      final ver = SongVersion(
        id: 'v-1',
        songId: 's-1',
        versionNumber: 1,
        content: '[C]hi',
        metadata: const {'key': 0, 'capo': 2},
      );
      expect(ver.key, 0);
      expect(ver.capo, 2);

      final invalidVer = SongVersion(
        id: 'v-2',
        songId: 's-1',
        versionNumber: 2,
        content: '[C]hi',
        metadata: const {'key': 12, 'capo': 0},
      );
      expect(invalidVer.key, isNull);
      expect(invalidVer.capo, isNull);

      final song = Song(
        id: 's-1',
        title: 'Key Song',
        metadata: const {'key': 7, 'capo': 5},
      );
      expect(song.key, 7);
      expect(song.capo, 5);

      final custom = CustomSong(
        id: 'c-1',
        title: 'Custom Key Song',
        metadata: const {'key': 11, 'capo': 3},
      );
      expect(custom.key, 11);
      expect(custom.capo, 3);
    });
  });
}

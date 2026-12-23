import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songbook/app/app.dart';
import 'package:songbook/app/router.dart';
import 'package:songbook/core/api/api_providers.dart';
import 'package:songbook/core/api/catalog_seed_loader.dart';
import 'package:songbook/core/models/models.dart';
import 'package:songbook/core/storage/catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_catalog_store.dart';
import 'package:songbook/core/storage/drift/drift_user_data_store.dart';
import 'package:songbook/core/storage/drift/songbook_database.dart';
import 'package:songbook/core/storage/storage_providers.dart';
import 'package:songbook/features/catalog/song_actions.dart';
import 'package:songbook/features/shares/legacy_share_codec.dart';
import 'package:songbook/platform/platform_bridge.dart';
import 'package:songbook/platform/platform_bridge_native.dart';
import 'package:songbook/platform/secure_kv.dart';

class _NoopSeedLoader extends CatalogSeedLoader {
  _NoopSeedLoader(CatalogStore store) : super(catalogStore: store);

  @override
  Future<bool> seedIfEmpty() async => false;
}

class _FakePlatformBridge implements PlatformBridge {
  final StreamController<PlatformEvent> controller =
      StreamController<PlatformEvent>.broadcast();

  final List<bool> wakeLockCalls = <bool>[];
  final List<bool> volumeInterceptCalls = <bool>[];
  final List<bool> mediaInterceptCalls = <bool>[];
  String? initialDeepLink;

  @override
  bool get supportsSafFolderBackup => true;

  @override
  bool get supportsNativeFilePicker => true;

  @override
  Stream<PlatformEvent> get events => controller.stream;

  @override
  Future<void> setWakeLock(bool enabled) async => wakeLockCalls.add(enabled);

  @override
  Future<void> setVolumeKeyIntercept(bool enabled) async =>
      volumeInterceptCalls.add(enabled);

  @override
  Future<void> setMediaButtonIntercept(bool enabled) async =>
      mediaInterceptCalls.add(enabled);

  @override
  Future<String?> getInitialDeepLink() async => initialDeepLink;

  @override
  Future<String?> pickBackupFolder() async => 'content://tree/songbook';

  @override
  Future<bool> writeBackupToFolder({
    required String folderUri,
    required String filename,
    required String content,
    String mimeType = 'application/json',
  }) async => true;

  @override
  Future<String?> readBackupFromFolder({
    required String folderUri,
    required String filename,
  }) async => null;

  @override
  Future<PickedTextFile?> pickOpenTextFile() async => null;

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String content,
    String mimeType = 'application/json',
  }) async => true;

  @override
  Future<PickedBinaryFile?> pickOpenBinaryFile({
    String accept = '.zip,application/zip',
  }) async => null;

  @override
  Future<bool> saveBinaryFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/zip',
  }) async => true;

  @override
  Future<bool> shareText({required String text, String? subject}) async =>
      false;

  @override
  Future<bool> openExternalUrl(String url) async => true;

  @override
  Future<bool> playStrumTone(String strokeType) async => true;

  @override
  Future<bool> isInAppReviewSupported() async => false;

  @override
  Future<bool> requestInAppReview() async => false;

  Future<void> close() => controller.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parseSongbookDeepLink', () {
    test('parses shares, cast links, legacy /ui/cast, fragment URLs, and legacy /song?d=', () {
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/s/abc12345'),
        '/s/abc12345',
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/c/809102'),
        '/cast/809102',
      );
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/ui/cast/809102/spectate',
        ),
        '/cast/809102',
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/app/#/cast/809102'),
        '/cast/809102',
      );
      expect(
        parseSongbookDeepLink('songbook://songbook.igrek.dev/s/xyz987'),
        '/s/xyz987',
      );

      final encoded = LegacyShareCodec.encode(
        const LegacySharedSong(title: 'Test', content: '[G]Hi'),
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/song?d=$encoded'),
        '/song?d=${Uri.encodeQueryComponent(encoded)}',
      );

      expect(parseSongbookDeepLink('https://example.com/unrelated'), isNull);
      expect(parseSongbookDeepLink(''), isNull);

      // /app/ prefix, host-less custom schemes, and malformed fragments.
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/app/s/abc12345'),
        '/s/abc12345',
      );
      expect(
        parseSongbookDeepLink('songbook://s/abc12345'),
        '/s/abc12345',
      );
      expect(
        parseSongbookDeepLink('songbook://c/809102'),
        '/cast/809102',
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/app/#/%ZZinvalid'),
        isNull,
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/app/'),
        isNull,
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/app/?code=abc&state=123'),
        isNull,
      );
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/app/#/s2/1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
        ),
        '/s2/1AbCdEfGhIjKlMnOpQrStUvWxYz012345',
      );
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/app/#/song/public/123?playlist=pl1&index=2',
        ),
        '/song/public/123?playlist=pl1&index=2',
      );
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/app/#/playlists/my%20pl',
        ),
        '/playlists/my%20pl',
      );
      expect(
        parseSongbookDeepLink(
          'https://songbook.igrek.dev/app/#/settings?category=backup',
        ),
        '/settings?category=backup',
      );
      expect(
        parseSongbookDeepLink('https://songbook.igrek.dev/app/#/tuner'),
        '/tuner',
      );
      expect(
        parseSongbookDeepLink('https://example.com/settings'),
        isNull,
      );

      // songPreviewPath must not double-encode IDs containing special characters.
      final path = songPreviewPath(
        const SongRef(songId: 'id with space/slash', isCustom: true),
        playlistId: 'pl 1',
        playlistIndex: 2,
      );
      final parsed = Uri.parse(path);
      expect(parsed.pathSegments, ['song', 'custom', 'id with space/slash']);
      expect(parsed.queryParameters['playlist'], 'pl 1');
      expect(parsed.queryParameters['index'], '2');
    });
  });

  group('NativePlatformBridge MethodChannel contract', () {
    test('invokes expected Kotlin channel methods for wake lock, volume/media, and SAF', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kSongbookPlatformMethodChannel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'setWakeLock' ||
              'setVolumeKeyIntercept' ||
              'setMediaButtonIntercept' ||
              'writeSafFile' ||
              'saveTextFile' => true,
              'getInitialDeepLink' => 'https://songbook.igrek.dev/c/554433',
              'pickSafFolder' => 'content://com.android.externalstorage/tree/Songbook',
              'readSafFile' => '{"schema_version":2}',
              'pickOpenTextFile' => {
                'name': 'song.txt',
                'content': '[G]Hello',
              },
              _ => null,
            };
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kSongbookPlatformMethodChannel, null);
      });

      final bridge = NativePlatformBridge(forceAndroidChannel: true);
      await bridge.setWakeLock(true);
      await bridge.setVolumeKeyIntercept(true);
      await bridge.setMediaButtonIntercept(true);
      expect(
        await bridge.getInitialDeepLink(),
        'https://songbook.igrek.dev/c/554433',
      );

      final treeUri = await bridge.pickBackupFolder();
      expect(treeUri, startsWith('content://'));
      expect(
        await bridge.writeBackupToFolder(
          folderUri: treeUri!,
          filename: 'songbook-backup-v2.json',
          content: '{"schema_version":2}',
        ),
        isTrue,
      );
      expect(
        await bridge.readBackupFromFolder(
          folderUri: treeUri,
          filename: 'songbook-backup-v2.json',
        ),
        '{"schema_version":2}',
      );

      final picked = await bridge.pickOpenTextFile();
      expect(picked?.name, 'song.txt');
      expect(picked?.content, '[G]Hello');
      expect(
        await bridge.saveTextFile(
          suggestedName: 'backup.json',
          content: '{}',
        ),
        isTrue,
      );

      expect(
        calls.map((c) => c.method).toList(),
        [
          'setWakeLock',
          'setVolumeKeyIntercept',
          'setMediaButtonIntercept',
          'getInitialDeepLink',
          'pickSafFolder',
          'writeSafFile',
          'readSafFile',
          'pickOpenTextFile',
          'saveTextFile',
        ],
      );
    });
  });

  group('Hardware Hooks, Deep Links & Keyboard Shortcuts UI', () {
    testWidgets('manages wake lock/keys on Song Preview and handles keyboard shortcuts', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = SongbookDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final catalogStore = DriftCatalogStore(db);
      final userStore = DriftUserDataStore(db);
      final fakeBridge = _FakePlatformBridge();
      addTearDown(fakeBridge.close);

      await catalogStore.upsertSongs([
        Song(
          id: 'song-1',
          title: 'Keyboard Test Song',
          artists: const [Artist(id: 'a1', name: 'Test Band')],
          versions: [
            SongVersion(
              id: 'v1',
              songId: 'song-1',
              versionNumber: 1,
              isDefault: true,
              content: '[G]Every breath you take\n[Em]Every move you make',
            ),
          ],
        ),
      ]);

      final router = createAppRouter(initialLocation: AppRoutes.top);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            songbookDatabaseProvider.overrideWithValue(db),
            catalogStoreProvider.overrideWithValue(catalogStore),
            userDataStoreProvider.overrideWithValue(userStore),
            secureKvStoreProvider.overrideWithValue(InMemorySecureKvStore()),
            catalogSeedLoaderProvider.overrideWithValue(
              _NoopSeedLoader(catalogStore),
            ),
            platformBridgeProvider.overrideWithValue(fakeBridge),
            appRouterProvider.overrideWithValue(router),
          ],
          child: const SongbookApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Pressing `/` on the shell jumps straight to Search tab.
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Search')),
        findsOneWidget,
      );

      // Open song preview.
      await tester.tap(find.text('Top'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keyboard Test Song'));
      await tester.pumpAndSettle();

      expect(fakeBridge.wakeLockCalls, [true]);
      expect(fakeBridge.volumeInterceptCalls, [true]);
      expect(fakeBridge.mediaInterceptCalls, [true]);

      // Press '+' to transpose +1 semitone, then 'F' for fullscreen, then Esc to exit fullscreen.
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit fullscreen'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit fullscreen'), findsNothing);

      // Hardware VolumeUp event reaches Song Preview cleanly.
      fakeBridge.controller.add(
        const PlatformEvent(type: PlatformEventType.volumeUp),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Pop Song Preview -> wake lock & hardware intercepts must turn off.
      router.pop();
      await tester.pumpAndSettle();
      expect(fakeBridge.wakeLockCalls.last, isFalse);
      expect(fakeBridge.volumeInterceptCalls.last, isFalse);
      expect(fakeBridge.mediaInterceptCalls.last, isFalse);

      // Live incoming deep link navigates to SongCast room #809102.
      fakeBridge.controller.add(
        const PlatformEvent(
          type: PlatformEventType.deepLink,
          payload: 'https://songbook.igrek.dev/c/809102',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('#809102'), findsOneWidget);
    });
  });
}

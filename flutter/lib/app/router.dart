import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/account/account_screens.dart';
import '../features/admin/admin_screen.dart';
import '../features/cast/cast_screen.dart';
import '../features/catalog/catalog_screens.dart';
import '../features/catalog/playlists_screen.dart';
import '../features/editor/custom_songs_screen.dart';
import '../features/editor/editor_tutorial_screen.dart';
import '../features/editor/song_editor_screen.dart';
import '../features/preview/chord_diagrams_screen.dart';
import '../features/preview/song_preview_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shares/legacy_share_codec.dart';
import '../features/shares/share_screens.dart';
import '../features/tuner/tuner_screen.dart';
import '../l10n/app_strings.dart';
import 'app_shell.dart';

abstract final class AppRoutes {
  static const String top = '/top';
  static const String search = '/search';
  static const String artists = '/artists';
  static const String latest = '/latest';
  static const String playlists = '/playlists';
  static const String customSongs = '/custom-songs';
  static const String favourites = '/favourites';
  static const String history = '/history';
  static const String cast = '/cast';
  static const String chordDiagrams = '/chord-diagrams';
  static const String tuner = '/tuner';
  static const String proposals = '/proposals';
  static const String feedback = '/feedback';
  static const String settings = '/settings';
  static const String admin = '/admin';
  static const String song = '/song';
  static const String share = '/s';
  static const String shareDrive = '/s2';
  static const String castShort = '/c';
  static const String editor = '/editor';
  static const String editorTutorial = '/editor-tutorial';
}

/// Returns the URI reflected by the browser URL bar for [router]'s top-most
/// route (including imperative `push` routes when URL reflection is enabled).
Uri currentRouterUri(GoRouter router) {
  final config = router.routerDelegate.currentConfiguration;
  return router.routeInformationParser
          .restoreRouteInformation(config)
          ?.uri ??
      config.uri;
}

GoRouter createAppRouter({String initialLocation = AppRoutes.top}) {
  GoRouter.optionURLReflectsImperativeAPIs = true;
  return GoRouter(
    initialLocation: initialLocation,
    errorBuilder: (context, state) {
      final s = AppStrings.of(context);
      return Scaffold(
        appBar: AppBar(title: Text(s.appTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.music_off_outlined, size: 48),
                const SizedBox(height: 12),
                Text(
                  s.t('Page not found', 'Nie znaleziono strony'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => context.go(AppRoutes.top),
                  icon: const Icon(Icons.home_outlined),
                  label: Text(
                    s.t('Back to Top Songs', 'Wróć do listy Top'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
    routes: [
      GoRoute(
        path: '/',
        redirect: (_, _) => AppRoutes.top,
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            SongbookAppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.top,
                builder: (context, state) => const TopSongsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.search,
                builder: (context, state) => const SongSearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customSongs,
                builder: (context, state) => const CustomSongsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.playlists,
                builder: (context, state) =>
                    const PlaylistsScreen(embeddedInShell: true),
                routes: [
                  GoRoute(
                    path: ':playlistId',
                    builder: (context, state) => PlaylistDetailScreen(
                      playlistId: state.pathParameters['playlistId'] ?? '',
                      embeddedInShell: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.history,
                builder: (context, state) =>
                    const OpenHistoryScreen(embeddedInShell: true),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.latest,
        builder: (context, state) => const LatestSongsScreen(),
      ),
      GoRoute(
        path: AppRoutes.artists,
        builder: (context, state) => const ArtistsScreen(),
      ),
      GoRoute(
        path: AppRoutes.favourites,
        builder: (context, state) => const FavouritesScreen(),
      ),
      GoRoute(
        path: AppRoutes.cast,
        builder: (context, state) => const SongCastScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.cast}/:shortId',
        builder: (context, state) =>
            SongCastScreen(roomCode: state.pathParameters['shortId']),
      ),
      GoRoute(
        path: '${AppRoutes.castShort}/:shortId',
        builder: (context, state) =>
            SongCastScreen(roomCode: state.pathParameters['shortId']),
      ),
      GoRoute(
        path: '/ui/cast/:shortId/spectate',
        redirect: (_, state) =>
            '${AppRoutes.cast}/${state.pathParameters['shortId'] ?? ''}',
      ),
      GoRoute(
        path: '${AppRoutes.shareDrive}/:fileId',
        builder: (context, state) => SharedResourceScreen(
          driveFileId: state.pathParameters['fileId'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.share,
        builder: (context, state) {
          final q = state.uri.queryParameters['d']?.trim();
          final frag = state.uri.fragment.trim();
          final payload = (q != null && q.isNotEmpty)
              ? q
              : (frag.isNotEmpty ? frag : null);
          return SharedResourceScreen(sb1Payload: payload);
        },
      ),
      GoRoute(
        path: '${AppRoutes.share}/:shortId',
        builder: (context, state) => SharedResourceScreen(
          legacyShortId: state.pathParameters['shortId'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.song,
        builder: (context, state) => SharedResourceScreen(
          legacyEncodedData: LegacyShareCodec.extractEncodedParam(state.uri),
        ),
      ),
      GoRoute(
        path: AppRoutes.chordDiagrams,
        builder: (context, state) => ChordDiagramsScreen(
          initialTab: state.uri.queryParameters['tab'] == 'detector' ? 1 : 0,
        ),
      ),
      GoRoute(
        path: AppRoutes.tuner,
        builder: (context, state) => const TunerScreen(),
      ),
      GoRoute(
        path: AppRoutes.proposals,
        builder: (context, state) => MyProposalsScreen(
          initialTab: state.uri.queryParameters['tab'] == 'requests' ? 1 : 0,
          autoOpenRequestDialog: state.uri.queryParameters['compose'] == '1',
          initialRequestQuery: state.uri.queryParameters['q'],
        ),
      ),
      GoRoute(
        path: AppRoutes.feedback,
        redirect: (_, state) =>
            state.uri.queryParameters['tab'] == 'proposals'
            ? AppRoutes.proposals
            : null,
        builder: (context, state) => const FeedbackInboxScreen(),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (context, state) => SettingsScreen(
          initialCategory: state.uri.queryParameters['category'],
          initialHighlightKey: state.uri.queryParameters['highlight'],
        ),
      ),
      GoRoute(
        path: AppRoutes.admin,
        builder: (context, state) => const AdminScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.song}/:kind/:id',
        builder: (context, state) {
          final kind = state.pathParameters['kind'] ?? 'public';
          return SongPreviewScreen(
            songId: state.pathParameters['id'] ?? '',
            isCustom: kind == 'custom',
            isCastLive: kind == 'cast',
            playlistId: state.uri.queryParameters['playlist'],
            playlistIndex: int.tryParse(
              state.uri.queryParameters['index'] ?? '',
            ),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.editor}/new',
        builder: (context, state) => SongEditorScreen(
          initialFolder: state.uri.queryParameters['folder'],
        ),
      ),
      GoRoute(
        path: '${AppRoutes.editor}/:id',
        builder: (context, state) => SongEditorScreen(
          songId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.editorTutorial,
        builder: (context, state) => const EditorTutorialScreen(),
      ),
    ],
  );
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter();
  ref.onDispose(router.dispose);
  return router;
});

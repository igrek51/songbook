import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/api_providers.dart';
import '../../core/models/models.dart';
import '../settings/backup_service.dart';
import 'sb1_share_codec.dart';

const String kShareBaseHost = 'https://songbook.igrek.dev';

@immutable
class ShareCreated {
  const ShareCreated({
    required this.type,
    required this.url,
    required this.sb1Code,
    required this.fallbackUrl,
    required this.contentHash,
    this.isDriveShortLink = false,
    this.driveFileId,
    this.fallbackReason,
  });

  /// `'song'` or `'playlist'`
  final String type;

  /// Primary share URL (`https://songbook.igrek.dev/s2/<fileId>` or
  /// `https://songbook.igrek.dev/s#SB1:...`).
  final String url;

  /// Self-contained `SB1:...` compressed share code (always available).
  final String sb1Code;

  /// Self-contained URL (`https://songbook.igrek.dev/s#SB1:...`).
  final String fallbackUrl;

  /// Deterministic SHA-256 content hash used for deduplication.
  final String contentHash;

  /// Whether [url] is backed by the user's Google Drive (`/s2/<fileId>`).
  final bool isDriveShortLink;

  final String? driveFileId;

  /// Optional note if Google Drive sharing was unavailable and fell back to `SB1:`.
  final String? fallbackReason;
}

@immutable
class SharedSongData {
  const SharedSongData({
    required this.title,
    this.artistDisplay = '',
    required this.content,
    this.chordsNotation = ChordsNotation.english,
    this.language,
    this.metadata = const {},
    this.catalogSongId,
    this.contentHash,
    this.isFromOfficialCatalog = false,
  });

  final String title;
  final String artistDisplay;
  final String content;
  final ChordsNotation chordsNotation;
  final String? language;
  final Map<String, Object?> metadata;
  final String? catalogSongId;
  final String? contentHash;
  final bool isFromOfficialCatalog;

  String? get strummingPattern => metadata['strumming_pattern'] as String?;
  int? get tempoBpm => (metadata['tempo_bpm'] as num?)?.toInt();
  String? get metre => metadata['metre'] as String?;
  String? get tabs => metadata['tabs'] as String?;

  String get effectiveContentHash =>
      contentHash ??
      Sb1ShareCodec.hashCustomSongFields(
        title: title,
        artist: artistDisplay.isEmpty ? null : artistDisplay,
        content: content,
        chordsNotation: chordsNotation,
        language: language,
        metadata: metadata,
      );

  CustomSong toCustomSong({required String id, int? nowMs}) {
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return CustomSong(
      id: id,
      title: title,
      artist: artistDisplay.isEmpty ? null : artistDisplay,
      content: content,
      createTimeMs: ts,
      updateTimeMs: ts,
      chordsNotation: chordsNotation,
      language: language,
      metadata: metadata,
      originalSongId: catalogSongId,
    );
  }

  factory SharedSongData.fromCatalogSong(Song song) {
    final ver = song.defaultVersion;
    final mergedMeta = <String, Object?>{
      ...song.metadata,
      if (ver != null) ...ver.metadata,
    };
    return SharedSongData(
      title: song.title,
      artistDisplay: song.artistsDisplay,
      content: ver?.content ?? '',
      chordsNotation: ver?.chordsNotation ?? ChordsNotation.english,
      language: ver?.language,
      metadata: mergedMeta,
      catalogSongId: song.id,
      isFromOfficialCatalog: true,
    );
  }

  factory SharedSongData.fromSb1Custom(Sb1CustomSongPayload payload) {
    return SharedSongData(
      title: payload.title,
      artistDisplay: payload.artist ?? '',
      content: payload.content,
      chordsNotation: payload.chordsNotation,
      language: payload.language,
      metadata: payload.metadata,
      contentHash: payload.contentHash,
      isFromOfficialCatalog: false,
    );
  }
}

@immutable
class ResolvedPlaylistEntry {
  const ResolvedPlaylistEntry({
    required this.type,
    this.song,
    this.catalogSongId,
    this.fallbackTitle,
    this.fallbackArtist,
    this.unavailable = false,
  });

  /// `'catalog'` or `'custom'`
  final String type;
  final SharedSongData? song;
  final String? catalogSongId;
  final String? fallbackTitle;
  final String? fallbackArtist;
  final bool unavailable;

  bool get isCatalog => type == 'catalog';
}

@immutable
class ResolvedSharedPlaylist {
  const ResolvedSharedPlaylist({
    required this.name,
    required this.entries,
    required this.contentHash,
  });

  final String name;
  final List<ResolvedPlaylistEntry> entries;
  final String contentHash;
}

@immutable
class ShareResolution {
  const ShareResolution({
    required this.type,
    this.song,
    this.playlist,
    this.isDriveBacked = false,
    this.isSelfContained = false,
  });

  /// `'song'` or `'playlist'`
  final String type;
  final SharedSongData? song;
  final ResolvedSharedPlaylist? playlist;
  final bool isDriveBacked;
  final bool isSelfContained;

  bool get isPlaylist => type == 'playlist' && playlist != null;
  bool get isSong => type == 'song' && song != null;
}

/// Stateless sharing engine:
/// - Encodes songs & playlists into deterministic compressed `SB1:` payloads.
/// - When signed into Google Drive, stores/reuses a public file in the user's
///   `Songbook/Shares/` folder and returns `https://songbook.igrek.dev/s2/<fileId>`.
/// - Reuses the exact same Drive file ID when content hash is unchanged.
/// - Gracefully falls back to `https://songbook.igrek.dev/s#SB1:...` when not
///   signed into Google Drive or if Drive public sharing fails.
/// - Resolves `/s2/<fileId>` via direct Drive fetch (native) or the stateless
///   `/api/v2/drive/public/{file_id}` CORS relay (Web PWA / fallback), and
///   decodes `/s#SB1:...` completely offline.
class ShareService {
  ShareService({
    required this.apiDio,
    required this.driveClient,
    Dio? rawDio,
  }) : _rawDio =
           rawDio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 20),
               followRedirects: true,
             ),
           );

  final Dio apiDio;
  final DriveBackupClient driveClient;
  final Dio _rawDio;

  Future<ShareCreated> _publishSb1({
    required String type,
    required String sb1Code,
    required String contentHash,
    required String filenameHint,
  }) async {
    final fallbackUrl = '$kShareBaseHost/s#$sb1Code';

    var signedIn = false;
    try {
      signedIn = await driveClient.isSignedIn();
    } catch (_) {
      signedIn = false;
    }

    if (signedIn) {
      try {
        final fileId = await driveClient.uploadOrReusePublicShare(
          sb1Payload: sb1Code,
          contentHash: contentHash,
          filenameHint: filenameHint,
          shareType: type,
          displayName: filenameHint,
        );
        if (fileId.isNotEmpty) {
          return ShareCreated(
            type: type,
            url: '$kShareBaseHost/s2/$fileId',
            sb1Code: sb1Code,
            fallbackUrl: fallbackUrl,
            contentHash: contentHash,
            isDriveShortLink: true,
            driveFileId: fileId,
          );
        }
      } catch (e) {
        return ShareCreated(
          type: type,
          url: fallbackUrl,
          sb1Code: sb1Code,
          fallbackUrl: fallbackUrl,
          contentHash: contentHash,
          isDriveShortLink: false,
          fallbackReason: e.toString(),
        );
      }
    }

    return ShareCreated(
      type: type,
      url: fallbackUrl,
      sb1Code: sb1Code,
      fallbackUrl: fallbackUrl,
      contentHash: contentHash,
      isDriveShortLink: false,
    );
  }

  /// Lists public Google Drive shares created by Songbook, enriching older
  /// share files lacking `appProperties` type/name metadata by decoding their
  /// `SB1:` payload when available.
  Future<List<DriveSharedResource>> listDriveSharedResources({
    List<Song> publicSongs = const [],
  }) async {
    final files = await driveClient.listPublicShareFiles();
    final publicById = {for (final s in publicSongs) s.id: s};
    final out = <DriveSharedResource>[];

    for (final file in files) {
      var shareType = (file.appProperties['songbook_share_type'] ?? '').trim();
      var displayName =
          (file.appProperties['songbook_share_name'] ?? '').trim();

      if (shareType.isEmpty || displayName.isEmpty) {
        try {
          final raw = (await driveClient.readDriveFile(file.id)).trim();
          if (raw.startsWith(Sb1ShareCodec.prefix)) {
            final decoded = Sb1ShareCodec.decode(raw);
            switch (decoded.kind) {
              case Sb1PayloadKind.playlist:
                if (shareType.isEmpty) shareType = 'playlist';
                if (displayName.isEmpty &&
                    (decoded.playlistName?.trim().isNotEmpty ?? false)) {
                  displayName = decoded.playlistName!.trim();
                }
              case Sb1PayloadKind.customSong:
                if (shareType.isEmpty) shareType = 'song';
                if (displayName.isEmpty &&
                    (decoded.customSong?.title.trim().isNotEmpty ?? false)) {
                  displayName = decoded.customSong!.title.trim();
                }
              case Sb1PayloadKind.publicSong:
                if (shareType.isEmpty) shareType = 'song';
                final catSong = publicById[decoded.catalogSongId ?? ''];
                if (displayName.isEmpty && catSong != null) {
                  displayName = catSong.title;
                }
            }
          }
        } catch (_) {
          // Keep filename fallback below.
        }
      }

      if (displayName.isEmpty) {
        displayName = _fallbackNameFromShareFilename(file.name);
      }
      if (shareType.isEmpty) {
        shareType = 'unknown';
      }

      out.add(
        DriveSharedResource(
          fileId: file.id,
          fileName: file.name,
          shareType: shareType,
          displayName: displayName,
          createdTime: file.createdTime ?? file.modifiedTime,
          modifiedTime: file.modifiedTime,
        ),
      );
    }
    return out;
  }

  Future<void> revokeDriveShare(String fileId) =>
      driveClient.revokePublicShare(fileId);

  static String _fallbackNameFromShareFilename(String filename) {
    var s = filename.trim();
    if (s.endsWith('.sb1')) {
      s = s.substring(0, s.length - 4);
    }
    s = s.replaceFirst(RegExp(r'_[a-fA-F0-9]{8,64}$'), '');
    s = s.replaceAll('_', ' ').trim();
    return s.isEmpty ? filename : s;
  }

  Future<ShareCreated> shareCustomSong(CustomSong song) async {
    final encoded = Sb1ShareCodec.encodeCustomSong(song);
    return _publishSb1(
      type: 'song',
      sb1Code: encoded.code,
      contentHash: encoded.contentHash,
      filenameHint: song.title,
    );
  }

  Future<ShareCreated> sharePublicSong(Song song) async {
    final encoded = Sb1ShareCodec.encodePublicSong(song);
    return _publishSb1(
      type: 'song',
      sb1Code: encoded.code,
      contentHash: encoded.contentHash,
      filenameHint: song.title,
    );
  }

  Future<ShareCreated> sharePlaylist(
    Playlist playlist, {
    required List<Song> publicSongs,
    required List<CustomSong> customSongs,
  }) async {
    final encoded = Sb1ShareCodec.encodePlaylist(
      playlist,
      publicSongs: publicSongs,
      customSongs: customSongs,
    );
    return _publishSb1(
      type: 'playlist',
      sb1Code: encoded.code,
      contentHash: encoded.contentHash,
      filenameHint: playlist.name,
    );
  }

  /// Resolves a public Google Drive `/s2/<fileId>` share without requiring the
  /// recipient to sign in to Google.
  Future<ShareResolution> resolveDriveShare(
    String fileId, {
    required List<Song> publicSongs,
  }) async {
    final trimmed = fileId.trim();
    if (!Sb1ShareCodec.driveFileIdRegex.hasMatch(trimmed)) {
      throw const FormatException('Invalid Google Drive share ID');
    }

    String? sb1Payload;

    // On native platforms, try direct public Google Drive download first
    // (zero load on songbook.igrek.dev).
    if (!kIsWeb) {
      try {
        final direct = await _rawDio.get<Object?>(
          'https://drive.google.com/uc',
          queryParameters: <String, Object?>{
            'export': 'download',
            'id': trimmed,
          },
          options: Options(responseType: ResponseType.plain),
        );
        final text = direct.data?.toString().trim() ?? '';
        if (text.startsWith(Sb1ShareCodec.prefix)) {
          sb1Payload = text;
        }
      } catch (_) {
        // Fall through to stateless relay.
      }
    }

    // On Web PWA (CORS) or native fallback, use the stateless server relay.
    if (sb1Payload == null) {
      final data = await runApiRequest(() async {
        final resp = await apiDio.get<Object?>(
          '/drive/public/${Uri.encodeComponent(trimmed)}',
        );
        if (resp.data is Map) {
          return (resp.data! as Map).map((k, v) => MapEntry(k.toString(), v));
        }
        return const <String, Object?>{};
      });
      final text = (data['payload'] as String?)?.trim() ?? '';
      if (!text.startsWith(Sb1ShareCodec.prefix)) {
        throw const ApiException(
          statusCode: 404,
          code: 'share_not_found',
          message: 'Shared item is unavailable or private.',
        );
      }
      sb1Payload = text;
    }

    return resolveSb1Payload(
      sb1Payload,
      publicSongs: publicSongs,
      isDriveBacked: true,
    );
  }

  /// Decodes an `SB1:...` payload locally (completely offline for custom songs
  /// and cached catalog songs; fetches missing catalog songs from `/catalog/songs/:id`).
  Future<ShareResolution> resolveSb1Payload(
    String sb1Code, {
    required List<Song> publicSongs,
    bool isDriveBacked = false,
  }) async {
    final decoded = Sb1ShareCodec.decode(sb1Code);
    final publicById = {for (final s in publicSongs) s.id: s};

    switch (decoded.kind) {
      case Sb1PayloadKind.publicSong:
        final songId = decoded.catalogSongId!;
        final catalogSong =
            publicById[songId] ?? await _fetchCatalogSongFallback(songId);
        if (catalogSong == null) {
          throw const ApiException(
            statusCode: 404,
            code: 'song_not_found',
            message: 'Official catalog song could not be found.',
          );
        }
        return ShareResolution(
          type: 'song',
          song: SharedSongData.fromCatalogSong(catalogSong),
          isDriveBacked: isDriveBacked,
          isSelfContained: !isDriveBacked,
        );

      case Sb1PayloadKind.customSong:
        return ShareResolution(
          type: 'song',
          song: SharedSongData.fromSb1Custom(decoded.customSong!),
          isDriveBacked: isDriveBacked,
          isSelfContained: !isDriveBacked,
        );

      case Sb1PayloadKind.playlist:
        final entries = <ResolvedPlaylistEntry>[];
        for (final item in decoded.playlistItems) {
          if (item.isCustom && item.customSong != null) {
            entries.add(
              ResolvedPlaylistEntry(
                type: 'custom',
                song: SharedSongData.fromSb1Custom(item.customSong!),
              ),
            );
          } else if (item.catalogSongId != null) {
            final songId = item.catalogSongId!;
            final pub =
                publicById[songId] ?? await _fetchCatalogSongFallback(songId);
            if (pub != null) {
              entries.add(
                ResolvedPlaylistEntry(
                  type: 'catalog',
                  song: SharedSongData.fromCatalogSong(pub),
                  catalogSongId: pub.id,
                ),
              );
            } else {
              entries.add(
                ResolvedPlaylistEntry(
                  type: 'catalog',
                  catalogSongId: songId,
                  fallbackTitle: item.fallbackTitle,
                  fallbackArtist: item.fallbackArtist,
                  unavailable: true,
                ),
              );
            }
          }
        }
        return ShareResolution(
          type: 'playlist',
          playlist: ResolvedSharedPlaylist(
            name: decoded.playlistName ?? 'Shared Playlist',
            entries: entries,
            contentHash: decoded.contentHash,
          ),
          isDriveBacked: isDriveBacked,
          isSelfContained: !isDriveBacked,
        );
    }
  }

  Future<Song?> _fetchCatalogSongFallback(String songId) async {
    try {
      final resp = await apiDio.get<Object?>(
        '/catalog/songs/${Uri.encodeComponent(songId)}',
      );
      if (resp.data is Map) {
        final map = (resp.data! as Map).map((k, v) => MapEntry(k.toString(), v));
        return Song.fromJson(map);
      }
    } catch (_) {
      // Offline or deleted catalog song.
    }
    return null;
  }
}

final shareServiceProvider = Provider<ShareService>((ref) {
  return ShareService(
    apiDio: ref.watch(songbookDioProvider),
    driveClient: ref.watch(driveBackupClientProvider),
  );
});

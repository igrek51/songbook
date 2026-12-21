import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../platform/platform_bridge.dart';
import '../catalog/library_controller.dart';

const String kGooglePlayMarketUrl = 'market://details?id=igrek.songbook';
const String kGooglePlayStoreUrl =
    'https://play.google.com/store/apps/details?id=igrek.songbook';

/// Minimum songs opened before the one-time automatic Google Play review sheet
/// can be requested.
const int kRatingMinSongsOpened = 5;

/// Minimum distinct "wow" milestones before the automatic Google Play review
/// sheet can be requested.
const int kRatingMinMilestones = 3;

/// Distinct user engagement milestones counted toward the in-app review trigger.
abstract final class RatingMilestones {
  static const String customSong = 'custom_song';
  static const String tuner = 'tuner';
  static const String chordDiagrams = 'chord_diagrams';
  static const String transposeOrAutoscroll = 'transpose_or_autoscroll';
  static const String playlistOrCast = 'playlist_or_cast';
}

/// Resolves to `true` only on Android `play` builds with Google Play In-App Review.
/// Always `false` on Web, Linux, iOS, and Android `foss` (F-Droid) builds.
final inAppReviewSupportedProvider = FutureProvider<bool>((ref) {
  return ref.watch(platformBridgeProvider).isInAppReviewSupported();
});

/// Checks whether the one-time automatic Google Play In-App Review flow is eligible.
bool isEligibleForAutoInAppReview(
  AppSettings settings, {
  required bool isSupported,
}) {
  if (!isSupported) return false;
  if (settings.ratingPromptShown) return false;
  if (settings.ratingSongsOpenedCount < kRatingMinSongsOpened) return false;
  final distinctMilestones = settings.ratingMilestones
      .map((m) => m.trim())
      .where((m) => m.isNotEmpty)
      .toSet();
  return distinctMilestones.length >= kRatingMinMilestones;
}

/// Marks the review prompt as shown (so automatic triggering only happens once)
/// and requests the official Android Google Play In-App Review system sheet.
Future<bool> triggerInAppReview(WidgetRef ref) async {
  unawaited(ref.read(libraryControllerProvider.notifier).markRatingPromptShown());
  return ref.read(platformBridgeProvider).requestInAppReview();
}

/// Opens the Songbook listing directly in the Google Play Store app (`market://`)
/// with an HTTPS Play Store fallback. Used for the manual Settings > About
/// "Rate the app" button so it never silently no-ops under Play's review quota.
Future<bool> openGooglePlayStoreRating(WidgetRef ref) async {
  unawaited(ref.read(libraryControllerProvider.notifier).markRatingPromptShown());
  final bridge = ref.read(platformBridgeProvider);
  final openedMarket = await bridge.openExternalUrl(kGooglePlayMarketUrl);
  if (openedMarket) return true;
  return bridge.openExternalUrl(kGooglePlayStoreUrl);
}

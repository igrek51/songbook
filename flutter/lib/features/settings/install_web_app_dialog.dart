import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../platform/client_info.dart';

const String kSongbookWebAppUrl = 'https://songbook.igrek.dev/app/';

/// Displays browser-aware instructions for installing the Songbook Web PWA.
Future<void> showInstallWebAppDialog(
  BuildContext context, {
  required WebInstallTarget target,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _InstallWebAppDialog(target: target),
  );
}

class _InstallGuide {
  const _InstallGuide({
    required this.target,
    required this.icon,
    required this.titleEn,
    required this.titlePl,
    required this.stepsEn,
    required this.stepsPl,
  });

  final WebInstallTarget target;
  final IconData icon;
  final String titleEn;
  final String titlePl;
  final List<String> stepsEn;
  final List<String> stepsPl;
}

const List<_InstallGuide> _kInstallGuides = <_InstallGuide>[
  _InstallGuide(
    target: WebInstallTarget.androidFirefox,
    icon: Icons.phone_android,
    titleEn: 'Android (Firefox)',
    titlePl: 'Android (Firefox)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Firefox.',
      'Tap the 3-dot menu.',
      'Tap More.',
      'Tap Add app to Home screen.',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w przeglądarce Firefox.',
      'Dotknij menu z 3 kropkami.',
      'Dotknij Więcej.',
      'Dotknij Dodaj aplikację do ekranu głównego.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.androidChrome,
    icon: Icons.phone_android,
    titleEn: 'Android (Chrome)',
    titlePl: 'Android (Chrome)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Chrome.',
      'Tap the 3-dot menu.',
      'Tap Install and create shortcut.',
      'Tap Install.',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w przeglądarce Chrome.',
      'Dotknij menu z 3 kropkami.',
      'Dotknij Zainstaluj i utwórz skrót.',
      'Dotknij Zainstaluj.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.iosSafari,
    icon: Icons.phone_iphone,
    titleEn: 'iOS & iPadOS (Safari)',
    titlePl: 'iOS i iPadOS (Safari)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Safari.',
      'Tap the Share button (square with upward arrow).',
      'Scroll down and tap Add to Home Screen.',
      'Tap Add in the top-right corner.',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w przeglądarce Safari.',
      'Dotknij przycisku Udostępnij (kwadrat ze strzałką w górę).',
      'Przewiń w dół i dotknij Dodaj do ekranu początkowego.',
      'Dotknij Dodaj w prawym górnym rogu.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.iosOther,
    icon: Icons.phone_iphone,
    titleEn: 'iOS & iPadOS (Other browser)',
    titlePl: 'iOS i iPadOS (inna przeglądarka)',
    stepsEn: [
      'Tap the Share button in your browser toolbar, or open songbook.igrek.dev/app in Safari.',
      'Scroll down and tap Add to Home Screen.',
      'Tap Add in the top-right corner.',
    ],
    stepsPl: [
      'Dotknij przycisku Udostępnij na pasku przeglądarki lub otwórz songbook.igrek.dev/app w Safari.',
      'Przewiń w dół i dotknij Dodaj do ekranu początkowego.',
      'Dotknij Dodaj w prawym górnym rogu.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.desktopChrome,
    icon: Icons.desktop_windows_outlined,
    titleEn: 'Desktop (Chrome / Edge)',
    titlePl: 'Komputer (Chrome / Edge)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Chrome or Edge.',
      'Click the Install icon on the right side of the address bar.',
      'Click Install to confirm.',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w przeglądarce Chrome lub Edge.',
      'Kliknij ikonę instalacji po prawej stronie paska adresu.',
      'Kliknij Zainstaluj, aby potwierdzić.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.desktopSafari,
    icon: Icons.desktop_mac_outlined,
    titleEn: 'Desktop (Safari on macOS)',
    titlePl: 'Komputer (Safari na macOS)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Safari.',
      'Click File in the menu bar.',
      'Click Add to Dock...',
      'Click Add.',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w przeglądarce Safari.',
      'Kliknij Plik na pasku menu.',
      'Kliknij Dodaj do Docka...',
      'Kliknij Dodaj.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.desktopFirefox,
    icon: Icons.desktop_windows_outlined,
    titleEn: 'Desktop (Firefox)',
    titlePl: 'Komputer (Firefox)',
    stepsEn: [
      'Firefox on Desktop does not support installing Web Apps natively.',
      'Bookmark songbook.igrek.dev/app for quick access, or open it in Chrome, Edge, or Safari (macOS) to install it as a standalone app.',
    ],
    stepsPl: [
      'Firefox na komputerze nie obsługuje natywnej instalacji aplikacji webowych.',
      'Dodaj songbook.igrek.dev/app do zakładek albo otwórz w Chrome, Edge lub Safari (macOS), aby zainstalować jako osobną aplikację.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.androidOther,
    icon: Icons.phone_android,
    titleEn: 'Android (Browser menu)',
    titlePl: 'Android (menu przeglądarki)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Chrome or Firefox for full install support.',
      'Or open your browser menu and look for "Install app" or "Add to Home screen".',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w Chrome lub Firefox, aby wygodnie zainstalować aplikację.',
      'Możesz też otworzyć menu przeglądarki i poszukać opcji „Zainstaluj aplikację” lub „Dodaj do ekranu głównego”.',
    ],
  ),
  _InstallGuide(
    target: WebInstallTarget.desktopOther,
    icon: Icons.computer_outlined,
    titleEn: 'Desktop (Browser)',
    titlePl: 'Komputer (przeglądarka)',
    stepsEn: [
      'Open songbook.igrek.dev/app in Chrome, Edge, or Safari (macOS) to install it as a standalone app.',
      'Or bookmark the page for quick offline access.',
    ],
    stepsPl: [
      'Otwórz songbook.igrek.dev/app w Chrome, Edge lub Safari (macOS), aby zainstalować jako osobną aplikację.',
      'Możesz też dodać stronę do zakładek, aby szybko otwierać ją offline.',
    ],
  ),
];

const List<WebInstallTarget> _kOtherGuidesOrder = <WebInstallTarget>[
  WebInstallTarget.androidFirefox,
  WebInstallTarget.androidChrome,
  WebInstallTarget.iosSafari,
  WebInstallTarget.desktopChrome,
  WebInstallTarget.desktopSafari,
  WebInstallTarget.desktopFirefox,
];

_InstallGuide _guideFor(WebInstallTarget target) {
  return _kInstallGuides.firstWhere((g) => g.target == target);
}

class _InstallWebAppDialog extends StatelessWidget {
  const _InstallWebAppDialog({required this.target});

  final WebInstallTarget target;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final primary = _guideFor(target);
    final isGeneric =
        target == WebInstallTarget.androidOther ||
        target == WebInstallTarget.desktopOther;
    final others = _kOtherGuidesOrder
        .where((t) => t != target)
        .map(_guideFor)
        .toList(growable: false);

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.install_mobile_outlined),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              s.t('Install as a Web App', 'Zainstaluj jako aplikację webową'),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GuideCard(
                guide: primary,
                highlighted: true,
                badgeLabel: isGeneric
                    ? null
                    : s.t('Detected', 'Wykryto'),
              ),
              const SizedBox(height: 12),
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const ValueKey<String>(
                    'install_web_app_other_browsers_tile',
                  ),
                  initiallyExpanded: isGeneric,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 4),
                  title: Text(
                    s.t(
                      'Other browsers & devices',
                      'Inne przeglądarki i urządzenia',
                    ),
                    style: theme.textTheme.titleSmall,
                  ),
                  children: [
                    for (final guide in others) ...[
                      _GuideCard(guide: guide, highlighted: false),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey<String>('install_web_app_copy_link_btn'),
          icon: const Icon(Icons.copy_outlined, size: 18),
          label: Text(s.t('Copy link', 'Kopiuj link')),
          onPressed: () {
            Clipboard.setData(const ClipboardData(text: kSongbookWebAppUrl));
            ScaffoldMessenger.maybeOf(context)
              ?..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    s.t(
                      'Copied $kSongbookWebAppUrl',
                      'Skopiowano $kSongbookWebAppUrl',
                    ),
                  ),
                ),
              );
          },
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.t('Close', 'Zamknij')),
        ),
      ],
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.guide,
    required this.highlighted,
    this.badgeLabel,
  });

  final _InstallGuide guide;
  final bool highlighted;
  final String? badgeLabel;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final steps = s.isPolish ? guide.stepsPl : guide.stepsEn;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highlighted
            ? cs.primaryContainer.withValues(alpha: 0.35)
            : cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlighted
              ? cs.primary.withValues(alpha: 0.45)
              : cs.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(guide.icon, size: 18, color: highlighted ? cs.primary : null),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.isPolish ? guide.titlePl : guide.titleEn,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (badgeLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeLabel!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

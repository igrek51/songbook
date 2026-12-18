import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/logging/app_log_buffer.dart';
import '../../l10n/app_strings.dart';
import 'secret_commander.dart';

/// Opens the interactive Secret Commands dialog and handles navigation actions
/// such as opening the Admin Panel or Session Logs viewer.
Future<void> showSecretCommandsDialog(BuildContext context) async {
  final action = await showDialog<String>(
    context: context,
    builder: (dialogContext) => const _SecretCommandsDialog(),
  );
  if (!context.mounted) return;
  if (action == 'admin') {
    unawaited(context.push(AppRoutes.admin));
  } else if (action == 'logs') {
    await showDialog<void>(
      context: context,
      builder: (_) => const _AppLogsDialog(),
    );
  }
}

class _SecretCommandsDialog extends ConsumerStatefulWidget {
  const _SecretCommandsDialog();

  @override
  ConsumerState<_SecretCommandsDialog> createState() =>
      _SecretCommandsDialogState();
}

class _SecretCommandsDialogState extends ConsumerState<_SecretCommandsDialog> {
  final TextEditingController _cmdCtrl = TextEditingController();
  final SecretCommander _commander = SecretCommander();
  String? _output;
  bool _isError = false;
  bool _running = false;

  @override
  void dispose() {
    _cmdCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final cmd = _cmdCtrl.text;
    setState(() => _running = true);
    final res = await _commander.execute(ref, cmd);
    if (!mounted) return;
    _cmdCtrl.clear();
    if (res.openAdminPanel) {
      Navigator.of(context).pop('admin');
      return;
    }
    if (res.openLogsViewer) {
      Navigator.of(context).pop('logs');
      return;
    }
    setState(() {
      _output = res.message;
      _isError = res.isError;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final displayOutput =
        _output ??
        s.t(
          'Type "help" to see available commands.',
          'Wpisz "help", aby zobaczyć dostępne komendy.',
        );
    return AlertDialog(
      title: Text(s.t('Secret Commands', 'Tajne komendy')),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  displayOutput,
                  style: TextStyle(
                    fontFamily: 'RobotoMono',
                    fontSize: 12,
                    color: _isError
                        ? colorScheme.error
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cmdCtrl,
              autofocus: true,
              enabled: !_running,
              decoration: InputDecoration(
                labelText: s.t('Command', 'Komenda'),
                hintText: 'help, udid, login <token>...',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => unawaited(_run()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.of(context).pop(),
          child: Text(s.closeLabel),
        ),
        FilledButton(
          onPressed: _running ? null : _run,
          child: Text(s.t('Run', 'Uruchom')),
        ),
      ],
    );
  }
}

class _AppLogsDialog extends StatefulWidget {
  const _AppLogsDialog();

  @override
  State<_AppLogsDialog> createState() => _AppLogsDialogState();
}

class _AppLogsDialogState extends State<_AppLogsDialog> {
  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final dump = AppLogBuffer.instance.dumpReversed();
    return AlertDialog(
      title: Text(s.t('Session Logs', 'Logi sesji')),
      content: SizedBox(
        width: 500,
        height: 320,
        child: SingleChildScrollView(
          child: SelectableText(
            dump,
            style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 12),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            AppLogBuffer.instance.clear();
            setState(() {});
          },
          child: Text(s.clearLabel),
        ),
        TextButton.icon(
          onPressed: () {
            unawaited(Clipboard.setData(ClipboardData(text: dump)));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.t('Logs copied to clipboard', 'Logi skopiowane do schowka'),
                ),
              ),
            );
          },
          icon: const Icon(Icons.copy, size: 16),
          label: Text(s.copyLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.closeLabel),
        ),
      ],
    );
  }
}

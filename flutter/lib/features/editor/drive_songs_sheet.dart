import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../settings/backup_service.dart';
import 'song_editor_screen.dart';

/// Opens a modal bottom sheet listing `.txt` / `.cho` / `.chordpro` song files
/// inside the user's visible `Songbook/` Google Drive folder so they can be
/// opened and saved in-place in [SongEditorScreen].
Future<void> showDriveSongsSheet(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const _DriveSongsSheet(),
  );
}

class _DriveSongsSheet extends ConsumerStatefulWidget {
  const _DriveSongsSheet();

  @override
  ConsumerState<_DriveSongsSheet> createState() => _DriveSongsSheetState();
}

class _DriveSongsSheetState extends ConsumerState<_DriveSongsSheet> {
  bool _loading = true;
  String? _error;
  List<DriveFileEntry> _files = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(driveBackupClientProvider);
      if (!client.isConfigured || !await client.isSignedIn()) {
        if (!mounted) return;
        final s = AppStrings.of(context);
        setState(() {
          _loading = false;
          _error = s.t(
            'Sign in to Google Drive in Settings -> Backup & Sync first.',
            'Najpierw zaloguj się na Dysk Google w Ustawieniach -> Kopia i synchronizacja.',
          );
        });
        return;
      }
      final files = await client.listDriveSongs();
      if (!mounted) return;
      setState(() {
        _files = files;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _openFile(DriveFileEntry entry) async {
    setState(() => _loading = true);
    try {
      final content = await ref
          .read(driveBackupClientProvider)
          .readDriveFile(entry.id);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      navigator.pop();
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => SongEditorScreen(
            driveFileId: entry.id,
            driveFileName: entry.name,
            initialDriveText: content,
            initialDriveModifiedTime: entry.modifiedTime,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _loading = false;
        _error = s.t(
          'Could not open "${entry.name}": $e',
          'Nie udało się otworzyć "${entry.name}": $e',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.add_to_drive),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.t(
                        'Google Drive · Songbook/',
                        'Dysk Google · Songbook/',
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: s.t('Refresh', 'Odśwież'),
                    icon: const Icon(Icons.refresh),
                    onPressed: _loading ? null : _load,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _error!,
                    style: TextStyle(color: colorScheme.error),
                  ),
                )
              else if (_files.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    s.t(
                      'No .txt / .cho / .chordpro songs found in your Songbook/ Drive folder yet.',
                      'Brak plików piosenek .txt / .cho / .chordpro w folderze Songbook/ na Dysku Google.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _files.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final file = _files[idx];
                      final modifiedAt = file.modifiedTime
                          ?.toLocal()
                          .toString()
                          .substring(0, 16);
                      return ListTile(
                        leading: const Icon(Icons.description_outlined),
                        title: Text(file.name),
                        subtitle: modifiedAt != null
                            ? Text(
                                s.t(
                                  'Modified $modifiedAt',
                                  'Zmodyfikowano $modifiedAt',
                                ),
                              )
                            : null,
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () => unawaited(_openFile(file)),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

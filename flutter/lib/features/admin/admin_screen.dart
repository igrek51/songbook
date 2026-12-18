import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../account/account_screens.dart';
import '../account/line_diff_view.dart';
import '../catalog/library_controller.dart';
import 'admin_service.dart';

/// Scoped Admin Panel for reviewing song proposals (with diff), editing catalog
/// songs/artists, and replying to user feedback threads.
class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  final TextEditingController _tokenCtrl = TextEditingController();
  bool _obscureToken = true;
  String? _loginError;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() => _loginError = null);
    try {
      await ref.read(adminAuthProvider.notifier).signIn(_tokenCtrl.text);
      if (!mounted) return;
      _tokenCtrl.clear();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loginError = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(adminAuthProvider);
    if (auth.isSignedIn) {
      return _AuthenticatedAdminView(tokenInfo: auth.tokenInfo!);
    }

    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('Admin Login', 'Logowanie administratora')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 48,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  s.t('Songbook Admin Panel', 'Panel administratora Songbook'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  s.t(
                    'Paste a scoped X-Auth-Token generated via manage.py create_admin_token. The Admin item stays hidden from the navigation drawer until signed in.',
                    'Wklej token X-Auth-Token wygenerowany przez manage.py create_admin_token. Pozycja Admin pozostaje ukryta w menu do momentu zalogowania.',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _tokenCtrl,
                  obscureText: _obscureToken,
                  enabled: !auth.isChecking,
                  decoration: InputDecoration(
                    labelText: s.t('Admin token', 'Token administratora'),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _obscureToken
                          ? s.t('Show token', 'Pokaż token')
                          : s.t('Hide token', 'Ukryj token'),
                      icon: Icon(
                        _obscureToken
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setState(() => _obscureToken = !_obscureToken),
                    ),
                  ),
                  onSubmitted: (_) => unawaited(_signIn()),
                ),
                if (_loginError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _loginError!,
                    style: TextStyle(color: colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: auth.isChecking ? null : _signIn,
                  icon: auth.isChecking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login),
                  label: Text(s.t('Sign in', 'Zaloguj')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthenticatedAdminView extends ConsumerStatefulWidget {
  const _AuthenticatedAdminView({required this.tokenInfo});

  final AdminTokenInfo tokenInfo;

  @override
  ConsumerState<_AuthenticatedAdminView> createState() =>
      _AuthenticatedAdminViewState();
}

class _AuthenticatedAdminViewState
    extends ConsumerState<_AuthenticatedAdminView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _loadingProposals = true;
  String? _proposalsError;
  List<AdminProposal> _proposals = const [];

  bool _loadingFeedback = true;
  String? _feedbackError;
  String? _feedbackStatusFilter = 'open';
  List<AdminFeedbackThreadSummary> _feedbackThreads = const [];

  final TextEditingController _catalogQueryCtrl = TextEditingController();
  String _catalogQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    unawaited(_loadProposals());
    unawaited(_loadFeedback());
  }

  @override
  void dispose() {
    _tabController.dispose();
    _catalogQueryCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProposals() async {
    setState(() {
      _loadingProposals = true;
      _proposalsError = null;
    });
    try {
      final list = await ref
          .read(adminServiceProvider)
          .listProposals(status: 'proposed');
      if (!mounted) return;
      setState(() {
        _proposals = list;
        _loadingProposals = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _proposalsError = e.toString();
        _loadingProposals = false;
      });
    }
  }

  int _feedbackRequestId = 0;

  Future<void> _loadFeedback() async {
    final requestId = ++_feedbackRequestId;
    setState(() {
      _loadingFeedback = true;
      _feedbackError = null;
    });
    try {
      final list = await ref
          .read(adminServiceProvider)
          .listFeedbackThreads(status: _feedbackStatusFilter);
      if (!mounted || requestId != _feedbackRequestId) return;
      setState(() {
        _feedbackThreads = list;
        _loadingFeedback = false;
      });
    } catch (e) {
      if (!mounted || requestId != _feedbackRequestId) return;
      setState(() {
        _feedbackError = e.toString();
        _loadingFeedback = false;
      });
    }
  }

  Future<void> _reviewProposal(AdminProposal proposal) async {
    final library = ref.read(libraryControllerProvider);
    final original = proposal.originalSongId == null
        ? null
        : library.publicSongs
              .where((s) => s.id == proposal.originalSongId)
              .firstOrNull;
    final acted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _AdminProposalReviewSheet(
        proposal: proposal,
        originalSong: original,
      ),
    );
    if (acted == true && mounted) {
      await _loadProposals();
    }
  }

  Future<void> _openAdminFeedbackThread(
    AdminFeedbackThreadSummary summary,
  ) async {
    final s = AppStrings.of(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _AdminFeedbackThreadScreen(
          threadId: summary.id,
          initialSubject: summary.subject ?? s.t('Feedback thread', 'Wątek zgłoszenia'),
        ),
      ),
    );
    if (!mounted) return;
    await _loadFeedback();
  }

  Future<void> _editCatalogSong(Song song) async {
    final s = AppStrings.of(context);
    final outcome = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _AdminEditSongDialog(song: song),
    );
    if ((outcome == 'updated' || outcome == 'deleted') && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            outcome == 'deleted'
                ? s.t(
                    'Deleted "${song.title}" from server',
                    'Usunięto "${song.title}" z serwera',
                  )
                : s.t(
                    'Updated "${song.title}" on server',
                    'Zaktualizowano "${song.title}" na serwerze',
                  ),
          ),
        ),
      );
      unawaited(ref.read(libraryControllerProvider.notifier).syncCatalog());
    }
  }

  Future<void> _addArtistDialog() async {
    final s = AppStrings.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _SingleFieldDialog(
        title: s.t('Add catalog artist', 'Dodaj artystę do katalogu'),
        label: s.t('Artist name', 'Nazwa artysty'),
        confirmLabel: s.createLabel,
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final created = await ref
          .read(adminServiceProvider)
          .createArtist(name.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Created artist "${created.name}"',
                'Utworzono artystę "${created.name}"',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                'Failed to create artist: $e',
                'Nie udało się utworzyć artysty: $e',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final info = widget.tokenInfo;
    final colorScheme = Theme.of(context).colorScheme;
    final scopesText = info.scopes.isEmpty
        ? s.t('none', 'brak')
        : info.scopes.join(', ');

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('Admin Panel', 'Panel admina')),
        actions: [
          IconButton(
            tooltip: s.t('Refresh', 'Odśwież'),
            icon: const Icon(Icons.refresh),
            onPressed: () {
              unawaited(_loadProposals());
              unawaited(_loadFeedback());
            },
          ),
          IconButton(
            tooltip: s.t('Sign out', 'Wyloguj'),
            icon: const Icon(Icons.logout),
            onPressed: () =>
                unawaited(ref.read(adminAuthProvider.notifier).signOut()),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              text: s.t(
                'Proposals (${_proposals.length})',
                'Propozycje (${_proposals.length})',
              ),
            ),
            Tab(text: s.t('Catalog', 'Katalog')),
            Tab(
              text: s.t(
                'Feedback (${_feedbackThreads.length})',
                'Zgłoszenia (${_feedbackThreads.length})',
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.t(
                        'Token "${info.name}" · scopes: $scopesText',
                        'Token "${info.name}" · uprawnienia: $scopesText',
                      ),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildProposalsTab(colorScheme),
                _buildCatalogTab(colorScheme),
                _buildFeedbackTab(colorScheme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProposalsTab(ColorScheme colorScheme) {
    final s = AppStrings.of(context);
    if (_loadingProposals) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_proposalsError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_proposalsError!, textAlign: TextAlign.center),
        ),
      );
    }
    if (_proposals.isEmpty) {
      return Center(
        child: Text(
          s.t(
            'No pending song proposals in the queue.',
            'Brak oczekujących propozycji w kolejce.',
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: _proposals.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, idx) {
        final p = _proposals[idx];
        return ListTile(
          leading: Icon(
            p.originalSongId != null
                ? Icons.difference_outlined
                : Icons.queue_music_outlined,
            color: colorScheme.primary,
          ),
          title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              if (p.artist != null && p.artist!.isNotEmpty) p.artist!,
              if (p.language != null && p.language!.isNotEmpty)
                p.language!.toUpperCase(),
              if (p.originalSongId != null) s.t('Update', 'Poprawka'),
              if (p.submittedAt != null) formatShortDateTime(p.submittedAt),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(_reviewProposal(p)),
        );
      },
    );
  }

  Widget _buildCatalogTab(ColorScheme colorScheme) {
    final s = AppStrings.of(context);
    final songs = ref.watch(libraryControllerProvider).publicSongs;
    final query = _catalogQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? songs.take(60).toList()
        : songs
              .where(
                (song) =>
                    song.title.toLowerCase().contains(query) ||
                    song.artistsDisplay.toLowerCase().contains(query),
              )
              .take(60)
              .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _catalogQueryCtrl,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: s.t(
                      'Filter catalog songs to edit...',
                      'Filtruj piosenki katalogu do edycji...',
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _catalogQuery = v),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _addArtistDialog,
                icon: const Icon(Icons.person_add_outlined, size: 18),
                label: Text(s.t('Artist', 'Artysta')),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, idx) {
              final song = filtered[idx];
              return ListTile(
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (song.artistsDisplay.isNotEmpty) song.artistsDisplay,
                    if (song.rank != null)
                      s.t('Rank ${song.rank}', 'Ranking ${song.rank}'),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: s.t('Edit song', 'Edytuj piosenkę'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => unawaited(_editCatalogSong(song)),
                ),
                onTap: () => unawaited(_editCatalogSong(song)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFeedbackTab(ColorScheme colorScheme) {
    final s = AppStrings.of(context);
    final filterBar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Wrap(
        spacing: 8,
        children: [
          for (final entry in [
            ('open', s.t('Open', 'Otwarte')),
            ('closed', s.t('Closed', 'Zamknięte')),
            (null, s.t('All', 'Wszystkie')),
          ])
            ChoiceChip(
              label: Text(entry.$2),
              selected: _feedbackStatusFilter == entry.$1,
              onSelected: (_) {
                if (_feedbackStatusFilter == entry.$1) return;
                setState(() => _feedbackStatusFilter = entry.$1);
                unawaited(_loadFeedback());
              },
            ),
        ],
      ),
    );
    if (_loadingFeedback) {
      return Column(
        children: [
          filterBar,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    if (_feedbackError != null) {
      return Column(
        children: [
          filterBar,
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_feedbackError!, textAlign: TextAlign.center),
              ),
            ),
          ),
        ],
      );
    }
    if (_feedbackThreads.isEmpty) {
      final emptyText = switch (_feedbackStatusFilter) {
        null => s.t('No feedback threads.', 'Brak wątków zgłoszeń.'),
        'open' => s.t(
          'No open feedback threads.',
          'Brak otwartych wątków zgłoszeń.',
        ),
        'closed' => s.t(
          'No closed feedback threads.',
          'Brak zamkniętych wątków zgłoszeń.',
        ),
        _ => s.t(
          'No $_feedbackStatusFilter feedback threads.',
          'Brak wątków zgłoszeń ($_feedbackStatusFilter).',
        ),
      };
      return Column(
        children: [
          filterBar,
          Expanded(child: Center(child: Text(emptyText))),
        ],
      );
    }
    return Column(
      children: [
        filterBar,
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: _feedbackThreads.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, idx) {
              final t = _feedbackThreads[idx];
              return ListTile(
                leading: Badge(
                  isLabelVisible: t.unreadCount > 0,
                  label: Text('${t.unreadCount}'),
                  child: const Icon(Icons.forum_outlined),
                ),
                title: Text(
                  t.subject?.isNotEmpty == true
                      ? t.subject!
                      : s.t('Feedback thread', 'Wątek zgłoszenia'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  t.lastMessagePreview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  formatShortDateTime(t.lastMessageAt),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => unawaited(_openAdminFeedbackThread(t)),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AdminProposalReviewSheet extends ConsumerStatefulWidget {
  const _AdminProposalReviewSheet({
    required this.proposal,
    this.originalSong,
  });

  final AdminProposal proposal;
  final Song? originalSong;

  @override
  ConsumerState<_AdminProposalReviewSheet> createState() =>
      _AdminProposalReviewSheetState();
}

class _AdminProposalReviewSheetState
    extends ConsumerState<_AdminProposalReviewSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _langCtrl;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.proposal.title);
    _artistCtrl = TextEditingController(text: widget.proposal.artist ?? '');
    _langCtrl = TextEditingController(text: widget.proposal.language ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _langCtrl.dispose();
    super.dispose();
  }

  Future<void> _runAction(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final p = widget.proposal;
    final originalContent = widget.originalSong?.defaultVersion?.content;
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (context, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              s.t('Review Proposal', 'Przegląd propozycji'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _titleCtrl,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: s.t('Title override', 'Nadpisany tytuł'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _artistCtrl,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: s.t('Artist', 'Artysta'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _langCtrl,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: s.t('Lang', 'Język'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (originalContent != null) ...[
              Text(
                s.t(
                  'Diff vs "${widget.originalSong!.title}"',
                  'Zmiany względem "${widget.originalSong!.title}"',
                ),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              LineDiffView(
                oldText: originalContent,
                newText: p.content,
                maxHeight: 280,
              ),
            ] else ...[
              Text(
                s.t('Proposed lyrics & chords', 'Proponowany tekst i chwyty'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 280),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    p.content,
                    style: const TextStyle(
                      fontFamily: 'RobotoMono',
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: colorScheme.error)),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _runAction(
                          () => ref
                              .read(adminServiceProvider)
                              .deleteProposal(p.id),
                        ),
                  icon: Icon(Icons.delete_outline, color: colorScheme.error),
                  label: Text(
                    s.deleteLabel,
                    style: TextStyle(color: colorScheme.error),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _runAction(
                          () => ref
                              .read(adminServiceProvider)
                              .rejectProposal(p.id),
                        ),
                  icon: const Icon(Icons.close),
                  label: Text(s.t('Reject', 'Odrzuć')),
                ),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _runAction(
                          () => ref
                              .read(adminServiceProvider)
                              .approveProposal(
                                p.id,
                                title: _titleCtrl.text.trim().isEmpty
                                    ? null
                                    : _titleCtrl.text.trim(),
                                artist: _artistCtrl.text.trim().isEmpty
                                    ? null
                                    : _artistCtrl.text.trim(),
                                language: _langCtrl.text.trim().isEmpty
                                    ? null
                                    : _langCtrl.text.trim().toLowerCase(),
                              ),
                        ),
                  icon: const Icon(Icons.check),
                  label: Text(s.t('Approve', 'Zatwierdź')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Launches the full Admin Catalog Song editor dialog (title, rank, language,
/// lyrics/chords content, and song deletion). Returns `true` if mutated.
Future<bool?> showAdminEditSongDialog(BuildContext context, Song song) async {
  final outcome = await showDialog<String>(
    context: context,
    builder: (dialogContext) => _AdminEditSongDialog(song: song),
  );
  return outcome == 'updated' || outcome == 'deleted';
}

class _AdminEditSongDialog extends ConsumerStatefulWidget {
  const _AdminEditSongDialog({required this.song});

  final Song song;

  @override
  ConsumerState<_AdminEditSongDialog> createState() =>
      _AdminEditSongDialogState();
}

class _AdminEditSongDialogState extends ConsumerState<_AdminEditSongDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _rankCtrl;
  late final TextEditingController _langCtrl;
  late final TextEditingController _contentCtrl;
  int? _key;
  int? _capo;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ver = widget.song.defaultVersion;
    _titleCtrl = TextEditingController(text: widget.song.title);
    _rankCtrl = TextEditingController(text: widget.song.rank?.toString() ?? '');
    _langCtrl = TextEditingController(text: ver?.language ?? '');
    _contentCtrl = TextEditingController(text: ver?.content ?? '');
    _key = ver?.key ?? widget.song.key;
    _capo = ver?.capo ?? widget.song.capo;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _rankCtrl.dispose();
    _langCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = AppStrings.of(context);
    final trimmedTitle = _titleCtrl.text.trim();
    if (trimmedTitle.isEmpty) {
      setState(
        () => _error = s.t('Title cannot be empty.', 'Tytuł nie może być pusty.'),
      );
      return;
    }
    final rawRank = _rankCtrl.text.trim().replaceAll(',', '.');
    double? rank;
    if (rawRank.isNotEmpty) {
      rank = double.tryParse(rawRank);
      if (rank == null) {
        setState(
          () => _error = s.t(
            'Rank must be a valid number.',
            'Ranking musi być poprawną liczbą.',
          ),
        );
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ver = widget.song.defaultVersion;
      final editedContent = _contentCtrl.text;
      final editedLang = _langCtrl.text.trim().toLowerCase();
      final initialKey = ver?.key ?? widget.song.key;
      final initialCapo = ver?.capo ?? widget.song.capo;
      final metaChanged = _key != initialKey || _capo != initialCapo;

      List<Map<String, Object?>>? versionsPayload;
      if (ver != null &&
          (editedContent != ver.content ||
              editedLang != (ver.language ?? '') ||
              metaChanged)) {
        final nextMeta = Map<String, Object?>.of(ver.metadata);
        if (_key != null && _key! >= 0 && _key! <= 11) {
          nextMeta['key'] = _key;
        } else {
          nextMeta.remove('key');
        }
        if (_capo != null && _capo! >= 1 && _capo! <= 12) {
          nextMeta['capo'] = _capo;
        } else {
          nextMeta.remove('capo');
        }
        versionsPayload = [
          for (final v in widget.song.versions)
            if (v.id == ver.id)
              {
                'id': v.id,
                'version_number': v.versionNumber,
                'is_default': v.isDefault,
                'content': editedContent,
                if (editedLang.isNotEmpty) 'language': editedLang,
                'metadata': nextMeta,
              }
            else
              {
                'id': v.id,
                'version_number': v.versionNumber,
                'is_default': v.isDefault,
                'content': v.content,
                if (v.language != null) 'language': v.language,
                'metadata': v.metadata,
              },
        ];
      }

      await ref
          .read(adminServiceProvider)
          .updateSong(
            widget.song.id,
            title: trimmedTitle,
            rank: rank,
            versions: versionsPayload,
          );
      if (!mounted) return;
      Navigator.of(context).pop('updated');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _deleteSong() async {
    final s = AppStrings.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          s.t('Delete catalog song?', 'Usunąć piosenkę z katalogu?'),
        ),
        content: Text(
          s.t(
            'Permanently delete "${widget.song.title}" from the public catalog?',
            'Czy na pewno trwale usunąć "${widget.song.title}" z publicznego katalogu?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.deleteLabel),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(adminServiceProvider).deleteSong(widget.song.id);
      if (!mounted) return;
      Navigator.of(context).pop('deleted');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(s.t('Edit Catalog Song', 'Edytuj piosenkę katalogu')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: s.t('Title', 'Tytuł'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rankCtrl,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: s.t('Rank', 'Ranking'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _langCtrl,
                      enabled: !_saving,
                      decoration: InputDecoration(
                        labelText: s.t('Language', 'Język'),
                        hintText: s.t('en', 'pl'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (ctx) {
                  final libSettings = ref
                      .read(libraryControllerProvider)
                      .settings;
                  return Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          initialValue: _key,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: s.t('Key', 'Tonacja'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(s.t('Auto', 'Auto')),
                            ),
                            for (var i = 0; i < 12; i++)
                              DropdownMenuItem<int?>(
                                value: i,
                                child: Text(
                                  ChordNames.formatMajorKeyPair(
                                    libSettings.chordsNotation,
                                    MajorKey.fromTonic(i),
                                    forceSharps: libSettings.forceSharpNotes,
                                  ),
                                ),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _key = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          initialValue: _capo,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: s.t('Capo', 'Kapodaster'),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(s.t('None', 'Brak')),
                            ),
                            for (var fret = 1; fret <= 12; fret++)
                              DropdownMenuItem<int?>(
                                value: fret,
                                child: Text(s.t('Fret $fret', 'Próg $fret')),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _capo = v),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _contentCtrl,
                enabled: !_saving,
                maxLines: 10,
                style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 13),
                decoration: InputDecoration(
                  labelText: s.t(
                    'Lyrics & Chords (default version)',
                    'Tekst i chwyty (wersja domyślna)',
                  ),
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _saving ? null : _deleteSong,
          icon: Icon(Icons.delete_outline, color: colorScheme.error, size: 18),
          label: Text(s.deleteLabel, style: TextStyle(color: colorScheme.error)),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(s.saveLabel),
        ),
      ],
    );
  }
}

class _AdminFeedbackThreadScreen extends ConsumerStatefulWidget {
  const _AdminFeedbackThreadScreen({
    required this.threadId,
    required this.initialSubject,
  });

  final String threadId;
  final String initialSubject;

  @override
  ConsumerState<_AdminFeedbackThreadScreen> createState() =>
      _AdminFeedbackThreadScreenState();
}

class _AdminFeedbackThreadScreenState
    extends ConsumerState<_AdminFeedbackThreadScreen> {
  final TextEditingController _replyCtrl = TextEditingController();
  AdminFeedbackThread? _thread;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final thread = await ref
          .read(adminServiceProvider)
          .getFeedbackThread(widget.threadId);
      if (!mounted) return;
      setState(() {
        _thread = thread;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _reply() async {
    final s = AppStrings.of(context);
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref
          .read(adminServiceProvider)
          .replyFeedbackThread(widget.threadId, text);
      if (!mounted) return;
      _replyCtrl.clear();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('Reply failed: $e', 'Nie udało się wysłać odpowiedzi: $e'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _closeThread() async {
    final s = AppStrings.of(context);
    try {
      await ref.read(adminServiceProvider).closeFeedbackThread(widget.threadId);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t('Close failed: $e', 'Nie udało się zamknąć wątku: $e'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final thread = _thread;
    return Scaffold(
      appBar: AppBar(
        title: Text(thread?.subject ?? widget.initialSubject),
        actions: [
          if (thread != null && !thread.isClosed)
            TextButton(
              onPressed: _closeThread,
              child: Text(s.t('Close thread', 'Zamknij wątek')),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: thread?.messages.length ?? 0,
                    itemBuilder: (context, idx) {
                      final msg = thread!.messages[idx];
                      final isAdmin = msg.isFromAdmin;
                      return Align(
                        alignment: isAdmin
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 420),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isAdmin
                                ? colorScheme.primaryContainer
                                : colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isAdmin
                                    ? s.t('Admin', 'Admin')
                                    : s.t('User', 'Użytkownik'),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(msg.body),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (thread != null && !thread.isClosed)
                  SafeArea(
                    top: false,
                    child: Material(
                      color: colorScheme.surfaceContainerLow,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _replyCtrl,
                                minLines: 1,
                                maxLines: 4,
                                decoration: InputDecoration(
                                  hintText: s.t(
                                    'Reply as admin...',
                                    'Odpowiedz jako admin...',
                                  ),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: s.t(
                                'Send admin reply',
                                'Wyślij odpowiedź admina',
                              ),
                              onPressed: _sending ? null : _reply,
                              icon: const Icon(Icons.send),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _SingleFieldDialog extends StatefulWidget {
  const _SingleFieldDialog({
    required this.title,
    required this.label,
    required this.confirmLabel,
  });

  final String title;
  final String label;
  final String confirmLabel;

  @override
  State<_SingleFieldDialog> createState() => _SingleFieldDialogState();
}

class _SingleFieldDialogState extends State<_SingleFieldDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

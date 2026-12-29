import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/error_feedback.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../../core/storage/storage_providers.dart';
import '../../l10n/app_strings.dart';
import '../../platform/client_info.dart';
import '../catalog/library_controller.dart';
import '../catalog/song_actions.dart';
import '../catalog/string_simplifier.dart';
import 'account_models.dart';
import 'account_service.dart';
import 'line_diff_view.dart';

String _normalizeCatalogMatchKey(String value) {
  return StringSimplifier.simplify(
    value.trim().replaceAll(RegExp(r'\s+'), ' '),
  );
}

/// Checks only the official public catalog (ignoring local My Songs) to see if
/// a song with the same normalized title and artist already exists.
Song? findOfficialCatalogSongMatch(
  List<Song> publicSongs, {
  required String title,
  required String artist,
}) {
  final normTitle = _normalizeCatalogMatchKey(title);
  final normArtist = _normalizeCatalogMatchKey(artist);
  if (normTitle.isEmpty || normArtist.isEmpty) return null;
  final artistParts = artist
      .split(',')
      .map(_normalizeCatalogMatchKey)
      .where((p) => p.isNotEmpty)
      .toSet();
  for (final song in publicSongs) {
    if (_normalizeCatalogMatchKey(song.title) != normTitle) continue;
    if (_normalizeCatalogMatchKey(song.artistsDisplay) == normArtist) {
      return song;
    }
    for (final a in song.artists) {
      final normA = _normalizeCatalogMatchKey(a.name);
      if (normA == normArtist || artistParts.contains(normA)) {
        return song;
      }
    }
  }
  return null;
}

({String title, String artist}) parseInitialSongRequestQuery(String? query) {
  final trimmed = (query ?? '').trim();
  if (trimmed.isEmpty) return (title: '', artist: '');
  final sep = trimmed.indexOf(' - ');
  if (sep > 0 && sep + 3 < trimmed.length) {
    return (
      artist: trimmed.substring(0, sep).trim(),
      title: trimmed.substring(sep + 3).trim(),
    );
  }
  return (title: trimmed, artist: '');
}

String formatShortDateTime(DateTime? dt) {
  if (dt == null) return '';
  final local = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

/// Feedback screen showing the anonymous 2-way Inbox and allowing users to send
/// feedback messages or bug reports.
class FeedbackInboxScreen extends ConsumerStatefulWidget {
  const FeedbackInboxScreen({super.key});

  @override
  ConsumerState<FeedbackInboxScreen> createState() =>
      _FeedbackInboxScreenState();
}

class _FeedbackInboxScreenState extends ConsumerState<FeedbackInboxScreen> {
  bool _loadingInbox = true;
  String? _inboxError;
  List<FeedbackThreadSummary> _threads = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadInbox());
  }

  Future<void> _loadInbox() async {
    setState(() {
      _loadingInbox = true;
      _inboxError = null;
    });
    try {
      final page = await ref
          .read(accountServiceProvider)
          .listFeedbackThreads();
      if (!mounted) return;
      setState(() {
        _threads = page.threads;
        _loadingInbox = false;
      });
      ref
          .read(unreadFeedbackCountProvider.notifier)
          .setCount(page.unreadTotal);
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _inboxError = _formatAccountError(s, e);
        _loadingInbox = false;
      });
    }
  }

  Future<void> _openNewThreadDialog() async {
    final created = await showDialog<FeedbackThread>(
      context: context,
      builder: (dialogContext) => const _NewFeedbackThreadDialog(),
    );
    if (created == null || !mounted) return;
    await _loadInbox();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _FeedbackThreadDetailScreen(threadId: created.id),
      ),
    );
    if (!mounted) return;
    await _loadInbox();
  }

  Future<void> _openThread(FeedbackThreadSummary summary) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _FeedbackThreadDetailScreen(
          threadId: summary.id,
          initialSubject: summary.subject,
        ),
      ),
    );
    if (!mounted) return;
    await _loadInbox();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.t('Feedback', 'Kontakt')),
        actions: [
          IconButton(
            tooltip: s.t('Refresh', 'Odśwież'),
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_loadInbox()),
          ),
        ],
      ),
      body: _buildInboxBody(colorScheme),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewThreadDialog,
        icon: const Icon(Icons.edit_outlined),
        label: Text(s.t('New message', 'Nowa wiadomość')),
      ),
    );
  }

  Widget _buildInboxBody(ColorScheme colorScheme) {
    final s = AppStrings.of(context);
    if (_loadingInbox) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_inboxError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 44,
                color: colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                s.t('Could not load inbox', 'Nie udało się wczytać wiadomości'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                _inboxError!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _loadInbox,
                icon: const Icon(Icons.refresh),
                label: Text(s.retryLabel),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Material(
          color: colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.t(
                      'Messages are anonymous. No email needed. Replies arrive right here and inactive threads are automatically deleted after 90 days.',
                      'Wiadomości są anonimowe. Bez podawania e-maila. Odpowiedzi pojawiają się tutaj, a nieaktywne wątki są automatycznie usuwane po 90 dniach.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadInbox,
            child: _threads.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.forum_outlined,
                                  size: 48,
                                  color: colorScheme.outline,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  s.t('No conversations yet', 'Brak rozmów'),
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  s.t(
                                    'Report a bug or send anonymous feedback. You can read replies right here.',
                                    'Zgłoś błąd lub wyślij anonimową opinię. Odpowiedzi przeczytasz tutaj.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 84),
                    itemCount: _threads.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final thread = _threads[idx];
                      return ListTile(
                        leading: Badge(
                          isLabelVisible: thread.unreadCount > 0,
                          label: Text('${thread.unreadCount}'),
                          child: Icon(
                            thread.isClosed
                                ? Icons.mark_chat_read_outlined
                                : Icons.chat_bubble_outline,
                            color: thread.unreadCount > 0
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                        title: Text(
                          thread.subject.isEmpty
                              ? _categoryLabel(s, thread.category)
                              : thread.subject,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: thread.unreadCount > 0
                              ? const TextStyle(fontWeight: FontWeight.w600)
                              : null,
                        ),
                        subtitle: Text(
                          thread.lastMessagePreview?.isNotEmpty == true
                              ? thread.lastMessagePreview!
                              : '${_categoryLabel(s, thread.category)} · ${_threadStatusLabel(s, thread.status)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              formatShortDateTime(
                                thread.updatedAt ?? thread.createdAt,
                              ),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            if (thread.isClosed)
                              Text(
                                s.t('Closed', 'Zamknięty'),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: colorScheme.outline),
                              ),
                          ],
                        ),
                        onTap: () => unawaited(_openThread(thread)),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

/// Two-tab screen for "My Proposals" (full song submissions/edits) and
/// "My Requests" (missing song requests by title & artist).
class MyProposalsScreen extends ConsumerStatefulWidget {
  const MyProposalsScreen({
    super.key,
    this.initialTab = 0,
    this.autoOpenRequestDialog = false,
    this.initialRequestQuery,
  });

  final int initialTab;
  final bool autoOpenRequestDialog;
  final String? initialRequestQuery;

  @override
  ConsumerState<MyProposalsScreen> createState() => _MyProposalsScreenState();
}

class _MyProposalsScreenState extends ConsumerState<MyProposalsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _loadingProposals = true;
  String? _proposalsError;
  List<SongProposal> _proposals = const [];

  bool _loadingRequests = true;
  String? _requestsError;
  List<MissingSongRequest> _requests = const [];

  bool _autoOpened = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    )..addListener(_onTabChanged);
    unawaited(_loadProposals());
    unawaited(_loadRequests());
    if (widget.autoOpenRequestDialog) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _autoOpened) return;
        _autoOpened = true;
        unawaited(
          _openRequestMissingSongDialog(
            initialQuery: widget.initialRequestQuery,
          ),
        );
      });
    }
  }

  void _onTabChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadProposals() async {
    setState(() {
      _loadingProposals = true;
      _proposalsError = null;
    });
    try {
      final page = await ref.read(accountServiceProvider).listMyProposals();
      unawaited(
        saveCachedProposalHashes(
          ref.read(secureKvStoreProvider),
          page.proposals.map((p) => p.contentHash),
        ),
      );
      if (!mounted) return;
      setState(() {
        _proposals = page.proposals;
        _loadingProposals = false;
      });
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _proposalsError = _formatAccountError(s, e);
        _loadingProposals = false;
      });
    }
  }

  Future<void> _loadRequests() async {
    setState(() {
      _loadingRequests = true;
      _requestsError = null;
    });
    try {
      final page = await ref.read(accountServiceProvider).listMySongRequests();
      if (!mounted) return;
      setState(() {
        _requests = page.requests;
        _loadingRequests = false;
      });
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _requestsError = _formatAccountError(s, e);
        _loadingRequests = false;
      });
    }
  }

  Future<void> _openRequestMissingSongDialog({String? initialQuery}) async {
    final created = await showDialog<MissingSongRequest>(
      context: context,
      builder: (dialogContext) =>
          _RequestMissingSongDialog(initialQuery: initialQuery),
    );
    if (created == null || !mounted) return;
    if (_tabController.index != 1) {
      _tabController.animateTo(1);
    }
    unawaited(_loadRequests());
    await _showRequestThankYouDialog(created);
  }

  Future<void> _showRequestThankYouDialog(MissingSongRequest req) async {
    final s = AppStrings.of(context);
    final router = ref.read(appRouterProvider);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.check_circle_outline,
          size: 36,
          color: Theme.of(dialogContext).colorScheme.primary,
        ),
        title: Text(
          s.t('Thank you for your request!', 'Dziękujemy za prośbę!'),
        ),
        content: Text(
          s.t(
            'Your request for "${req.title}" by ${req.artist} has been saved.\n\n'
                'Want to play it sooner? We recommend adding it to My Songs on your own. '
                'You can also use AI tools to quickly prepare the lyrics and chords, and propose it to the catalog later.',
            'Twoja prośba o piosenkę "${req.title}" (${req.artist}) została zapisana.\n\n'
                'Chcesz zagrać ją szybciej? Zachęcamy do samodzielnego dodania jej we Własnych. '
                'Możesz też użyć narzędzi AI, aby szybko przygotować tekst z akordami, a później zaproponować piosenkę do katalogu.',
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(router.push('${AppRoutes.editor}/new'));
            },
            icon: const Icon(Icons.add, size: 18),
            label: Text(s.t('Add song myself', 'Dodaj samodzielnie')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.okLabel),
          ),
        ],
      ),
    );
  }

  void _showProposalDetails(SongProposal proposal) {
    final library = ref.read(libraryControllerProvider);
    final original = proposal.originalSongId == null
        ? null
        : library.publicSongs
              .where((s) => s.id == proposal.originalSongId)
              .firstOrNull;
    final originalContent = original?.defaultVersion?.content;

    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            maxChildSize: 0.94,
            builder: (context, scrollCtrl) {
              final s = AppStrings.of(context);
              final theme = Theme.of(context);
              final colorScheme = theme.colorScheme;
              return ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          proposal.title,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      _ProposalStatusChip(status: proposal.status),
                    ],
                  ),
                  if (proposal.artist.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        proposal.artist,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (proposal.language != null &&
                          proposal.language!.isNotEmpty)
                        Chip(
                          label: Text(
                            s.t(
                              'Lang: ${proposal.language!.toUpperCase()}',
                              'Język: ${proposal.language!.toUpperCase()}',
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (proposal.createdAt != null)
                        Chip(
                          label: Text(formatShortDateTime(proposal.createdAt)),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  if (proposal.reviewerNote != null &&
                      proposal.reviewerNote!.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card(
                      color: colorScheme.secondaryContainer.withValues(
                        alpha: 0.45,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.t('Reviewer note', 'Komentarz recenzenta'),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(proposal.reviewerNote!),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (originalContent != null) ...[
                    Text(
                      s.t(
                        'Changes compared to "${original!.title}"',
                        'Zmiany względem "${original.title}"',
                      ),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    LineDiffView(
                      oldText: originalContent,
                      newText: proposal.content,
                      maxHeight: 320,
                    ),
                  ] else ...[
                    Text(
                      s.t('Submitted content', 'Przesłana treść'),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: SelectableText(
                        proposal.content,
                        style: const TextStyle(
                          fontFamily: 'RobotoMono',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Ensure public catalog songs are loaded for proposal diff & duplicate checks.
    ref.watch(libraryControllerProvider);
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: s.t('Back to Songbook', 'Wróć do Śpiewnika'),
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: Text(s.t('My Proposals', 'Moje propozycje')),
        actions: [
          IconButton(
            tooltip: s.t('Refresh', 'Odśwież'),
            icon: const Icon(Icons.refresh),
            onPressed: () {
              unawaited(_loadProposals());
              unawaited(_loadRequests());
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: s.t('My Proposals', 'Moje propozycje')),
            Tab(text: s.t('My Requests', 'Moje prośby')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildProposalsTab(colorScheme),
          _buildRequestsTab(colorScheme),
        ],
      ),
      floatingActionButton: _tabController.index == 1
          ? FloatingActionButton.extended(
              onPressed: () => unawaited(_openRequestMissingSongDialog()),
              icon: const Icon(Icons.playlist_add_outlined),
              label: Text(
                s.t('Request missing song', 'Poproś o piosenkę'),
              ),
            )
          : null,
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 44,
                color: colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                s.t(
                  'Could not load proposals',
                  'Nie udało się wczytać propozycji',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                _proposalsError!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _loadProposals,
                icon: const Icon(Icons.refresh),
                label: Text(s.retryLabel),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadProposals,
      child: _proposals.isEmpty
          ? LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.publish_outlined,
                            size: 48,
                            color: colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.t(
                              'No song proposals yet',
                              'Brak propozycji piosenek',
                            ),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.t(
                              'Open any song in My Songs and choose "Propose to catalog" to submit a new song or an improvement.',
                              'Otwórz dowolną piosenkę we Własnych i wybierz "Zaproponuj do katalogu", aby wysłać nową piosenkę lub poprawkę.',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 32),
              itemCount: _proposals.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final p = _proposals[idx];
                return ListTile(
                  leading: Icon(
                    p.originalSongId != null
                        ? Icons.difference_outlined
                        : Icons.music_note_outlined,
                    color: colorScheme.primary,
                  ),
                  title: Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (p.artist.isNotEmpty) p.artist,
                      if (p.originalSongId != null)
                        s.t(
                          'Update to catalog song',
                          'Poprawka piosenki z katalogu',
                        ),
                      if (p.reviewerNote != null && p.reviewerNote!.isNotEmpty)
                        s.t(
                          'Note: ${p.reviewerNote}',
                          'Uwaga: ${p.reviewerNote}',
                        ),
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _ProposalStatusChip(status: p.status),
                  onTap: () => _showProposalDetails(p),
                );
              },
            ),
    );
  }

  Widget _buildRequestsTab(ColorScheme colorScheme) {
    final s = AppStrings.of(context);
    if (_loadingRequests) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_requestsError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 44,
                color: colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                s.t(
                  'Could not load song requests',
                  'Nie udało się wczytać próśb o piosenki',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                _requestsError!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _loadRequests,
                icon: const Icon(Icons.refresh),
                label: Text(s.retryLabel),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadRequests,
      child: _requests.isEmpty
          ? LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.playlist_add_outlined,
                            size: 48,
                            color: colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.t(
                              'No missing song requests yet',
                              'Brak próśb o brakujące piosenki',
                            ),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.t(
                              'Missing a song from the catalog? Request its title and artist so we know what to add next.',
                              'Brakuje piosenki w katalogu? Zgłoś tytuł i wykonawcę, abyśmy wiedzieli, co dodać w pierwszej kolejności.',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 84),
              itemCount: _requests.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final req = _requests[idx];
                return ListTile(
                  leading: Icon(
                    req.isFulfilled
                        ? Icons.check_circle_outline
                        : Icons.music_note_outlined,
                    color: req.isFulfilled
                        ? Colors.green
                        : colorScheme.primary,
                  ),
                  title: Text(
                    req.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      req.artist,
                      if (req.requestedAt != null)
                        formatShortDateTime(req.requestedAt),
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _SongRequestStatusChip(status: req.status),
                );
              },
            ),
    );
  }
}

class _SongRequestStatusChip extends StatelessWidget {
  const _SongRequestStatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final lower = status.toLowerCase();
    final (label, bg, fg) = switch (lower) {
      'fulfilled' => (
        s.t('Added', 'Dodana'),
        Colors.green.withValues(alpha: 0.2),
        Theme.of(context).brightness == Brightness.dark
            ? Colors.lightGreenAccent.shade100
            : Colors.green.shade900,
      ),
      'dismissed' => (
        s.t('Closed', 'Zamknięta'),
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
      _ => (
        s.t('Requested', 'Zgłoszona'),
        colorScheme.secondaryContainer,
        colorScheme.onSecondaryContainer,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _RequestMissingSongDialog extends ConsumerStatefulWidget {
  const _RequestMissingSongDialog({this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<_RequestMissingSongDialog> createState() =>
      _RequestMissingSongDialogState();
}

class _RequestMissingSongDialogState
    extends ConsumerState<_RequestMissingSongDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  bool _submitting = false;
  String? _error;
  Song? _alreadyInCatalogSong;
  bool _alreadyInCatalogRemote = false;

  @override
  void initState() {
    super.initState();
    final parsed = parseInitialSongRequestQuery(widget.initialQuery);
    _titleCtrl = TextEditingController(text: parsed.title);
    _artistCtrl = TextEditingController(text: parsed.artist);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = AppStrings.of(context);
    final title = _titleCtrl.text.trim();
    final artist = _artistCtrl.text.trim();
    if (title.isEmpty || artist.isEmpty) {
      setState(() {
        _alreadyInCatalogSong = null;
        _alreadyInCatalogRemote = false;
        _error = s.t(
          'Please enter both the song title and the artist.',
          'Podaj zarówno tytuł piosenki, jak i wykonawcę.',
        );
      });
      return;
    }

    // Check against the official public catalog ONLY (ignoring local My Songs).
    final publicSongs = ref.read(libraryControllerProvider).publicSongs;
    final match = findOfficialCatalogSongMatch(
      publicSongs,
      title: title,
      artist: artist,
    );
    if (match != null) {
      setState(() {
        _error = null;
        _alreadyInCatalogSong = match;
        _alreadyInCatalogRemote = false;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _alreadyInCatalogSong = null;
      _alreadyInCatalogRemote = false;
    });
    try {
      final created = await ref
          .read(accountServiceProvider)
          .submitSongRequest(title: title, artist: artist);
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      final isAlreadyInCatalog =
          (e is ApiException && e.statusCode == 409) ||
          (e is DioException && e.response?.statusCode == 409);
      if (isAlreadyInCatalog) {
        setState(() {
          _submitting = false;
          _error = null;
          _alreadyInCatalogRemote = true;
        });
        return;
      }
      setState(() {
        _submitting = false;
        _error = _formatAccountError(s, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(
        s.t('Request a missing song', 'Zaproponuj brakującą piosenkę'),
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.t(
                  'Enter the song title and artist so we can track the most requested songs.',
                  'Podaj tytuł piosenki oraz wykonawcę, abyśmy mogli śledzić najczęściej poszukiwane utwory.',
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                enabled: !_submitting,
                autofocus: _titleCtrl.text.isEmpty,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_error != null ||
                      _alreadyInCatalogSong != null ||
                      _alreadyInCatalogRemote) {
                    setState(() {
                      _error = null;
                      _alreadyInCatalogSong = null;
                      _alreadyInCatalogRemote = false;
                    });
                  }
                },
                decoration: InputDecoration(
                  labelText: s.t('Song title *', 'Tytuł piosenki *'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _artistCtrl,
                enabled: !_submitting,
                autofocus: _titleCtrl.text.isNotEmpty && _artistCtrl.text.isEmpty,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_submit()),
                onChanged: (_) {
                  if (_error != null ||
                      _alreadyInCatalogSong != null ||
                      _alreadyInCatalogRemote) {
                    setState(() {
                      _error = null;
                      _alreadyInCatalogSong = null;
                      _alreadyInCatalogRemote = false;
                    });
                  }
                },
                decoration: InputDecoration(
                  labelText: s.t('Artist *', 'Wykonawca *'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_alreadyInCatalogSong != null || _alreadyInCatalogRemote) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _alreadyInCatalogSong != null
                                  ? s.t(
                                      'Good news! "${_alreadyInCatalogSong!.title}" (${_alreadyInCatalogSong!.artistsDisplay}) is already in the official catalog.',
                                      'Dobra wiadomość! "${_alreadyInCatalogSong!.title}" (${_alreadyInCatalogSong!.artistsDisplay}) jest już w oficjalnym katalogu.',
                                    )
                                  : s.t(
                                      'Good news! This song is already in the official catalog.',
                                      'Dobra wiadomość! Ta piosenka jest już w oficjalnym katalogu.',
                                    ),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      if (_alreadyInCatalogSong != null) ...[
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () {
                              final matched = _alreadyInCatalogSong!;
                              Navigator.of(context).pop();
                              unawaited(
                                openSong(
                                  context,
                                  ref,
                                  SongRef(songId: matched.id, isCustom: false),
                                ),
                              );
                            },
                            icon: const Icon(Icons.open_in_new, size: 16),
                            label: Text(s.t('Open song', 'Otwórz piosenkę')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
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
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(s.t('Send request', 'Wyślij prośbę')),
        ),
      ],
    );
  }
}

String _categoryLabel(AppStrings s, String category) {
  return switch (category.toLowerCase()) {
    'missing_song' => s.t('Missing song', 'Brakująca piosenka'),
    'bug' => s.t('Bug report', 'Zgłoszenie błędu'),
    _ => s.t('Feedback', 'Opinia'),
  };
}

String _threadStatusLabel(AppStrings s, String status) {
  return switch (status.toLowerCase()) {
    'open' => s.t(status, 'otwarty'),
    'closed' => s.t(status, 'zamknięty'),
    _ => status,
  };
}

class _ProposalStatusChip extends StatelessWidget {
  const _ProposalStatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final lower = status.toLowerCase();
    final (label, bg, fg) = switch (lower) {
      'approved' => (
        s.t('Approved', 'Zaakceptowana'),
        Colors.green.withValues(alpha: 0.2),
        Theme.of(context).brightness == Brightness.dark
            ? Colors.lightGreenAccent.shade100
            : Colors.green.shade900,
      ),
      'rejected' => (
        s.t('Rejected', 'Odrzucona'),
        colorScheme.errorContainer,
        colorScheme.error,
      ),
      _ => (
        s.t('Pending', 'Oczekująca'),
        colorScheme.secondaryContainer,
        colorScheme.onSecondaryContainer,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _NewFeedbackThreadDialog extends ConsumerStatefulWidget {
  const _NewFeedbackThreadDialog();

  @override
  ConsumerState<_NewFeedbackThreadDialog> createState() =>
      _NewFeedbackThreadDialogState();
}

class _NewFeedbackThreadDialogState
    extends ConsumerState<_NewFeedbackThreadDialog> {
  final TextEditingController _subjectCtrl = TextEditingController();
  final TextEditingController _messageCtrl = TextEditingController();
  String _category = 'feedback';
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = AppStrings.of(context);
    final message = _messageCtrl.text.trim();
    if (message.isEmpty) {
      setState(() => _error = s.t('Please enter a message.', 'Wpisz wiadomość.'));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final subject = _subjectCtrl.text.trim().isEmpty
          ? _categoryLabel(s, _category)
          : _subjectCtrl.text.trim();
      final created = await ref
          .read(accountServiceProvider)
          .createFeedbackThread(
            subject: subject,
            message: message,
            category: _category,
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = _formatAccountError(s, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(s.t('Send feedback', 'Wyślij wiadomość')),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      s.t(
                        'Messages are anonymous. No email needed.',
                        'Wiadomości są anonimowe. Bez podawania e-maila.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final cat in const ['feedback', 'bug'])
                    ChoiceChip(
                      label: Text(_categoryLabel(s, cat)),
                      selected: _category == cat,
                      onSelected: _sending
                          ? null
                          : (_) => setState(() => _category = cat),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _subjectCtrl,
                enabled: !_sending,
                decoration: InputDecoration(
                  labelText: s.t('Subject (optional)', 'Temat (opcjonalnie)'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _messageCtrl,
                enabled: !_sending,
                minLines: 7,
                maxLines: 14,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: s.t('Message', 'Wiadomość'),
                  alignLabelWithHint: true,
                  hintText: s.t(
                    'Share feedback, ideas, or steps to reproduce a bug...',
                    'Opisz opinię, pomysł lub kroki odtworzenia błędu...',
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton(
          onPressed: _sending ? null : _submit,
          child: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(s.t('Send', 'Wyślij')),
        ),
      ],
    );
  }
}

class _FeedbackThreadDetailScreen extends ConsumerStatefulWidget {
  const _FeedbackThreadDetailScreen({
    required this.threadId,
    this.initialSubject,
  });

  final String threadId;
  final String? initialSubject;

  @override
  ConsumerState<_FeedbackThreadDetailScreen> createState() =>
      _FeedbackThreadDetailScreenState();
}

class _FeedbackThreadDetailScreenState
    extends ConsumerState<_FeedbackThreadDetailScreen> {
  final TextEditingController _replyCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  FeedbackThread? _thread;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadThread());
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final target = _scrollCtrl.position.maxScrollExtent;
      if (animate) {
        unawaited(
          _scrollCtrl.animateTo(
            target,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          ),
        );
      } else {
        _scrollCtrl.jumpTo(target);
      }
    });
  }

  Future<void> _loadThread({bool animateToBottom = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final service = ref.read(accountServiceProvider);
      final thread = await service.getFeedbackThread(widget.threadId);
      if (thread.unreadCount > 0) {
        try {
          await service.markFeedbackThreadRead(widget.threadId);
          unawaited(ref.read(unreadFeedbackCountProvider.notifier).refresh());
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _thread = thread;
        _loading = false;
      });
      _scrollToBottom(animate: animateToBottom);
    } catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _error = _formatAccountError(s, e);
        _loading = false;
      });
    }
  }

  Future<void> _sendReply() async {
    final s = AppStrings.of(context);
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref
          .read(accountServiceProvider)
          .replyFeedbackThread(widget.threadId, text);
      if (!mounted) return;
      _replyCtrl.clear();
      await _loadThread(animateToBottom: true);
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Reply failed',
            'Nie udało się wysłać odpowiedzi',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteThread() async {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Delete conversation?', 'Usunąć rozmowę?')),
        content: Text(
          s.t(
            'This removes the entire feedback thread from the server.',
            'To usunie cały wątek z serwera.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.deleteLabel),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await ref
          .read(accountServiceProvider)
          .deleteFeedbackThread(widget.threadId);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Delete failed',
            'Nie udało się usunąć wątku',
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
    final title = thread?.subject.isNotEmpty == true
        ? thread!.subject
        : (widget.initialSubject ?? s.t('Conversation', 'Rozmowa'));

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: s.t('Refresh', 'Odśwież'),
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_loadThread()),
          ),
          IconButton(
            tooltip: s.t('Delete thread', 'Usuń wątek'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _deleteThread,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cloud_off_outlined,
                      size: 44,
                      color: colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      s.t(
                        'Could not load conversation',
                        'Nie udało się wczytać rozmowy',
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _loadThread,
                      icon: const Icon(Icons.refresh),
                      label: Text(s.retryLabel),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadThread,
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(14),
                      itemCount: thread?.messages.length ?? 0,
                      itemBuilder: (context, idx) {
                        final msg = thread!.messages[idx];
                        final isAdmin = msg.isFromAdmin;
                        final bubbleFg = isAdmin
                            ? colorScheme.onSecondaryContainer
                            : colorScheme.onPrimaryContainer;
                        return Align(
                          alignment: isAdmin
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 420),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isAdmin
                                  ? colorScheme.secondaryContainer
                                  : colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isAdmin
                                      ? (msg.authorName.isNotEmpty
                                            ? '${msg.authorName} (Admin)'
                                            : s.t(
                                                'Songbook Admin',
                                                'Admin Śpiewnika',
                                              ))
                                      : s.t('You', 'Ty'),
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: bubbleFg,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  msg.body,
                                  style: TextStyle(color: bubbleFg),
                                ),
                                if (msg.createdAt != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    formatShortDateTime(msg.createdAt),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: bubbleFg.withValues(
                                            alpha: 0.72,
                                          ),
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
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
                              child: Focus(
                                onKeyEvent: (_, event) {
                                  if (event is KeyDownEvent &&
                                      (event.logicalKey ==
                                              LogicalKeyboardKey.enter ||
                                          event.logicalKey ==
                                              LogicalKeyboardKey.numpadEnter) &&
                                      (HardwareKeyboard
                                              .instance
                                              .isControlPressed ||
                                          HardwareKeyboard
                                              .instance
                                              .isMetaPressed)) {
                                    if (!_sending &&
                                        _replyCtrl.text.trim().isNotEmpty) {
                                      unawaited(_sendReply());
                                    }
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: TextField(
                                  controller: _replyCtrl,
                                  minLines: 1,
                                  maxLines: 4,
                                  decoration: InputDecoration(
                                    hintText: s.t(
                                      'Write a reply...',
                                      'Napisz odpowiedź...',
                                    ),
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ValueListenableBuilder<TextEditingValue>(
                              valueListenable: _replyCtrl,
                              builder: (context, value, _) {
                                final canSend =
                                    !_sending && value.text.trim().isNotEmpty;
                                return IconButton.filled(
                                  tooltip: s.t(
                                    'Send reply',
                                    'Wyślij odpowiedź',
                                  ),
                                  onPressed: canSend ? _sendReply : null,
                                  icon: _sending
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.send),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    color: colorScheme.surfaceContainerLow,
                    child: Text(
                      s.t(
                        'This thread is closed. Start a new message if you need more help.',
                        'Ten wątek jest zamknięty. Rozpocznij nową wiadomość, jeśli potrzebujesz dalszej pomocy.',
                      ),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Dialog for proposing a custom song (or an improvement to an official song)
/// to the public Songbook catalog via `POST /api/v2/proposals`.
Future<void> showProposeSongDialog(
  BuildContext context,
  WidgetRef ref,
  CustomSong song,
) async {
  final s = AppStrings.of(context);
  final submitted = await showDialog<SongProposal>(
    context: context,
    builder: (dialogContext) => _ProposeSongDialog(song: song),
  );
  if (submitted == null || !context.mounted) return;
  final router = ref.read(appRouterProvider);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        s.t(
          'Submitted "${submitted.title}" for review',
          'Wysłano "${submitted.title}" do weryfikacji',
        ),
      ),
      action: SnackBarAction(
        label: s.t('View', 'Zobacz'),
        onPressed: () => unawaited(router.push(AppRoutes.proposals)),
      ),
    ),
  );
}

class _ProposeSongDialog extends ConsumerStatefulWidget {
  const _ProposeSongDialog({required this.song});

  final CustomSong song;

  @override
  ConsumerState<_ProposeSongDialog> createState() => _ProposeSongDialogState();
}

enum _ProposalBlockReason {
  formatError,
  noChords,
  identicalToOriginal,
  duplicateProposal,
}

class _ProposeSongDialogState extends ConsumerState<_ProposeSongDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _languageCtrl;
  late final TextEditingController _noteCtrl;

  bool _submitting = false;
  String? _error;
  String? _formatError;
  bool _hasChords = true;
  ChordsAboveDetection _chordsAbove = ChordsAboveDetection.none;
  Set<String> _knownProposalHashes = const {};
  Future<void>? _proposalsLoadFuture;

  @override
  void initState() {
    super.initState();
    final s = widget.song;
    _titleCtrl = TextEditingController(text: s.title)
      ..addListener(_onFieldChanged);
    _artistCtrl = TextEditingController(text: s.artist ?? '')
      ..addListener(_onFieldChanged);
    _languageCtrl = TextEditingController(
      text: (s.language != null && s.language!.trim().isNotEmpty)
          ? s.language!.trim().toLowerCase()
          : detectSongLanguage(s.title, s.content),
    );
    _noteCtrl = TextEditingController();

    final settings = ref.read(libraryControllerProvider).settings;
    final transformer = ChordsEditorTransformer(
      chordsNotation: s.chordsNotation ?? settings.chordsNotation,
      forceSharpNotes: settings.forceSharpNotes,
      trimWhitespaces: settings.trimWhitespaces,
    );
    _formatError = transformer.quietValidate(s.content);
    _hasChords = transformer.hasValidChords(s.content);
    _chordsAbove = transformer.detectChordsAboveLyrics(s.content);
    _proposalsLoadFuture = _loadKnownProposalHashes();
  }

  void _onFieldChanged() {
    if (mounted) {
      setState(() => _error = null);
    }
  }

  Future<void> _loadKnownProposalHashes() async {
    final kv = ref.read(secureKvStoreProvider);
    final cached = await readCachedProposalHashes(kv);
    if (mounted && cached.isNotEmpty) {
      setState(() => _knownProposalHashes = cached);
    }
    try {
      final page = await ref
          .read(accountServiceProvider)
          .listMyProposals(limit: 100);
      final merged = await saveCachedProposalHashes(
        kv,
        page.proposals.map((p) => p.contentHash),
      );
      if (mounted) {
        setState(() => _knownProposalHashes = merged);
      }
    } catch (_) {
      // Offline or unavailable: rely on locally cached hashes.
    }
  }

  @override
  void dispose() {
    _titleCtrl
      ..removeListener(_onFieldChanged)
      ..dispose();
    _artistCtrl
      ..removeListener(_onFieldChanged)
      ..dispose();
    _languageCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Song? _findOriginalSong(LibraryState library) {
    final origId = widget.song.originalSongId;
    if (origId == null || origId.isEmpty) return null;
    return library.publicSongs.where((song) => song.id == origId).firstOrNull;
  }

  String _currentProposalHash() {
    return computeProposalHash(
      title: _titleCtrl.text,
      artist: _artistCtrl.text,
      content: widget.song.content,
      originalSongId: widget.song.originalSongId,
    );
  }

  ({_ProposalBlockReason reason, String message})? _evaluateBlockingIssue(
    AppStrings s,
    Song? original,
  ) {
    if (_formatError != null) {
      return (
        reason: _ProposalBlockReason.formatError,
        message: s.t(
          'Fix formatting before submitting: $_formatError Open the song in the editor and run Reformat & Validate first.',
          'Popraw formatowanie przed wysłaniem: $_formatError Otwórz piosenkę w edytorze i użyj najpierw Formatuj i sprawdź.',
        ),
      );
    }
    if (!_hasChords) {
      return (
        reason: _ProposalBlockReason.noChords,
        message: _chordsAbove.isChordsAbove
            ? s.t(
                'Chords appear to be on separate lines above the lyrics without [brackets]. Open the song in the editor and use Detect & Inline to place them inline before submitting.',
                'Akordy wyglądają na umieszczone nad tekstem bez nawiasów [ ]. Otwórz piosenkę w edytorze i użyj Wykryj i wstaw, aby umieścić je w tekście przed wysłaniem.',
              )
            : s.t(
                'This song does not contain any chords yet. Add inline chords (e.g. [C], [Am], [G]) before submitting a proposal.',
                'Ta piosenka nie zawiera jeszcze żadnych akordów. Dodaj akordy w tekście (np. [C], [Am], [G]) przed wysłaniem propozycji.',
              ),
      );
    }
    if (original != null &&
        isProposalIdenticalToOriginal(
          original: original,
          proposedTitle: _titleCtrl.text,
          proposedArtist: _artistCtrl.text,
          proposedContent: widget.song.content,
          proposedMetadata: widget.song.metadata,
        )) {
      return (
        reason: _ProposalBlockReason.identicalToOriginal,
        message: s.t(
          'No changes detected compared to the original catalog song. Edit the chords, lyrics, or details before proposing an improvement.',
          'Brak zmian w porównaniu z oryginalną piosenką z katalogu. Popraw akordy, tekst lub szczegóły przed wysłaniem poprawki.',
        ),
      );
    }
    if (_knownProposalHashes.contains(_currentProposalHash())) {
      return (
        reason: _ProposalBlockReason.duplicateProposal,
        message: s.t(
          'You have already submitted this exact proposal. Check My Proposals to see its status.',
          'Taka sama propozycja została już wcześniej wysłana. Sprawdź jej status w Moich propozycjach.',
        ),
      );
    }
    return null;
  }

  Future<void> _submit() async {
    final s = AppStrings.of(context);
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(
        () => _error = s.t('Please enter a song title.', 'Podaj tytuł piosenki.'),
      );
      return;
    }
    if (widget.song.content.trim().isEmpty) {
      setState(
        () => _error = s.t(
          'Song lyrics cannot be empty.',
          'Tekst piosenki nie może być pusty.',
        ),
      );
      return;
    }
    // Wait for initial proposals check if still loading so duplicates cannot slip through.
    final pendingLoad = _proposalsLoadFuture;
    if (pendingLoad != null) {
      await pendingLoad;
      if (!mounted) return;
    }
    final original = _findOriginalSong(ref.read(libraryControllerProvider));
    final blocking = _evaluateBlockingIssue(s, original);
    if (blocking != null) {
      setState(() => _error = blocking.message);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final metadata = Map<String, Object?>.of(widget.song.metadata);
      final notation =
          widget.song.chordsNotation ??
          ref.read(libraryControllerProvider).settings.chordsNotation;
      metadata['chords_notation'] = notation.id;
      final note = _noteCtrl.text.trim();
      if (note.isNotEmpty) {
        metadata['submitter_note'] = note;
      }
      final candidateHash = _currentProposalHash();
      final proposal = await ref
          .read(accountServiceProvider)
          .submitProposal(
            title: title,
            artist: _artistCtrl.text.trim(),
            content: widget.song.content,
            language: _languageCtrl.text.trim().isEmpty
                ? null
                : _languageCtrl.text.trim().toLowerCase(),
            metadata: metadata.isEmpty ? null : metadata,
            originalSongId: widget.song.originalSongId,
            appVersion: kAppVersion,
          );
      await addCachedProposalHashes(
        ref.read(secureKvStoreProvider),
        [candidateHash, proposal.contentHash],
      );
      if (!mounted) return;
      Navigator.of(context).pop(proposal);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = _formatAccountError(s, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final library = ref.watch(libraryControllerProvider);
    final original = _findOriginalSong(library);
    final blocking = _evaluateBlockingIssue(s, original);

    return AlertDialog(
      title: Text(
        original != null
            ? s.t('Propose Song Improvement', 'Zaproponuj poprawkę piosenki')
            : s.t('Propose to Catalog', 'Zaproponuj do katalogu'),
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (blocking != null) ...[
                Container(
                  key: const ValueKey<String>('proposal_blocking_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.error.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 18,
                            color: colorScheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              blocking.message,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      if (blocking.reason == _ProposalBlockReason.formatError ||
                          blocking.reason == _ProposalBlockReason.noChords ||
                          blocking.reason ==
                              _ProposalBlockReason.duplicateProposal)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            children: [
                              if ((blocking.reason ==
                                          _ProposalBlockReason.formatError ||
                                      blocking.reason ==
                                          _ProposalBlockReason.noChords) &&
                                  widget.song.id.isNotEmpty)
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    unawaited(
                                      context.push(
                                        '${AppRoutes.editor}/${widget.song.id}',
                                      ),
                                    );
                                  },
                                  child: Text(
                                    s.t('Open in Editor', 'Otwórz w edytorze'),
                                  ),
                                ),
                              if (blocking.reason ==
                                      _ProposalBlockReason.formatError ||
                                  blocking.reason ==
                                      _ProposalBlockReason.noChords)
                                TextButton(
                                  key: const ValueKey<String>(
                                    'proposal_open_guide_btn',
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    unawaited(
                                      context.push(AppRoutes.editorTutorial),
                                    );
                                  },
                                  child: Text(
                                    s.t(
                                      'Open Chord Format Guide',
                                      'Otwórz poradnik formatowania',
                                    ),
                                  ),
                                ),
                              if (blocking.reason ==
                                  _ProposalBlockReason.duplicateProposal)
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    unawaited(context.push(AppRoutes.proposals));
                                  },
                                  child: Text(
                                    s.t('My Proposals', 'Moje propozycje'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ] else if (_chordsAbove.isChordsAbove) ...[
                Container(
                  key: const ValueKey<String>('proposal_chords_above_warning'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.tertiaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.tertiary.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: colorScheme.tertiary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              s.t(
                                'Chords appear to be on separate lines above the lyrics instead of inline in [brackets]. Consider moving them inline in the editor (Detect & Inline) before submitting.',
                                'Akordy wyglądają na umieszczone w osobnych liniach nad tekstem zamiast wewnątrz tekstu jako [akordy]. Rozważ przeniesienie ich do tekstu w edytorze (Wykryj i wstaw) przed wysłaniem.',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          children: [
                            if (widget.song.id.isNotEmpty)
                              TextButton(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  unawaited(
                                    context.push(
                                      '${AppRoutes.editor}/${widget.song.id}',
                                    ),
                                  );
                                },
                                child: Text(
                                  s.t('Open in Editor', 'Otwórz w edytorze'),
                                ),
                              ),
                            TextButton(
                              key: const ValueKey<String>(
                                'proposal_warning_open_guide_btn',
                              ),
                              onPressed: () {
                                Navigator.of(context).pop();
                                unawaited(
                                  context.push(AppRoutes.editorTutorial),
                                );
                              },
                              child: Text(
                                s.t(
                                  'Open Chord Format Guide',
                                  'Otwórz poradnik formatowania',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (original != null) ...[
                Text(
                  s.t(
                    'Improvement to "${original.title}" (${original.artistsDisplay})',
                    'Poprawka do "${original.title}" (${original.artistsDisplay})',
                  ),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 6),
                LineDiffView(
                  oldText: original.defaultVersion?.content ?? '',
                  newText: widget.song.content,
                  maxHeight: 160,
                  onlyChanges: true,
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _titleCtrl,
                enabled: !_submitting,
                decoration: InputDecoration(
                  labelText: s.t('Title', 'Tytuł'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _artistCtrl,
                enabled: !_submitting,
                decoration: InputDecoration(
                  labelText: s.t('Artist', 'Artysta'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _languageCtrl,
                enabled: !_submitting,
                decoration: InputDecoration(
                  labelText: s.t('Language (auto)', 'Język (auto)'),
                  hintText: s.t('en, pl, de...', 'pl, en, de...'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                enabled: !_submitting,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: s.t(
                    'Note for reviewer (optional)',
                    'Komentarz dla recenzenta (opcjonalnie)',
                  ),
                  hintText: s.t(
                    'What did you fix or add?',
                    'Co zostało poprawione lub dodane?',
                  ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_error != null && _error != blocking?.message) ...[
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
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancelLabel),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('proposal_submit_btn'),
          onPressed: (_submitting || blocking != null) ? null : _submit,
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.publish_outlined, size: 18),
          label: Text(s.t('Submit proposal', 'Wyślij propozycję')),
        ),
      ],
    );
  }
}

String _formatAccountError(AppStrings s, Object error) {
  if (error is ApiException) {
    if (error.isNetworkError) {
      return s.t(
        'Unable to reach server. Check your internet connection.',
        'Brak połączenia z serwerem. Sprawdź połączenie z internetem.',
      );
    }
    if (error.isRateLimited) {
      return s.t(
        'Too many requests. Please wait a moment and try again.',
        'Zbyt wiele zapytań. Poczekaj chwilę i spróbuj ponownie.',
      );
    }
    final status = error.statusCode;
    final msg = error.message.trim();
    if (status != null && status >= 500) {
      return s.t(
        'Server returned an error (HTTP $status).',
        'Serwer zwrócił błąd (HTTP $status).',
      );
    }
    if (msg.isNotEmpty) {
      return msg;
    }
    if (status != null) {
      return s.t(
        'Server returned an error (HTTP $status).',
        'Serwer zwrócił błąd (HTTP $status).',
      );
    }
    return s.t('Unexpected error occurred.', 'Wystąpił nieoczekiwany błąd.');
  }
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return s.t(
          'Connection timed out. Please try again.',
          'Przekroczono czas połączenia. Spróbuj ponownie.',
        );
      case DioExceptionType.connectionError:
        return s.t(
          'Unable to reach server. Check your internet connection.',
          'Brak połączenia z serwerem. Sprawdź połączenie z internetem.',
        );
      case DioExceptionType.cancel:
        return s.t('Request was cancelled.', 'Żądanie zostało anulowane.');
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        final data = error.response?.data;
        if (data is Map) {
          final detail = data['detail'] ?? data['message'] ?? data['error'];
          if (detail is String && detail.trim().isNotEmpty) {
            return detail.trim();
          }
        }
        if (status == 429) {
          return s.t(
            'Too many requests. Please wait a moment and try again.',
            'Zbyt wiele zapytań. Poczekaj chwilę i spróbuj ponownie.',
          );
        }
        if (status != null) {
          return s.t(
            'Server returned an error (HTTP $status).',
            'Serwer zwrócił błąd (HTTP $status).',
          );
        }
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return s.t(
          'Network error occurred. Please try again.',
          'Wystąpił błąd sieci. Spróbuj ponownie.',
        );
    }
  }
  final raw = error.toString().trim();
  for (final prefix in const ['Exception: ', 'StateError: ', 'Bad state: ']) {
    if (raw.startsWith(prefix)) {
      final clean = raw.substring(prefix.length).trim();
      if (clean.isNotEmpty) return clean;
    }
  }
  return raw.isEmpty
      ? s.t('Unexpected error occurred.', 'Wystąpił nieoczekiwany błąd.')
      : raw;
}

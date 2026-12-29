import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/error_feedback.dart';
import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../account/account_models.dart';
import '../account/account_screens.dart';
import '../catalog/library_controller.dart';
import 'admin_proposal_editor_screen.dart';
import 'admin_service.dart';
import 'admin_song_editor_screen.dart';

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
  String? _proposalStatusFilter = 'proposed';
  List<AdminProposal> _proposals = const [];

  bool _loadingRequests = true;
  String? _requestsError;
  String? _requestStatusFilter = 'open';
  List<MissingSongRequest> _songRequests = const [];

  bool _loadingFeedback = true;
  String? _feedbackError;
  String? _feedbackStatusFilter = 'open';
  List<AdminFeedbackThreadSummary> _feedbackThreads = const [];

  final TextEditingController _catalogQueryCtrl = TextEditingController();
  String _catalogQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    unawaited(_loadProposals());
    unawaited(_loadSongRequests());
    unawaited(_loadFeedback());
  }

  @override
  void dispose() {
    _tabController.dispose();
    _catalogQueryCtrl.dispose();
    super.dispose();
  }

  int _proposalsRequestId = 0;

  Future<void> _loadProposals() async {
    final reqId = ++_proposalsRequestId;
    setState(() {
      _loadingProposals = true;
      _proposalsError = null;
    });
    try {
      final list = await ref
          .read(adminServiceProvider)
          .listProposals(status: _proposalStatusFilter);
      if (!mounted || reqId != _proposalsRequestId) return;
      setState(() {
        _proposals = list;
        _loadingProposals = false;
      });
    } catch (e) {
      if (!mounted || reqId != _proposalsRequestId) return;
      setState(() {
        _proposalsError = e.toString();
        _loadingProposals = false;
      });
    }
  }

  int _songRequestsReqId = 0;

  Future<void> _loadSongRequests() async {
    final reqId = ++_songRequestsReqId;
    setState(() {
      _loadingRequests = true;
      _requestsError = null;
    });
    try {
      final list = await ref
          .read(adminServiceProvider)
          .listSongRequests(status: _requestStatusFilter);
      if (!mounted || reqId != _songRequestsReqId) return;
      setState(() {
        _songRequests = list;
        _loadingRequests = false;
      });
    } catch (e) {
      if (!mounted || reqId != _songRequestsReqId) return;
      setState(() {
        _requestsError = e.toString();
        _loadingRequests = false;
      });
    }
  }

  Future<void> _updateSongRequestStatus(
    MissingSongRequest req,
    String status,
  ) async {
    try {
      await ref
          .read(adminServiceProvider)
          .updateSongRequestStatus(req.id, status);
      if (!mounted) return;
      await _loadSongRequests();
    } catch (e) {
      if (!mounted) return;
      showCommunicationErrorSnackBar(
        context,
        e,
        contextMessage: AppStrings.of(context).t(
          'Could not update song request status',
          'Nie udało się zaktualizować statusu prośby',
        ),
      );
    }
  }

  Future<void> _createSongFromRequest(MissingSongRequest req) async {
    final saved = await openAdminOfficialSongEditor(
      context,
      initialTitle: req.title,
      initialArtist: req.artist,
      fulfillRequestId: req.id,
    );
    if (saved != null && mounted) {
      await _loadSongRequests();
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
    final acted = await openAdminProposalReviewScreen(
      context,
      proposal: proposal,
      originalSong: original,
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
    var deleted = false;
    await openAdminOfficialSongEditor(
      context,
      song: song,
      onDeleted: () => deleted = true,
    );
    if (deleted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t(
              'Deleted "${song.title}" from server',
              'Usunięto "${song.title}" z serwera',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _createCatalogSong() async {
    await openAdminOfficialSongEditor(context);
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
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Failed to create artist',
            'Nie udało się utworzyć artysty',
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
              unawaited(_loadSongRequests());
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
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(
              text: s.t(
                'Proposals (${_proposals.length})',
                'Propozycje (${_proposals.length})',
              ),
            ),
            Tab(
              text: s.t(
                'Requests (${_songRequests.length})',
                'Prośby (${_songRequests.length})',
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
                _buildRequestsTab(colorScheme),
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
    final publicSongs = ref.watch(libraryControllerProvider).publicSongs;
    final filterBar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Wrap(
        spacing: 8,
        children: [
          for (final entry in [
            ('proposed', s.t('Pending', 'Oczekujące')),
            ('approved', s.t('Approved', 'Zatwierdzone')),
            ('rejected', s.t('Rejected', 'Odrzucone')),
            (null, s.t('All', 'Wszystkie')),
          ])
            ChoiceChip(
              label: Text(entry.$2),
              selected: _proposalStatusFilter == entry.$1,
              onSelected: (_) {
                if (_proposalStatusFilter == entry.$1) return;
                setState(() => _proposalStatusFilter = entry.$1);
                unawaited(_loadProposals());
              },
            ),
        ],
      ),
    );
    if (_loadingProposals) {
      return Column(
        children: [
          filterBar,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    if (_proposalsError != null) {
      return Column(
        children: [
          filterBar,
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_proposalsError!, textAlign: TextAlign.center),
              ),
            ),
          ),
        ],
      );
    }
    if (_proposals.isEmpty) {
      return Column(
        children: [
          filterBar,
          Expanded(
            child: Center(
              child: Text(
                s.t(
                  'No song proposals matching this filter.',
                  'Brak propozycji dla tego filtra.',
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        filterBar,
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: _proposals.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, idx) {
              final p = _proposals[idx];
              final duplicateMatch = (p.originalSongId == null && p.isPending)
                  ? findOfficialCatalogSongMatch(
                      publicSongs,
                      title: p.title,
                      artist: p.artist ?? '',
                    )
                  : null;
              final metaText = [
                if (p.artist != null && p.artist!.isNotEmpty) p.artist!,
                if (p.language != null && p.language!.isNotEmpty)
                  p.language!.toUpperCase(),
                if (p.originalSongId != null) s.t('Update', 'Poprawka'),
                if (!p.isPending) p.status.toUpperCase(),
                if (p.submittedAt != null) formatShortDateTime(p.submittedAt),
              ].join(' · ');
              return ListTile(
                leading: Icon(
                  duplicateMatch != null
                      ? Icons.warning_amber_rounded
                      : (p.originalSongId != null
                            ? Icons.difference_outlined
                            : Icons.queue_music_outlined),
                  color: duplicateMatch != null
                      ? colorScheme.tertiary
                      : colorScheme.primary,
                ),
                title: Text(
                  p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      metaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (duplicateMatch != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          s.t(
                            'Already in catalog: "${duplicateMatch.title}" (${duplicateMatch.artistsDisplay})',
                            'Już w katalogu: "${duplicateMatch.title}" (${duplicateMatch.artistsDisplay})',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: colorScheme.tertiary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(_reviewProposal(p)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRequestsTab(ColorScheme colorScheme) {
    final s = AppStrings.of(context);
    final filterBar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Wrap(
        spacing: 8,
        children: [
          for (final entry in [
            ('open', s.t('Open', 'Otwarte')),
            ('fulfilled', s.t('Fulfilled', 'Dodane')),
            ('dismissed', s.t('Dismissed', 'Odrzucone')),
            (null, s.t('All', 'Wszystkie')),
          ])
            ChoiceChip(
              label: Text(entry.$2),
              selected: _requestStatusFilter == entry.$1,
              onSelected: (_) {
                if (_requestStatusFilter == entry.$1) return;
                setState(() => _requestStatusFilter = entry.$1);
                unawaited(_loadSongRequests());
              },
            ),
        ],
      ),
    );
    if (_loadingRequests) {
      return Column(
        children: [
          filterBar,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    if (_requestsError != null) {
      return Column(
        children: [
          filterBar,
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_requestsError!, textAlign: TextAlign.center),
              ),
            ),
          ),
        ],
      );
    }
    if (_songRequests.isEmpty) {
      return Column(
        children: [
          filterBar,
          Expanded(
            child: Center(
              child: Text(
                s.t(
                  'No missing song requests matching this filter.',
                  'Brak próśb o piosenki dla tego filtra.',
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        filterBar,
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: _songRequests.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, idx) {
              final req = _songRequests[idx];
              return ListTile(
                leading: CircleAvatar(
                  radius: 18,
                  backgroundColor: colorScheme.primaryContainer,
                  child: Text(
                    '${req.requestCount}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                title: Text(
                  req.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    req.artist,
                    req.status,
                    if (req.lastRequestedAt != null)
                      formatShortDateTime(req.lastRequestedAt),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    if (req.status == 'open')
                      FilledButton.tonalIcon(
                        key: ValueKey<String>('admin_req_create_${req.id}'),
                        onPressed: () =>
                            unawaited(_createSongFromRequest(req)),
                        icon: const Icon(Icons.add, size: 16),
                        label: Text(s.t('Create', 'Dodaj')),
                      ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      onSelected: (status) =>
                          unawaited(_updateSongRequestStatus(req, status)),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'fulfilled',
                          child: Text(s.t('Mark fulfilled', 'Oznacz jako dodane')),
                        ),
                        PopupMenuItem(
                          value: 'dismissed',
                          child: Text(s.t('Dismiss', 'Odrzuć')),
                        ),
                        PopupMenuItem(
                          value: 'open',
                          child: Text(s.t('Reopen', 'Otwórz ponownie')),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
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
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey<String>('admin_new_official_song_btn'),
                onPressed: () => unawaited(_createCatalogSong()),
                icon: const Icon(Icons.add, size: 18),
                label: Text(s.t('Song', 'Piosenka')),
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
              final envParts = <String>[
                if (t.category != null && t.category!.trim().isNotEmpty)
                  t.category!.trim(),
                if (t.platform != null) t.platform!,
                if (t.appVersion != null) 'v${t.appVersion!}',
              ];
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
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (envParts.isNotEmpty)
                      Text(
                        envParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    Text(
                      t.lastMessagePreview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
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

/// Launches the full-screen Admin Official Song Editor (title, multi-artist,
/// metadata, lyrics/chords with live preview, diff confirmation, update history,
/// and deletion). Returns `true` if saved or deleted.
Future<bool?> showAdminEditSongDialog(BuildContext context, Song song) async {
  var deleted = false;
  final saved = await openAdminOfficialSongEditor(
    context,
    song: song,
    onDeleted: () => deleted = true,
  );
  return saved != null || deleted;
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

  Future<void> _closeThread() async {
    final s = AppStrings.of(context);
    try {
      await ref.read(adminServiceProvider).closeFeedbackThread(widget.threadId);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (mounted) {
        showCommunicationErrorSnackBar(
          context,
          e,
          contextMessage: s.t(
            'Close failed',
            'Nie udało się zamknąć wątku',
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
                if (thread != null &&
                    (thread.platform != null ||
                        thread.appVersion != null ||
                        (thread.category != null &&
                            thread.category!.trim().isNotEmpty)))
                  Container(
                    width: double.infinity,
                    color: colorScheme.surfaceContainerLow,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (thread.category != null &&
                            thread.category!.trim().isNotEmpty)
                          Text(
                            '${s.t('Category', 'Kategoria')}: ${thread.category!.trim()}',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        if (thread.platform != null)
                          Text(
                            '${s.t('Platform', 'Platforma')}: ${thread.platform!}',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        if (thread.appVersion != null)
                          Text(
                            '${s.t('Version', 'Wersja')}: ${thread.appVersion!}',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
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

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/chords/chords.dart';
import '../../core/models/models.dart';
import '../catalog/library_controller.dart';
import 'account_models.dart';
import 'account_service.dart';
import 'line_diff_view.dart';

String formatShortDateTime(DateTime? dt) {
  if (dt == null) return '';
  final local = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

/// Two-tab screen for Feedback Inbox (2-way admin chat threads) and My Proposals
/// (submitted songs with status + diff against the original catalog song).
class FeedbackInboxScreen extends ConsumerStatefulWidget {
  const FeedbackInboxScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<FeedbackInboxScreen> createState() =>
      _FeedbackInboxScreenState();
}

class _FeedbackInboxScreenState extends ConsumerState<FeedbackInboxScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _loadingInbox = true;
  String? _inboxError;
  List<FeedbackThreadSummary> _threads = const [];
  int _unreadTotal = 0;

  bool _loadingProposals = true;
  String? _proposalsError;
  List<SongProposal> _proposals = const [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    unawaited(_loadInbox());
    unawaited(_loadProposals());
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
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
        _unreadTotal = page.unreadTotal;
        _loadingInbox = false;
      });
      ref
          .read(unreadFeedbackCountProvider.notifier)
          .setCount(page.unreadTotal);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _inboxError = e.toString();
        _loadingInbox = false;
      });
    }
  }

  Future<void> _loadProposals() async {
    setState(() {
      _loadingProposals = true;
      _proposalsError = null;
    });
    try {
      final page = await ref.read(accountServiceProvider).listMyProposals();
      if (!mounted) return;
      setState(() {
        _proposals = page.proposals;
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
    await _loadInbox();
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
                            'Lang: ${proposal.language!.toUpperCase()}',
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (proposal.key != null && proposal.key!.isNotEmpty)
                        Chip(
                          label: Text('Key: ${proposal.key}'),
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
                              'Reviewer note',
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
                      'Changes compared to "${original!.title}"',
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
                      'Submitted content',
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
    // Ensure public catalog songs are loaded for proposal diff comparisons.
    ref.watch(libraryControllerProvider);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : IconButton(
                tooltip: 'Back to Songbook',
                icon: const Icon(Icons.home_outlined),
                onPressed: () => context.go(AppRoutes.top),
              ),
        title: const Text('Feedback & Proposals'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              unawaited(_loadInbox());
              unawaited(_loadProposals());
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Inbox'),
                  if (_unreadTotal > 0) ...[
                    const SizedBox(width: 6),
                    Badge(label: Text('$_unreadTotal')),
                  ],
                ],
              ),
            ),
            const Tab(text: 'My Proposals'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildInboxTab(colorScheme),
          _buildProposalsTab(colorScheme),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewThreadDialog,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('New message'),
      ),
    );
  }

  Widget _buildInboxTab(ColorScheme colorScheme) {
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
                'Could not load inbox',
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
                label: const Text('Retry'),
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
                    'No email needed. Replies arrive right here and inactive threads are automatically deleted after 90 days.',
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
          child: _threads.isEmpty
              ? Center(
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
                          'No conversations yet',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Report a bug, request a missing song, or send general feedback. You can read replies right here.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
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
                            ? _categoryLabel(thread.category)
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
                            : '${_categoryLabel(thread.category)} · ${thread.status}',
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
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                          if (thread.isClosed)
                            Text(
                              'Closed',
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
      ],
    );
  }

  Widget _buildProposalsTab(ColorScheme colorScheme) {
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
                'Could not load proposals',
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
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_proposals.isEmpty) {
      return Center(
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
                'No song proposals yet',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Open any song in My Songs and choose "Propose to catalog" to submit a new song or an improvement.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 84),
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
          title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              if (p.artist.isNotEmpty) p.artist,
              if (p.originalSongId != null) 'Update to catalog song',
              if (p.reviewerNote != null && p.reviewerNote!.isNotEmpty)
                'Note: ${p.reviewerNote}',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: _ProposalStatusChip(status: p.status),
          onTap: () => _showProposalDetails(p),
        );
      },
    );
  }
}

String _categoryLabel(String category) {
  return switch (category.toLowerCase()) {
    'missing_song' => 'Missing song',
    'bug' => 'Bug report',
    _ => 'Feedback',
  };
}

class _ProposalStatusChip extends StatelessWidget {
  const _ProposalStatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final lower = status.toLowerCase();
    final (label, bg, fg) = switch (lower) {
      'approved' => (
        'Approved',
        Colors.green.withValues(alpha: 0.2),
        Theme.of(context).brightness == Brightness.dark
            ? Colors.lightGreenAccent.shade100
            : Colors.green.shade900,
      ),
      'rejected' => ('Rejected', colorScheme.errorContainer, colorScheme.error),
      _ => (
        'Pending',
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
    final message = _messageCtrl.text.trim();
    if (message.isEmpty) {
      setState(() => _error = 'Please enter a message.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final subject = _subjectCtrl.text.trim().isEmpty
          ? _categoryLabel(_category)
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
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Send feedback'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final cat in const ['feedback', 'missing_song', 'bug'])
                    ChoiceChip(
                      label: Text(_categoryLabel(cat)),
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
                decoration: const InputDecoration(
                  labelText: 'Subject (optional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _messageCtrl,
                enabled: !_sending,
                maxLines: 5,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Message',
                  hintText: 'Share details, song requests, or steps to reproduce...',
                  border: OutlineInputBorder(),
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _sending ? null : _submit,
          child: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Send'),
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
    super.dispose();
  }

  Future<void> _loadThread() async {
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
        } catch (_) {}
      }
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

  Future<void> _sendReply() async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref
          .read(accountServiceProvider)
          .replyFeedbackThread(widget.threadId, text);
      _replyCtrl.clear();
      await _loadThread();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reply failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteThread() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: const Text(
          'This removes the entire feedback thread from the server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final thread = _thread;
    final title = thread?.subject.isNotEmpty == true
        ? thread!.subject
        : (widget.initialSubject ?? 'Conversation');

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loadThread,
          ),
          IconButton(
            tooltip: 'Delete thread',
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
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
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
                                          : 'Songbook Admin')
                                    : 'You',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(msg.body),
                              if (msg.createdAt != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  formatShortDateTime(msg.createdAt),
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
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
                                decoration: const InputDecoration(
                                  hintText: 'Write a reply...',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'Send reply',
                              onPressed: _sending ? null : _sendReply,
                              icon: _sending
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.send),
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
                      'This thread is closed. Start a new message if you need more help.',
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
  final submitted = await showDialog<SongProposal>(
    context: context,
    builder: (dialogContext) => _ProposeSongDialog(song: song),
  );
  if (submitted == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('Submitted "${submitted.title}" for review'),
      action: SnackBarAction(
        label: 'View',
        onPressed: () => unawaited(context.push(AppRoutes.feedback)),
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

class _ProposeSongDialogState extends ConsumerState<_ProposeSongDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _languageCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _noteCtrl;

  bool _submitting = false;
  String? _error;
  String? _formatWarning;

  @override
  void initState() {
    super.initState();
    final s = widget.song;
    _titleCtrl = TextEditingController(text: s.title);
    _artistCtrl = TextEditingController(text: s.artist ?? '');
    _languageCtrl = TextEditingController(
      text: (s.language != null && s.language!.trim().isNotEmpty)
          ? s.language!.trim().toLowerCase()
          : detectSongLanguage(s.title, s.content),
    );
    _keyCtrl = TextEditingController(text: s.key ?? '');
    _noteCtrl = TextEditingController();

    final settings = ref.read(libraryControllerProvider).settings;
    final transformer = ChordsEditorTransformer(
      chordsNotation: s.chordsNotation ?? settings.chordsNotation,
      forceSharpNotes: settings.forceSharpNotes,
      trimWhitespaces: settings.trimWhitespaces,
    );
    _formatWarning = transformer.quietValidate(s.content);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _languageCtrl.dispose();
    _keyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Please enter a song title.');
      return;
    }
    if (widget.song.content.trim().isEmpty) {
      setState(() => _error = 'Song lyrics cannot be empty.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final metadata = Map<String, Object?>.of(widget.song.metadata);
      final note = _noteCtrl.text.trim();
      if (note.isNotEmpty) {
        metadata['submitter_note'] = note;
      }
      final proposal = await ref
          .read(accountServiceProvider)
          .submitProposal(
            title: title,
            artist: _artistCtrl.text.trim(),
            content: widget.song.content,
            language: _languageCtrl.text.trim().isEmpty
                ? null
                : _languageCtrl.text.trim().toLowerCase(),
            key: _keyCtrl.text.trim().isEmpty ? null : _keyCtrl.text.trim(),
            metadata: metadata.isEmpty ? null : metadata,
            originalSongId: widget.song.originalSongId,
            appVersion: '2.0.0',
          );
      if (!mounted) return;
      Navigator.of(context).pop(proposal);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final library = ref.watch(libraryControllerProvider);
    final original = widget.song.originalSongId == null
        ? null
        : library.publicSongs
              .where((s) => s.id == widget.song.originalSongId)
              .firstOrNull;

    return AlertDialog(
      title: Text(
        original != null ? 'Propose Song Improvement' : 'Propose to Catalog',
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_formatWarning != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: colorScheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _formatWarning!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            unawaited(context.push(AppRoutes.editorTutorial));
                          },
                          child: const Text('Open Chord Format Guide'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (original != null) ...[
                Text(
                  'Improvement to "${original.title}" (${original.artistsDisplay})',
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
                decoration: const InputDecoration(
                  labelText: 'Title',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _artistCtrl,
                enabled: !_submitting,
                decoration: const InputDecoration(
                  labelText: 'Artist',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _languageCtrl,
                      enabled: !_submitting,
                      decoration: const InputDecoration(
                        labelText: 'Language (auto)',
                        hintText: 'en, pl, de...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _keyCtrl,
                      enabled: !_submitting,
                      decoration: const InputDecoration(
                        labelText: 'Key (optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                enabled: !_submitting,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Note for reviewer (optional)',
                  hintText: 'What did you fix or add?',
                  border: OutlineInputBorder(),
                  isDense: true,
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
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _submit,
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.publish_outlined, size: 18),
          label: const Text('Submit proposal'),
        ),
      ],
    );
  }
}

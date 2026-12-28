import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/models.dart';
import '../../l10n/app_strings.dart';
import '../catalog/library_controller.dart';
import '../catalog/string_simplifier.dart';
import 'admin_service.dart';

String _normalizeArtistKey(String value) {
  return StringSimplifier.simplify(
    value.trim().replaceAll(RegExp(r'\s+'), ' '),
  );
}

/// Resolves a list of known official catalog artists extracted from
/// `library.publicSongs` plus any optional [extraArtists], sorted alphabetically.
List<Artist> collectCatalogArtists(
  LibraryState library, {
  Iterable<Artist> extraArtists = const [],
}) {
  final byId = <String, Artist>{};
  for (final a in extraArtists) {
    byId[a.id] = a;
  }
  for (final s in library.publicSongs) {
    for (final a in s.artists) {
      byId.putIfAbsent(a.id, () => a);
    }
  }
  final list = byId.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return list;
}

/// Attempts to match a comma-separated artist string (e.g. from a user proposal
/// or song request) against official catalog artists using diacritic-insensitive
/// normalized matching.
({List<Artist> matched, List<String> unmatched}) matchProposalArtists(
  String? rawArtist,
  List<Artist> catalogArtists,
) {
  if (rawArtist == null || rawArtist.trim().isEmpty) {
    return (matched: const [], unmatched: const []);
  }
  final byNorm = <String, Artist>{};
  for (final a in catalogArtists) {
    byNorm.putIfAbsent(_normalizeArtistKey(a.name), () => a);
  }
  final matched = <Artist>[];
  final matchedIds = <String>{};
  final unmatched = <String>[];

  final fullNorm = _normalizeArtistKey(rawArtist);
  final direct = byNorm[fullNorm];
  if (direct != null) {
    return (matched: [direct], unmatched: const []);
  }

  for (final part in rawArtist.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final found = byNorm[_normalizeArtistKey(trimmed)];
    if (found != null) {
      if (matchedIds.add(found.id)) {
        matched.add(found);
      }
    } else {
      unmatched.add(trimmed);
    }
  }
  return (matched: matched, unmatched: unmatched);
}

/// Smart multi-artist chip picker backed by official catalog artists, featuring:
/// - Diacritic-insensitive search suggestions
/// - Duplicate/near-match warning when typing a spelling close to an existing artist
/// - Inline "+ Create artist" button via `POST /api/v2/admin/artists`
class AdminArtistPicker extends ConsumerStatefulWidget {
  const AdminArtistPicker({
    super.key,
    required this.selectedArtists,
    required this.onChanged,
    this.initialSearchText,
    this.enabled = true,
  });

  final List<Artist> selectedArtists;
  final ValueChanged<List<Artist>> onChanged;
  final String? initialSearchText;
  final bool enabled;

  @override
  ConsumerState<AdminArtistPicker> createState() => _AdminArtistPickerState();
}

class _AdminArtistPickerState extends ConsumerState<AdminArtistPicker> {
  late final TextEditingController _queryCtrl;
  final List<Artist> _extraArtists = <Artist>[];
  bool _creating = false;
  String? _createError;

  @override
  void initState() {
    super.initState();
    _queryCtrl = TextEditingController(text: widget.initialSearchText ?? '');
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  void _addArtist(Artist artist) {
    if (widget.selectedArtists.any((a) => a.id == artist.id)) return;
    widget.onChanged([...widget.selectedArtists, artist]);
    setState(() {
      _queryCtrl.clear();
      _createError = null;
    });
  }

  void _removeArtist(Artist artist) {
    widget.onChanged(
      widget.selectedArtists.where((a) => a.id != artist.id).toList(),
    );
  }

  void _moveArtist(int fromIndex, int toIndex) {
    if (toIndex < 0 || toIndex >= widget.selectedArtists.length) return;
    final next = List<Artist>.of(widget.selectedArtists);
    final moved = next.removeAt(fromIndex);
    next.insert(toIndex, moved);
    widget.onChanged(next);
  }

  Future<void> _createArtistInline(String rawName) async {
    final name = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty || _creating) return;
    setState(() {
      _creating = true;
      _createError = null;
    });
    try {
      final created = await ref.read(adminServiceProvider).createArtist(name);
      await ref
          .read(libraryControllerProvider.notifier)
          .applyOfficialArtistUpsert(created);
      if (!mounted) return;
      _extraArtists.add(created);
      _addArtist(created);
      setState(() => _creating = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _createError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final library = ref.watch(libraryControllerProvider);
    final allArtists = collectCatalogArtists(
      library,
      extraArtists: _extraArtists,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final query = _queryCtrl.text.trim();
    final normQuery = _normalizeArtistKey(query);
    final selectedIds = widget.selectedArtists.map((a) => a.id).toSet();

    final suggestions = <Artist>[];
    Artist? exactNormalizedMatch;
    if (normQuery.isNotEmpty) {
      for (final a in allArtists) {
        final normA = _normalizeArtistKey(a.name);
        if (normA == normQuery) {
          exactNormalizedMatch ??= a;
        }
        if (selectedIds.contains(a.id)) continue;
        if (normA.contains(normQuery)) {
          suggestions.add(a);
          if (suggestions.length >= 6) break;
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.selectedArtists.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < widget.selectedArtists.length; i++)
                Material(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.65,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          i == 0 && widget.selectedArtists.length > 1
                              ? Icons.star_outline
                              : Icons.person_outline,
                          size: 16,
                          color: i == 0 && widget.selectedArtists.length > 1
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        if (widget.selectedArtists.length > 1)
                          Text(
                            '${i + 1}. ',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.primary,
                                ),
                          ),
                        Text(widget.selectedArtists[i].name),
                        if (widget.enabled &&
                            widget.selectedArtists.length > 1 &&
                            i > 0)
                          IconButton(
                            key: ValueKey<String>('admin_artist_move_left_$i'),
                            tooltip: s.t('Move earlier', 'Przesuń wcześniej'),
                            icon: const Icon(Icons.chevron_left, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _moveArtist(i, i - 1),
                          ),
                        if (widget.enabled &&
                            widget.selectedArtists.length > 1 &&
                            i < widget.selectedArtists.length - 1)
                          IconButton(
                            key: ValueKey<String>('admin_artist_move_right_$i'),
                            tooltip: s.t('Move later', 'Przesuń później'),
                            icon: const Icon(Icons.chevron_right, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _moveArtist(i, i + 1),
                          ),
                        if (widget.enabled)
                          IconButton(
                            key: ValueKey<String>('admin_artist_remove_$i'),
                            tooltip: s.deleteLabel,
                            icon: const Icon(Icons.close, size: 16),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                _removeArtist(widget.selectedArtists[i]),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          key: const ValueKey<String>('admin_artist_search_field'),
          controller: _queryCtrl,
          enabled: widget.enabled && !_creating,
          decoration: InputDecoration(
            labelText: s.t('Artists (search or create)', 'Artyści (szukaj lub utwórz)'),
            hintText: s.t('Type artist name...', 'Wpisz nazwę artysty...'),
            prefixIcon: const Icon(Icons.person_search_outlined, size: 20),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: s.clearLabel,
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => setState(() {
                      _queryCtrl.clear();
                      _createError = null;
                    }),
                  ),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) => setState(() => _createError = null),
        ),
        if (exactNormalizedMatch != null &&
            !selectedIds.contains(exactNormalizedMatch.id)) ...[
          const SizedBox(height: 6),
          Material(
            color: colorScheme.primaryContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(8),
            child: ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              leading: Icon(
                Icons.auto_fix_high_outlined,
                size: 18,
                color: colorScheme.primary,
              ),
              title: Text(
                s.t(
                  'Existing artist match: ${exactNormalizedMatch.name}',
                  'Pasujący artysta w katalogu: ${exactNormalizedMatch.name}',
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: TextButton(
                onPressed: widget.enabled
                    ? () => _addArtist(exactNormalizedMatch!)
                    : null,
                child: Text(s.t('Use existing', 'Użyj istniejącego')),
              ),
            ),
          ),
        ],
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final artist in suggestions)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(artist.name),
                  onPressed: widget.enabled ? () => _addArtist(artist) : null,
                ),
            ],
          ),
        ],
        if (query.isNotEmpty && exactNormalizedMatch == null) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('admin_create_artist_inline_btn'),
              onPressed: (widget.enabled && !_creating)
                  ? () => unawaited(_createArtistInline(query))
                  : null,
              icon: _creating
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.person_add_outlined, size: 18),
              label: Text(
                s.t(
                  'Create new artist "$query"',
                  'Utwórz nowego artystę "$query"',
                ),
              ),
            ),
          ),
        ],
        if (_createError != null) ...[
          const SizedBox(height: 4),
          Text(
            _createError!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

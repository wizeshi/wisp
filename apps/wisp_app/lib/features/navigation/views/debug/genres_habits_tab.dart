// Copyright © 2026 wizeshi

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';

import 'debug_components.dart';

class GenresHabitsTab extends StatefulWidget {
  final EdgeInsetsGeometry padding;

  const GenresHabitsTab({super.key, required this.padding});

  @override
  State<GenresHabitsTab> createState() => _GenresHabitsTabState();
}

class _GenresHabitsTabState extends State<GenresHabitsTab> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _lookupController = TextEditingController();
  bool _sortByFrequency = true;
  bool _isLookingUp = false;
  List<String>? _liveLookupGenres;
  String? _liveLookupError;

  @override
  void dispose() {
    _searchController.dispose();
    _lookupController.dispose();
    super.dispose();
  }

  Future<void> _performLiveLookup() async {
    final input = _lookupController.text.trim();
    if (input.isEmpty) return;

    setState(() {
      _isLookingUp = true;
      _liveLookupError = null;
      _liveLookupGenres = null;
    });

    try {
      final metadataManager = context.read<MetadataManager>();
      final cleanId = input.contains(':') ? input.split(':').last : input;
      final genres = await metadataManager.getTrackGenres(cleanId);
      if (mounted) {
        setState(() {
          _liveLookupGenres = genres;
          _isLookingUp = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _liveLookupError = e.toString();
          _isLookingUp = false;
        });
      }
    }
  }

  String _formatCompletedTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Consumer<ListeningHabitsService>(
      builder: (context, habits, _) {
        final uniqueGenresSet = habits.allUniqueGenres;
        final frequencyMap = habits.genreFrequency;
        final searchQuery = _searchController.text.toLowerCase().trim();

        var displayGenres = uniqueGenresSet
            .where((g) => searchQuery.isEmpty || g.toLowerCase().contains(searchQuery))
            .toList();

        if (_sortByFrequency) {
          displayGenres.sort((a, b) {
            final fA = frequencyMap[a] ?? 0;
            final fB = frequencyMap[b] ?? 0;
            if (fB != fA) return fB.compareTo(fA);
            return a.compareTo(b);
          });
        } else {
          displayGenres.sort();
        }

        return WispSingleChildScrollView(
          padding: widget.padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DebugSectionCard(
                title: 'Habits Summary',
                children: [
                  DebugMetricGrid(
                    minTileWidth: 165,
                    maxColumns: 3,
                    children: [
                      DebugMetricTile(
                        label: 'Unique Genres',
                        value: '${uniqueGenresSet.length}',
                      ),
                      DebugMetricTile(
                        label: 'Total Records',
                        value: '${habits.history.length}',
                      ),
                      DebugMetricTile(
                        label: 'Languages Detected',
                        value:
                            '${habits.history.expand((r) => r.languages).toSet().length}',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DebugSectionCard(
                title: 'Live Track Genre Lookup',
                leading: Icon(
                  Icons.bolt_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  size: 18,
                ),
                children: [
                  Text(
                    'Test any Track ID or URI against the active metadata cartridge:',
                    style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _lookupController,
                          style: const TextStyle(
                            fontSize: 13,
                            fontFamily: 'monospace',
                          ),
                          decoration: InputDecoration(
                            hintText: 'e.g. 3I0w0pdn5s2W44gGmBxsa0',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            filled: true,
                            fillColor: colors.inputFill,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: colors.borderSubtle),
                            ),
                          ),
                          onSubmitted: (_) => _performLiveLookup(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _isLookingUp ? null : _performLiveLookup,
                        icon: _isLookingUp
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.search_rounded, size: 16),
                        label: const Text('Lookup'),
                      ),
                    ],
                  ),
                  if (_liveLookupGenres != null)
                    _liveLookupGenres!.isEmpty
                        ? Text(
                            'No genres returned for this track.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.textSecondary,
                            ),
                          )
                        : Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final g in _liveLookupGenres!)
                                Chip(
                                  label: Text(
                                    g,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                            ],
                          ),
                  if (_liveLookupError != null)
                    SelectableText(
                      'Error: $_liveLookupError',
                      style: TextStyle(
                        color: debugErrorColor(context),
                        fontSize: 12.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DebugSectionCard(
                title: 'All Available Genres (${displayGenres.length})',
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => setState(
                          () => _sortByFrequency = !_sortByFrequency,
                        ),
                        icon: Icon(
                          _sortByFrequency
                              ? Icons.sort_rounded
                              : Icons.sort_by_alpha_rounded,
                          size: 16,
                        ),
                        label: Text(
                          _sortByFrequency ? 'Frequency' : 'A–Z',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: uniqueGenresSet.isEmpty
                            ? null
                            : () => copyDebugValue(
                                context,
                                jsonEncode(uniqueGenresSet.toList()),
                                'Genres JSON',
                              ),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy JSON'),
                      ),
                      OutlinedButton.icon(
                        onPressed: uniqueGenresSet.isEmpty
                            ? null
                            : () => copyDebugValue(
                                context,
                                uniqueGenresSet.join(', '),
                                'Genres list',
                              ),
                        icon: const Icon(Icons.list_rounded, size: 16),
                        label: const Text('Copy List'),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Filter unique genres...',
                      prefixIcon: const Icon(Icons.filter_list_rounded, size: 18),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: colors.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: colors.borderSubtle),
                      ),
                    ),
                  ),
                  if (uniqueGenresSet.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'No genres logged yet.',
                          style: TextStyle(color: colors.textMuted),
                        ),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final genre in displayGenres)
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () =>
                                copyDebugValue(context, genre, 'Genre "$genre"'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceSubtle,
                                border: Border.all(
                                  color: colors.borderSubtle,
                                  width: 0.8,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                (frequencyMap[genre] ?? 0) > 0
                                    ? '$genre · ${frequencyMap[genre]}'
                                    : genre,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              if (habits.history.isNotEmpty) ...[
                const SizedBox(height: 16),
                DebugSectionCard(
                  title: 'Track Playback History (${habits.history.length})',
                  children: [
                    for (final record in habits.history.reversed.take(40))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: colors.borderSubtle,
                            width: 0.7,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          record.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (record.isIngested)
                                        Container(
                                          margin: const EdgeInsets.only(left: 6),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.inputFill,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            'Imported',
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: colors.textMuted,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      record.artistNames.join(', '),
                                      if (record.albumName != null &&
                                          record.albumName!.isNotEmpty)
                                        record.albumName!,
                                      if (record.releaseYear != null)
                                        '(${record.releaseYear})',
                                      if (record.languages.isNotEmpty)
                                        'Lang: ${record.languages.join(', ')}',
                                    ].join(' · '),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  if (record.genres.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        for (final g in record.genres)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              g,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _formatCompletedTime(record.completedAt),
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textMuted,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

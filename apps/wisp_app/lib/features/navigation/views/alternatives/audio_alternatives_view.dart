// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/inputs/owned_text_controller_builder.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';

import 'package:wisp/services/audio/wisp_audio_handler.dart';

/// Selection result from the alternatives view.
class AudioAlternativeSelection {
  final String cartridgeID;
  final String mediaId;
  final bool isClear;

  AudioAlternativeSelection({
    required this.cartridgeID,
    required this.mediaId,
    this.isClear = false,
  });
}

class AudioAlternativesPageView extends StatelessWidget {
  final String trackId;

  const AudioAlternativesPageView({super.key, required this.trackId});

  @override
  Widget build(BuildContext context) {
    final current = context.select<WispAudioHandler, GenericSong?>(
      (p) => p.currentTrack,
    );
    if (current != null && current.id == trackId) {
      return AudioAlternativesView(track: current);
    }
    final fallbackSource =
        context.read<MetadataManager?>()?.activeCartridgeId ?? '';
    final fallbackSong = GenericSong(
      id: trackId,
      source: fallbackSource,
      title: context.l10n.alternativesCurrentTrack,
      durationSecs: 0,
      explicit: false,
      artists: const [],
      thumbnailUrl: '',
    );
    return AudioAlternativesView(track: fallbackSong);
  }
}

class AudioAlternativesView extends StatefulWidget {
  final GenericSong track;

  const AudioAlternativesView({super.key, required this.track});

  @override
  State<AudioAlternativesView> createState() => _AudioAlternativesViewState();
}

class _AudioAlternativesViewState extends State<AudioAlternativesView> {
  final AudioSourceManager _sourceManager = AudioSourceManager.instance;
  final AudioMappingStore _mappingStore = AudioMappingStore.instance;

  String? _selectedCartridgeId;
  List<AudioTrackCandidate> _candidates = const [];
  bool _isLoading = true;
  String? _error;
  int _searchSeq = 0;

  String get _artistNames => widget.track.artists.map((a) => a.name).join(', ');
  String get _canonicalKey => AudioMappingStore.canonicalKey(
        title: widget.track.title,
        artists: widget.track.artists.map((a) => a.name),
      );

  String? _resolveInitialCartridgeId() {
    final prefs = context.read<PreferencesProvider>();
    final ordered = _sourceManager.getOrderedSources(prefs);
    if (ordered.isEmpty) return null;
    final existingMappings = _mappingStore.getMappings(_canonicalKey);
    final override = existingMappings.where((m) => m.manualOverride).firstOrNull;
    if (override != null && ordered.any((s) => s.id == override.cartridgeID)) {
      return override.cartridgeID;
    }
    if (existingMappings.isNotEmpty &&
        ordered.any((s) => s.id == existingMappings.first.cartridgeID)) {
      return existingMappings.first.cartridgeID;
    }
    return ordered.first.id;
  }

  @override
  void initState() {
    super.initState();
    _selectedCartridgeId = _resolveInitialCartridgeId();
    _runSearch();
  }

  @override
  void didUpdateWidget(covariant AudioAlternativesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id ||
        oldWidget.track.title != widget.track.title ||
        oldWidget.track.source != widget.track.source) {
      _selectedCartridgeId = _resolveInitialCartridgeId();
      _candidates = const [];
      _error = null;
      _runSearch();
    }
  }

  Future<void> _runSearch() async {
    final seq = ++_searchSeq;
    final cartridgeId = _selectedCartridgeId;
    if (cartridgeId == null) {
      setState(() {
        _isLoading = false;
        _candidates = const [];
        _error = context.l10n.alternativesNoCartridge;
      });
      return;
    }

    final source = _sourceManager.getSource(cartridgeId);
    if (source == null) {
      setState(() {
        _isLoading = false;
        _candidates = const [];
        _error = context.l10n.alternativesCartridgeNotFound(cartridgeId);
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final query = AudioSearchQuery(
        title: widget.track.title,
        artists: widget.track.artists.map((a) => a.name).toList(),
        album: widget.track.album?.title,
        durationSecs: widget.track.durationSecs,
        trackId: widget.track.id,
        metadataSource: widget.track.source,
      );

      final candidates = await source.searchAudio(query);

      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _candidates = candidates;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _useManualId() async {
    final cartridgeId = _selectedCartridgeId ?? 'youtube';
    final existing = _mappingStore.getMapping(_canonicalKey, cartridgeId)?.mediaID ?? '';

    final rawMediaId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => OwnedTextControllerBuilder(
        initialText: existing,
        builder: (dialogContext, controller) => AlertDialog(
          title: Text(dialogContext.l10n.alternativesCustomIdTitle(cartridgeId)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dialogContext.l10n.alternativesCustomIdPrompt(cartridgeId),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  hintText: cartridgeId == 'youtube' ? 'e.g., dQw4w9WgXcQ' : 'e.g., 12345678',
                ),
                autofocus: true,
              ),
            ],
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(dialogContext.l10n.commonCancel),
            ),
            GenericElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: Text(dialogContext.l10n.commonSave),
            ),
          ],
        ),
      ),
    );

    if (rawMediaId == null || !mounted) return;

    final trimmed = rawMediaId.trim();
    if (trimmed.isEmpty) {
      await _mappingStore.removeMapping(_canonicalKey, cartridgeID: cartridgeId);
      if (!mounted) return;
      Navigator.pop(
        context,
        AudioAlternativeSelection(cartridgeID: cartridgeId, mediaId: '', isClear: true),
      );
    } else {
      await _mappingStore.setMapping(
        _canonicalKey,
        AudioMappingItem(
          cartridgeID: cartridgeId,
          mediaID: trimmed,
          manualOverride: true,
        ),
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        AudioAlternativeSelection(cartridgeID: cartridgeId, mediaId: trimmed),
      );
    }
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    context.select<PreferencesProvider, String>(
      (p) =>
          '${p.getCartridgeOrder('audio').join(',')}|${_sourceManager.sources.keys.where((id) => !p.isCartridgeEnabled(id, type: 'audio')).join(',')}',
    );
    final prefs = context.read<PreferencesProvider>();
    final availableSources = _sourceManager.getOrderedSources(prefs);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.alternativesPageTitle),
        actions: [
          if (availableSources.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _selectedCartridgeId,
                  icon: Icon(
                    Icons.arrow_drop_down,
                    color: context.colors.textSecondary,
                  ),
                  dropdownColor: context.colors.surfaceElevated,
                  items: availableSources.map((s) {
                    return DropdownMenuItem<String>(
                      value: s.id,
                      child: Text(
                        s.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    );
                  }).toList(),
                  onChanged: (newId) {
                    if (newId != null && newId != _selectedCartridgeId) {
                      setState(() {
                        _selectedCartridgeId = newId;
                      });
                      _runSearch();
                    }
                  },
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            title: Text(
              widget.track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              _artistNames,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: _buildCurrentMappingBadge(),
          ),
          Divider(height: 1, color: context.colors.border),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget? _buildCurrentMappingBadge() {
    final colors = context.colors;
    final mappings = _mappingStore.getMappings(_canonicalKey);
    final currentCartridgeId = _selectedCartridgeId;
    final currentMapping = mappings.where((m) => m.cartridgeID == currentCartridgeId).firstOrNull;

    if (currentMapping == null) return null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: currentMapping.manualOverride
            ? Colors.green.withValues(alpha: 0.2)
            : colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: currentMapping.manualOverride ? Colors.green : colors.border,
          width: 1,
        ),
      ),
      child: Text(
        currentMapping.manualOverride
            ? context.l10n.alternativesManualOverride
            : context.l10n.alternativesMapped,
        style: TextStyle(
          fontSize: 11,
          color: currentMapping.manualOverride
              ? (colors.isDark ? Colors.green : Colors.green[700])
              : colors.textSecondary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              GenericFilledButton(
                onPressed: _runSearch,
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }

    final cartridgeId = _selectedCartridgeId ?? 'youtube';

    return WispListView.separated(
      padding: EdgeInsets.only(
        bottom: mobileBottomBarPadding(context, extra: 16),
      ),
      itemCount: _candidates.length + 1,
      separatorBuilder: (ctx, index) =>
          Divider(height: 1, color: ctx.colors.borderSubtle),
      itemBuilder: (context, index) {
        if (index == 0) {
          return ListTile(
            leading: const Icon(Icons.edit),
            title: Text(context.l10n.alternativesUseManualId),
            subtitle: Text(
              context.l10n.alternativesUseManualIdSub(cartridgeId),
            ),
            onTap: _useManualId,
          );
        }

        final candidate = _candidates[index - 1];
        final subtitleText =
            '${candidate.artist} • ${_formatDuration(candidate.duration)}';

        return GenericRow(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          playPosition: GenericRowPlayPosition.none,
          title: candidate.title,
          subtitle: subtitleText,
          artwork: ArtworkThumbnail(
            source: ArtworkSource.fromUrl(candidate.thumbnailUrl),
            size: ArtworkSize.small,
            fallbackIcon: Icons.music_note,
            semanticLabel: context.l10n.alternativesArtworkLabel(candidate.title),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (candidate.qualityLabel != null) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: context.colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    candidate.qualityLabel!,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Icon(
                Icons.chevron_right,
                color: context.colors.textMuted,
                size: 20,
              ),
            ],
          ),
          onTap: () async {
            // Save as manual override in canonical store
            await _mappingStore.setMapping(
              _canonicalKey,
              AudioMappingItem(
                cartridgeID: candidate.cartridgeId,
                mediaID: candidate.mediaId,
                manualOverride: true,
              ),
            );
            if (!context.mounted) return;
            Navigator.pop(
              context,
              AudioAlternativeSelection(
                cartridgeID: candidate.cartridgeId,
                mediaId: candidate.mediaId,
              ),
            );
          },
        );
      },
    );
  }
}


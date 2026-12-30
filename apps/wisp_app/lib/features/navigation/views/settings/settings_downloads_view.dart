// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class DownloadsSettingsPage extends StatelessWidget {
  const DownloadsSettingsPage({super.key});

  GenericSong _songFromCacheEntry(BuildContext context, CacheEntry entry) {
    final title = (entry.trackTitle?.trim().isNotEmpty ?? false)
        ? entry.trackTitle!
        : entry.trackId;
    final artist = (entry.artistName?.trim().isNotEmpty ?? false)
        ? entry.artistName!
        : context.l10n.commonUnknownArtist;
    return GenericSong(
      id: entry.trackId,
      source: entry.qualityInfo?.cartridgeId ?? 'local',
      title: title,
      artists: [
        GenericSimpleArtist(
          id: '',
          source: '',
          name: artist,
          thumbnailUrl: '',
        ),
      ],
      thumbnailUrl: '',
      durationSecs: 0,
      explicit: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        title: Text(context.l10n.downloadsTitle),
      ),
      body: ListenableBuilder(
        listenable: AudioCacheManager.instance,
        builder: (context, _) {
          final cacheManager = AudioCacheManager.instance;
          final activeDownloads = cacheManager.recentActiveDownloads;
          final downloadedTracks = cacheManager.downloadedTracks;

          if (activeDownloads.isEmpty && downloadedTracks.isEmpty) {
            return Center(
              child: Text(
                context.l10n.downloadsEmpty,
                style: TextStyle(color: colors.textMuted),
              ),
            );
          }

          return WispCustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
              if (activeDownloads.isNotEmpty) ...[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildSectionHeader(
                        context,
                        context.l10n.downloadsDownloadingHeader,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverFixedExtentList(
                    itemExtent: 64,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) =>
                          _buildActiveTile(context, activeDownloads[index]),
                      childCount: activeDownloads.length,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 20)),
              ],
              if (downloadedTracks.isNotEmpty) ...[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildSectionHeader(
                        context,
                        context.l10n.downloadsDownloadedHeader,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverFixedExtentList(
                    itemExtent: 64,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildCompletedTile(
                        context,
                        downloadedTracks[index],
                        downloadedTracks,
                        index,
                      ),
                      childCount: downloadedTracks.length,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String label) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.bold,
        color: context.colors.textMuted,
        letterSpacing: 1.5,
      ),
    );
  }

  Widget _buildActiveTile(BuildContext context, DownloadTask task) {
    final colors = context.colors;
    final isDownloading = task.status == DownloadStatus.downloading;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GenericRow(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        backgroundColor: colors.surface,
        playPosition: GenericRowPlayPosition.none,
        title: task.trackTitle,
        subtitle: task.artistName,
        artwork: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            isDownloading ? Icons.downloading : Icons.schedule,
            color: Theme.of(context).colorScheme.primary,
            size: 24,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<TrackDownloadProgress>(
              valueListenable: AudioCacheManager.instance.watchTrack(
                task.trackId,
              ),
              builder: (context, progressState, _) {
                final active =
                    progressState.status == TrackDownloadStatus.downloading ||
                    isDownloading;
                final statusLabel = active
                    ? context.l10n.downloadsStatusDownloading
                    : context.l10n.downloadsStatusQueued;
                final pct = (progressState.progress * 100)
                    .clamp(0, 100)
                    .toInt();
                return Text(
                  '$statusLabel • $pct%',
                  style: TextStyle(color: colors.textMuted, fontSize: 12),
                );
              },
            ),
            const SizedBox(width: 4),
            GenericIconButton(
              tooltip: context.l10n.downloadsCancelTooltip,
              icon: const Icon(Icons.close, size: 18),
              color: colors.textSecondary,
              onPressed: () {
                AudioCacheManager.instance.cancelDownload(task.trackId);
              },
            ),
          ],
        ),
        onTap: () {},
      ),
    );
  }

  Widget _buildCompletedTile(
    BuildContext context,
    CacheEntry entry,
    List<CacheEntry> allEntries,
    int index,
  ) {
    final colors = context.colors;
    final title = (entry.trackTitle?.trim().isNotEmpty ?? false)
        ? entry.trackTitle!
        : entry.trackId;
    final artist = (entry.artistName?.trim().isNotEmpty ?? false)
        ? entry.artistName!
        : context.l10n.commonUnknownArtist;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GenericRow(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        backgroundColor: colors.surface,
        playPosition: GenericRowPlayPosition.none,
        title: title,
        subtitle: '$artist • ${_formatDateTime(entry.downloadDate)}',
        artwork: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            Icons.download_done,
            color: Theme.of(context).colorScheme.primary,
            size: 24,
          ),
        ),
        trailing: GenericIconButton(
          tooltip: context.l10n.downloadsRemoveTooltip,
          icon: const Icon(Icons.delete_outline, size: 18),
          color: colors.textSecondary,
          onPressed: () {
            unawaited(AudioCacheManager.instance.removeFromCache(entry.trackId));
          },
        ),
        onTap: () {
          final queueSongs = allEntries
              .map((entry) => _songFromCacheEntry(context, entry))
              .toList(growable: false);
          unawaited(
            context.read<PlaybackCoordinator>().setQueue(
              queueSongs,
              startIndex: index,
              playbackContext: PlaybackContext(
                type: PlaybackContextType.unknown,
                id: 'downloads',
                name: context.l10n.downloadsTitle,
                source: queueSongs[index].source,
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatDateTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute';
  }
}

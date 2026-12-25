// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/settings/widgets/cache_deletion_dialog.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'mobile_settings_components.dart';

/// Mobile Storage & Downloads settings subpage: storage overview, downloads, cache behavior, limits, and trash.
class MobileStorageSettingsPage extends StatelessWidget {
  const MobileStorageSettingsPage({super.key});

  Future<void> _confirmPermanentDelete(
    BuildContext context,
    String playlistId,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dialogColors = ctx.colors;
        return AlertDialog(
          backgroundColor: dialogColors.surfaceElevated,
          title: Text(
            'Delete permanently',
            style: TextStyle(color: dialogColors.textPrimary),
          ),
          content: Text(
            'This will permanently delete the playlist and its thumbnail. '
            'This cannot be undone.',
            style: TextStyle(color: dialogColors.textSecondary),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'Cancel',
                style: TextStyle(color: dialogColors.textSecondary),
              ),
            ),
            GenericElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              backgroundColor: Colors.red[700],
              foregroundColor: Colors.white,
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm != true || !context.mounted) return;
    await context.read<LocalPlaylistState>().permanentlyDeletePlaylist(
      playlistId,
    );
    if (!context.mounted) return;
    context.showSuccessAlert('Playlist deleted');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final autoCacheColor = colors.isDark
        ? Colors.purpleAccent[100]!
        : Colors.purple[400]!;

    return MobileSettingsSubpageScaffold(
      title: 'Storage & Downloads',
      children: [
        ListenableBuilder(
          listenable: AudioCacheManager.instance,
          builder: (context, _) {
            final cacheManager = AudioCacheManager.instance;
            final userMB = cacheManager.userDownloadsSizeMB;
            final autoMB = cacheManager.autoCacheSizeMB;
            final maxMB = cacheManager.maxCacheSizeMB;
            final freeMB = (maxMB - (userMB + autoMB)).clamp(0, maxMB);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${cacheManager.currentCacheSizeMB} MB of $maxMB MB used',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${cacheManager.cachedTrackCount} tracks',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          height: 8,
                          child: Row(
                            children: [
                              if (userMB > 0)
                                Expanded(
                                  flex: userMB,
                                  child: Container(color: primary),
                                ),
                              if (autoMB > 0)
                                Expanded(
                                  flex: autoMB,
                                  child: Container(color: autoCacheColor),
                                ),
                              if (freeMB > 0)
                                Expanded(
                                  flex: freeMB,
                                  child: Container(color: colors.trackInactive),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        children: [
                          _LegendItem(
                            color: primary,
                            label: 'Downloaded ($userMB MB)',
                          ),
                          _LegendItem(
                            color: autoCacheColor,
                            label: 'Cached ($autoMB MB)',
                          ),
                          _LegendItem(
                            color: colors.textMuted,
                            label: 'Free ($freeMB MB)',
                          ),
                        ],
                      ),
                      if (cacheManager.isStorageFull)
                        _StorageAlertBanner(
                          icon: Icons.warning_amber_rounded,
                          color: Colors.redAccent,
                          textColor: colors.isDark
                              ? Colors.red[200]!
                              : Colors.red[900]!,
                          message:
                              'Cache limit reached. Auto-caching is paused to protect downloads.',
                        )
                      else if (cacheManager.storageStatus ==
                          StorageStatus.warning)
                        _StorageAlertBanner(
                          icon: Icons.info_outline_rounded,
                          color: colors.isDark
                              ? Colors.amberAccent
                              : Colors.amber[800]!,
                          textColor: colors.isDark
                              ? Colors.amber[200]!
                              : Colors.amber[900]!,
                          message:
                              'Storage is nearly full. Oldest cached tracks will be pruned.',
                        ),
                    ],
                  ),
                ),
                MobileSettingsActionTile(
                  leading: Icon(
                    Icons.download_outlined,
                    color: colors.textSecondary,
                    size: 22,
                  ),
                  title: 'Downloads',
                  subtitle: '${cacheManager.userDownloadCount} downloaded tracks',
                  showChevron: true,
                  onTap: () => AppNavigation.instance.openDownloads(),
                ),
                MobileSettingsActionTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: colors.isDark ? Colors.red[300] : Colors.red[700],
                    size: 22,
                  ),
                  title: 'Clear cache',
                  subtitle: 'Free up cached audio',
                  isDestructive: true,
                  showChevron: false,
                  onTap: () => CacheDeletionDialog.show(context),
                ),
                const MobileSettingsDivider(),
                MobileSettingsToggleTile(
                  title: 'Auto-cache while playing',
                  subtitle: 'Save tracks as you listen',
                  value: cacheManager.autoCacheEnabled,
                  onChanged: cacheManager.setAutoCacheEnabled,
                ),
                MobileSettingsToggleTile(
                  title: 'Wi-Fi only downloads',
                  subtitle: 'Avoid using mobile data',
                  value: cacheManager.wifiOnlyDownloads,
                  onChanged: cacheManager.setWifiOnlyDownloads,
                ),
                MobileSettingsToggleTile(
                  title: 'Network-only mode',
                  subtitle: 'Stream only, disable caching',
                  value: cacheManager.networkOnlyMode,
                  onChanged: cacheManager.setNetworkOnlyMode,
                ),
                const MobileSettingsDivider(),
                MobileSettingsSliderTile(
                  title: 'Max cache size',
                  valueLabel: '${cacheManager.maxCacheSizeMB} MB',
                  valueLabelBuilder: (v) => '${v.toInt()} MB',
                  value: cacheManager.maxCacheSizeMB.toDouble(),
                  min: 100,
                  max: 4096,
                  divisions: 19,
                  onChangeEnd: (value) {
                    cacheManager.setMaxCacheSize(value.toInt() * 1024 * 1024);
                  },
                ),
                MobileSettingsSliderTile(
                  title: 'Pre-cache next tracks',
                  valueLabel: '${cacheManager.preCacheCount} tracks',
                  valueLabelBuilder: (v) => '${v.toInt()} tracks',
                  value: cacheManager.preCacheCount.toDouble(),
                  min: 0,
                  max: 5,
                  divisions: 5,
                  onChangeEnd: (value) {
                    cacheManager.setPreCacheCount(value.toInt());
                  },
                ),
                MobileSettingsSliderTile(
                  title: 'Concurrent downloads',
                  valueLabel: '${cacheManager.maxConcurrentDownloads}',
                  valueLabelBuilder: (v) => '${v.toInt()}',
                  value: cacheManager.maxConcurrentDownloads.toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  onChangeEnd: (value) {
                    cacheManager.setMaxConcurrentDownloads(value.toInt());
                  },
                ),
              ],
            );
          },
        ),
        const MobileSettingsDivider(),
        const MobileSettingsSectionHeader('Trash'),
        Consumer<LocalPlaylistState>(
          builder: (context, trashState, _) {
            final trashed = trashState.trashedPlaylists;
            if (trashed.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      color: colors.textMuted,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'No trashed playlists',
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              );
            }

            return Column(
              children: trashed.map((playlist) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              playlist.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              playlist.authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GenericIconButton(
                        tooltip: 'Restore',
                        icon: Icon(Icons.restore_outlined, color: primary),
                        onPressed: () async {
                          await context
                              .read<LocalPlaylistState>()
                              .restorePlaylist(playlist.id);
                          if (!context.mounted) return;
                          context.showSuccessAlert('Playlist restored');
                        },
                      ),
                      GenericIconButton(
                        tooltip: 'Delete permanently',
                        icon: Icon(
                          Icons.delete_outline,
                          color: Colors.red[400],
                        ),
                        onPressed: () =>
                            _confirmPermanentDelete(context, playlist.id),
                      ),
                    ],
                  ),
                );
              }).toList(growable: false),
            );
          },
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
        ),
      ],
    );
  }
}

class _StorageAlertBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color textColor;
  final String message;

  const _StorageAlertBanner({
    required this.icon,
    required this.color,
    required this.textColor,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: textColor, fontSize: 12, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

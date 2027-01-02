// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/widgets/cache_deletion_dialog.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'desktop_settings_components.dart';

/// Desktop Storage & Downloads settings section: cache overview, behavior, limits, and trash.
class DesktopStorageSection extends StatelessWidget {
  const DesktopStorageSection({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.storage.localizedTitle(context.l10n),
          subtitle: SettingsCategory.storage.localizedSubtitle(context.l10n),
        ),
        ListenableBuilder(
          listenable: AudioCacheManager.instance,
          builder: (context, _) {
            final cacheManager = AudioCacheManager.instance;
            final userMB = cacheManager.userDownloadsSizeMB;
            final autoMB = cacheManager.autoCacheSizeMB;
            final maxMB = cacheManager.maxCacheSizeMB;
            final freeMB = (maxMB - (userMB + autoMB)).clamp(0, maxMB);
            final primary = Theme.of(context).colorScheme.primary;
            final autoCacheColor = colors.isDark
                ? Colors.purpleAccent[100]!
                : Colors.purple[400]!;
            final amber = colors.isDark
                ? Colors.amberAccent
                : Colors.amber[800]!;
            final destructiveColor = colors.isDark
                ? Colors.red[300]!
                : Colors.red[700]!;

            final (statusColor, statusLabel) =
                switch (cacheManager.storageStatus) {
                  StorageStatus.fullPaused => (
                    Colors.redAccent,
                    context.l10n.storageStatusFull,
                  ),
                  StorageStatus.warning => (
                    amber,
                    context.l10n.storageStatusWarning,
                  ),
                  StorageStatus.normal => (
                    primary,
                    context.l10n.storageStatusOperational,
                  ),
                };

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopSettingsGroup(
                  title: context.l10n.settingsOverviewGroup,
                  children: [
                    Padding(
                      padding: kDesktopSettingsRowPadding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.l10n.settingsStorageUsedOf(
                                        cacheManager.currentCacheSizeMB,
                                        maxMB,
                                      ),
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      context.l10n.storageTracksCachedTotal(
                                        cacheManager.cachedTrackCount,
                                      ),
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              DesktopSettingsStatusBadge(
                                label: statusLabel,
                                color: statusColor,
                                showDot: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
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
                                      child: Container(
                                        color: colors.trackInactive,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              _LegendItem(
                                color: primary,
                                label: context.l10n
                                    .storageLegendDownloadedCount(
                                      cacheManager.userDownloadCount,
                                      userMB,
                                    ),
                              ),
                              _LegendItem(
                                color: autoCacheColor,
                                label: context.l10n.storageLegendCachedCount(
                                  cacheManager.autoCacheCount,
                                  autoMB,
                                ),
                              ),
                              _LegendItem(
                                color: colors.textMuted,
                                label: context.l10n.storageLegendFreeMb(freeMB),
                              ),
                            ],
                          ),
                          if (cacheManager.isStorageFull) ...[
                            const SizedBox(height: 14),
                            DesktopSettingsInlineBanner(
                              icon: Icons.warning_amber_rounded,
                              color: Colors.redAccent,
                              textColor: colors.isDark
                                  ? Colors.red[200]
                                  : Colors.red[900],
                              message: context.l10n.storageDesktopFullBanner,
                            ),
                          ] else if (cacheManager.storageStatus ==
                              StorageStatus.warning) ...[
                            const SizedBox(height: 14),
                            DesktopSettingsInlineBanner(
                              icon: Icons.info_outline_rounded,
                              color: amber,
                              textColor: colors.isDark
                                  ? Colors.amber[200]
                                  : Colors.amber[900],
                              message: context.l10n.storageDesktopWarningBanner,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          GenericButton.outlinedIcon(
                            onPressed: () =>
                                openDesktopAudioCacheFolder(context),
                            icon: const Icon(
                              Icons.folder_open_outlined,
                              size: 16,
                            ),
                            label: Text(context.l10n.settingsOpenFolder),
                            foregroundColor: colors.textPrimary,
                            side: BorderSide(color: colors.border),
                            padding: kDesktopSettingsButtonPadding,
                          ),
                          GenericButton.outlinedIcon(
                            onPressed: () =>
                                AppNavigation.instance.openDownloads(),
                            icon: const Icon(Icons.download_outlined, size: 16),
                            label: Text(
                              context.l10n.storageDownloadsCountLabel(
                                cacheManager.userDownloadCount,
                              ),
                            ),
                            foregroundColor: colors.textPrimary,
                            side: BorderSide(color: colors.border),
                            padding: kDesktopSettingsButtonPadding,
                          ),
                          GenericButton.outlinedIcon(
                            onPressed: () => CacheDeletionDialog.show(context),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                            ),
                            label: Text(context.l10n.settingsClearCache),
                            foregroundColor: destructiveColor,
                            side: BorderSide(
                              color: destructiveColor.withValues(alpha: 0.5),
                            ),
                            padding: kDesktopSettingsButtonPadding,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                DesktopSettingsGroup(
                  title: context.l10n.settingsCachingBehaviorGroup,
                  children: [
                    DesktopSettingsToggleRow(
                      title: context.l10n.settingsAutoCacheTitle,
                      subtitle: context.l10n.settingsAutoCacheSubtitle,
                      value: cacheManager.autoCacheEnabled,
                      onChanged: cacheManager.setAutoCacheEnabled,
                    ),
                    DesktopSettingsToggleRow(
                      title: context.l10n.settingsNetworkOnlyTitle,
                      subtitle: context.l10n.settingsNetworkOnlySubtitle,
                      value: cacheManager.networkOnlyMode,
                      onChanged: cacheManager.setNetworkOnlyMode,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                DesktopSettingsGroup(
                  title: context.l10n.settingsLimitsGroup,
                  children: [
                    DesktopSettingsSliderRow(
                      title: context.l10n.settingsMaxCacheSizeTitle,
                      valueLabel: formatStorageCapMB(
                        cacheManager.maxCacheSizeMB,
                      ),
                      valueLabelBuilder: (v) =>
                          formatStorageCapMB(storageCapMBForStopIndex(v)),
                      value: storageCapStopIndexForMB(
                        cacheManager.maxCacheSizeMB,
                      ).toDouble(),
                      min: 0,
                      max: (kStorageCapStopsMB.length - 1).toDouble(),
                      divisions: kStorageCapStopsMB.length - 1,
                      onChangeEnd: (value) {
                        cacheManager.setMaxCacheSize(
                          storageCapMBForStopIndex(value) * 1024 * 1024,
                        );
                      },
                    ),
                    DesktopSettingsSliderRow(
                      title: context.l10n.settingsPreCacheCountTitle,
                      valueLabel: context.l10n.settingsTracksCount(
                        cacheManager.preCacheCount,
                      ),
                      valueLabelBuilder: (v) =>
                          context.l10n.settingsTracksCount(v.toInt()),
                      value: cacheManager.preCacheCount.toDouble(),
                      min: 0,
                      max: 5,
                      divisions: 5,
                      onChangeEnd: (value) {
                        cacheManager.setPreCacheCount(value.toInt());
                      },
                    ),
                    DesktopSettingsSliderRow(
                      title: context.l10n.settingsConcurrentDownloadsTitle,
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
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        const _DesktopTrashGroup(),
      ],
    );
  }
}

class _DesktopTrashGroup extends StatelessWidget {
  const _DesktopTrashGroup();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final localPlaylists = maybeWatchProvider<LocalPlaylistState>(context);
    final trashed = localPlaylists?.trashedPlaylists ?? const [];

    if (trashed.isEmpty) {
      return DesktopSettingsGroup(
        title: context.l10n.settingsTrashGroup,
        children: [
          Padding(
            padding: kDesktopSettingsRowPadding,
            child: Row(
              children: [
                Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: colors.textMuted,
                ),
                const SizedBox(width: 10),
                Text(
                  context.l10n.settingsNoTrashedPlaylists,
                  style: TextStyle(color: colors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return DesktopSettingsGroup(
      title: context.l10n.settingsTrashGroup,
      children: trashed.map((playlist) {
        return DesktopSettingsActionRow(
          title: playlist.title,
          subtitle: playlist.authorName,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GenericIconButton(
                tooltip: context.l10n.settingsRestore,
                icon: Icon(Icons.restore_outlined, color: primary, size: 20),
                onPressed: () async {
                  await context.read<LocalPlaylistState>().restorePlaylist(
                    playlist.id,
                  );
                  if (!context.mounted) return;
                  context.showSuccessAlert(context.l10n.settingsPlaylistRestored);
                },
              ),
              GenericIconButton(
                tooltip: context.l10n.settingsDeletePermanently,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.red[400],
                  size: 20,
                ),
                onPressed: () =>
                    confirmAndDeleteTrashedPlaylist(context, playlist.id),
              ),
            ],
          ),
        );
      }).toList(growable: false),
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

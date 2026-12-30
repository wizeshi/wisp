// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';

import 'mobile_settings_category.dart';
import 'mobile_settings_components.dart';

/// Main mobile Settings category hub.
class MobileSettingsHome extends StatefulWidget {
  final void Function(MobileSettingsCategory category)? onOpenCategory;
  final VoidCallback? onOpenMarketplace;
  final bool checkForUpdatesOnInit;

  const MobileSettingsHome({
    super.key,
    this.onOpenCategory,
    this.onOpenMarketplace,
    this.checkForUpdatesOnInit = true,
  });

  @override
  State<MobileSettingsHome> createState() => _MobileSettingsHomeState();
}

class _MobileSettingsHomeState extends State<MobileSettingsHome> {
  @override
  void initState() {
    super.initState();
    if (widget.checkForUpdatesOnInit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final prefs = context.read<PreferencesProvider>();
        CartridgesRepositoryService.instance.checkForUpdates(preferences: prefs);
      });
    }
  }

  void _openCategory(MobileSettingsCategory category) {
    if (widget.onOpenCategory != null) {
      widget.onOpenCategory!(category);
      return;
    }
    AppNavigation.instance.openSettingsSection(category.slug);
  }

  void _openMarketplace() {
    if (widget.onOpenMarketplace != null) {
      widget.onOpenMarketplace!();
      return;
    }
    AppNavigation.instance.openMarketplace();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final debugModeEnabled = context.select<PreferencesProvider, bool>(
      (p) => p.debugModeEnabled,
    );

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          context.l10n.settingsTitle,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final prefs = context.read<PreferencesProvider>();
          await CartridgesRepositoryService.instance.checkForUpdates(
            preferences: prefs,
            force: true,
          );
        },
        child: WispListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(0, 4, 0, bottomInset + 24),
        children: [
          MobileSettingsCategoryTile(
            icon: Icons.person_outline_rounded,
            title: context.l10n.settingsCatAccounts,
            description: Platform.isIOS
                ? context.l10n.settingsMobileAccountsSubIos
                : context.l10n.settingsMobileAccountsSub,
            onTap: () => _openCategory(MobileSettingsCategory.accounts),
          ),
          _buildMarketplaceTile(context),
          MobileSettingsCategoryTile(
            icon: Icons.palette_outlined,
            title: context.l10n.settingsCatAppearance,
            description: context.l10n.settingsMobileAppearanceSub,
            onTap: () => _openCategory(MobileSettingsCategory.appearance),
          ),
          MobileSettingsCategoryTile(
            icon: Icons.graphic_eq_rounded,
            title: context.l10n.settingsCatPlayback,
            description: context.l10n.settingsMobilePlaybackSub,
            onTap: () => _openCategory(MobileSettingsCategory.playback),
          ),
          _buildConnectionsTile(context),
          _buildStorageTile(context),
          if (debugModeEnabled)
            MobileSettingsCategoryTile(
              icon: Icons.code_rounded,
              title: context.l10n.settingsCatDeveloper,
              description: context.l10n.settingsMobileDeveloperSub,
              onTap: () => _openCategory(MobileSettingsCategory.developer),
            ),
          MobileSettingsCategoryTile(
            icon: Icons.info_outline_rounded,
            title: context.l10n.settingsCatAbout,
            description: context.l10n.settingsMobileAboutSub,
            onTap: () => _openCategory(MobileSettingsCategory.about),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildMarketplaceTile(BuildContext context) {
    final colors = context.colors;
    final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return ValueListenableBuilder<int>(
      valueListenable: CartridgesRepositoryService.instance.updatesAvailableCount,
      builder: (context, updateCount, _) {
        final hasUpdates = updateCount > 0;
        return MobileSettingsCategoryTile(
          icon: hasUpdates
              ? Icons.system_update_alt_rounded
              : Icons.storefront_outlined,
          iconColor: hasUpdates ? amberAccent : null,
          title: context.l10n.marketplaceTitle,
          description: context.l10n.settingsMobileMarketplaceSub,
          trailingBadge: hasUpdates
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: amberAccent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: amberAccent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    context.l10n.settingsUpdateCountBadge(updateCount),
                    style: TextStyle(
                      color: amberAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : null,
          onTap: _openMarketplace,
        );
      },
    );
  }

  Widget _buildConnectionsTile(BuildContext context) {
    final colors = context.colors;
    final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return Selector<DiscordService, bool>(
      selector: (_, discord) => !discord.isLinked && discord.sessionExpired,
      builder: (context, showWarningDot, _) {
        return MobileSettingsCategoryTile(
          icon: Icons.devices_rounded,
          title: context.l10n.settingsCatConnections,
          description: context.l10n.settingsMobileConnectionsSub,
          trailingBadge: showWarningDot
              ? _StatusDot(color: amberAccent)
              : null,
          onTap: () => _openCategory(MobileSettingsCategory.connections),
        );
      },
    );
  }

  Widget _buildStorageTile(BuildContext context) {
    final colors = context.colors;
    final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return ListenableBuilder(
      listenable: AudioCacheManager.instance,
      builder: (context, _) {
        final status = AudioCacheManager.instance.storageStatus;
        final dotColor = switch (status) {
          StorageStatus.fullPaused => Colors.redAccent,
          StorageStatus.warning => amberAccent,
          StorageStatus.normal => null,
        };

        return MobileSettingsCategoryTile(
          icon: Icons.storage_rounded,
          title: context.l10n.settingsCatStorage,
          description: context.l10n.settingsMobileStorageSub,
          trailingBadge: dotColor != null ? _StatusDot(color: dotColor) : null,
          onTap: () => _openCategory(MobileSettingsCategory.storage),
        );
      },
    );
  }
}

class _StatusDot extends StatelessWidget {
  final Color color;

  const _StatusDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

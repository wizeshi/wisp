// Copyright © 2026 wizeshi

import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/trusted_devices_dialog.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'mobile_settings_components.dart';

/// Mobile Connections settings subpage: LAN Handoff and simplified Discord integration.
class MobileConnectionsSettingsPage extends StatelessWidget {
  const MobileConnectionsSettingsPage({super.key});

  static const Color _discordBlurple = Color(0xFF5865F2);

  Future<void> _pickSecurityLevel(
    BuildContext context,
    HandoffSecurityLevel currentLevel,
  ) async {
    final l10n = context.l10n;
    final selected = await showMobileSettingsPickerSheet<HandoffSecurityLevel>(
      context: context,
      title: l10n.settingsSecurityLevelTitle,
      selectedValue: currentLevel,
      options: [
        MobileSettingsPickerOption(
          value: HandoffSecurityLevel.keyExchange,
          label: l10n.settingsSecurityKeyExchange,
          subtitle: l10n.settingsSecurityKeyExchangeSub,
        ),
        MobileSettingsPickerOption(
          value: HandoffSecurityLevel.pinBased,
          label: l10n.settingsSecurityPin,
          subtitle: l10n.settingsSecurityPinSub,
        ),
      ],
    );

    if (!context.mounted || selected == null || selected == currentLevel) {
      return;
    }

    await context.read<PreferencesProvider>().setHandoffSecurityLevel(selected);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.select<
      PreferencesProvider,
      ({
        bool lanConnectEnabled,
        HandoffSecurityLevel securityLevel,
        int trustedCount,
      })
    >(
      (prefs) => (
        lanConnectEnabled: prefs.lanConnectEnabled,
        securityLevel: prefs.handoffSecurityLevel,
        trustedCount: prefs.trustedDevices.length,
      ),
    );
    final trustedCount = state.trustedCount;
    final l10n = context.l10n;
    final trustedSubtitle = trustedCount == 0
        ? l10n.settingsTrustedAutoAllowed
        : l10n.settingsDeviceCount(trustedCount);

    return MobileSettingsSubpageScaffold(
      title: l10n.settingsCatConnections,
      children: [
        MobileSettingsToggleTile(
          title: l10n.settingsLanConnectTitle,
          subtitle: l10n.settingsLanHandOffShort,
          value: state.lanConnectEnabled,
          onChanged: (value) {
            context.read<PreferencesProvider>().setLanConnectEnabled(value);
          },
        ),
        MobileSettingsActionTile(
          title: l10n.settingsSecurityLevelTitle,
          subtitle: state.securityLevel == HandoffSecurityLevel.keyExchange
              ? l10n.settingsSecurityKeyExchange
              : l10n.settingsSecurityPin,
          showChevron: true,
          onTap: () => _pickSecurityLevel(context, state.securityLevel),
        ),
        MobileSettingsActionTile(
          title: l10n.settingsTrustedDevicesTitle,
          subtitle: trustedSubtitle,
          showChevron: true,
          onTap: () => TrustedDevicesDialog.show(context),
        ),
        const MobileSettingsDivider(),
        MobileSettingsSectionHeader(l10n.settingsHandoffCartridgesGroup),
        const _MobileHandoffCartridgesSection(),
        const MobileSettingsDivider(),
        MobileSettingsSectionHeader(l10n.settingsScrobblingGroup),
        const _MobileScrobblingSection(),
        const MobileSettingsDivider(),
        const MobileSettingsSectionHeader('Discord'),
        const _MobileDiscordSection(),
      ],
    );
  }
}

class _MobileHandoffCartridgesSection extends StatelessWidget {
  const _MobileHandoffCartridgesSection();

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.handoffCartridgesEnabled,
    );
    final prefs = context.read<PreferencesProvider>();
    final manager = maybeReadProvider<HandoffSourceManager>(context);

    return ListenableBuilder(
      listenable: Listenable.merge([?manager]),
      builder: (context, _) {
        final l10n = context.l10n;
        final active = manager == null
            ? const <String>[]
            : manager
                .getEnabledSources(prefs)
                .map((s) {
                  final raw =
                      manager.latestStatuses[s.id]?.state ?? 'disconnected';
                  final localized = switch (raw) {
                    'connected' => l10n.handoffStateConnected,
                    'connecting' => l10n.handoffStateConnecting,
                    'reconnecting' => l10n.handoffStateReconnecting,
                    'error' => l10n.handoffStateError,
                    _ => l10n.handoffStateDisconnected,
                  };
                  return '${s.name} ($localized)';
                })
                .toList(growable: false);
        final subtitle = active.isEmpty
            ? l10n.settingsNoHandoffCartridges
            : active.join(' · ');

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MobileSettingsToggleTile(
              title: l10n.settingsHandoffCartridgesTitle,
              subtitle: l10n.settingsHandoffCartridgesSubtitle,
              value: enabled,
              onChanged: (value) {
                context
                    .read<PreferencesProvider>()
                    .setHandoffCartridgesEnabled(value);
              },
            ),
            MobileSettingsActionTile(
              title: l10n.settingsActiveServicesTitle,
              subtitle: subtitle,
            ),
          ],
        );
      },
    );
  }
}

class _MobileScrobblingSection extends StatelessWidget {
  const _MobileScrobblingSection();

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.scrobblingEnabled,
    );
    final prefs = context.read<PreferencesProvider>();
    final manager = maybeReadProvider<ScrobbleSourceManager>(context);
    final tracker = maybeReadProvider<ScrobbleTrackerService>(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        ?manager,
        ?tracker,
      ]),
      builder: (context, _) {
        final activeNames = manager == null
            ? const <String>[]
            : manager
                .getEnabledSources(prefs)
                .map((s) => s.name)
                .toList(growable: false);
        final pendingCount = tracker?.pendingQueueCount ?? 0;
        final l10n = context.l10n;
        final subtitle = activeNames.isEmpty
            ? l10n.settingsNoScrobblingCartridges
            : (pendingCount > 0
                  ? l10n.settingsScrobblingActiveQueued(
                      activeNames.join(', '),
                      pendingCount,
                    )
                  : l10n.settingsScrobblingActive(activeNames.join(', ')));

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MobileSettingsToggleTile(
              title: l10n.settingsScrobblingGroup,
              subtitle: l10n.settingsScrobblingShortSub,
              value: enabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setScrobblingEnabled(value);
              },
            ),
            MobileSettingsActionTile(
              title: l10n.settingsActiveServicesTitle,
              subtitle: subtitle,
              onTap: pendingCount > 0 && tracker != null
                  ? () => tracker.flushRetryQueueNow()
                  : null,
            ),
          ],
        );
      },
    );
  }
}

class _MobileDiscordSection extends StatelessWidget {
  const _MobileDiscordSection();

  Future<void> _handleConnect(
    BuildContext context,
    DiscordService discord,
  ) async {
    try {
      await discord.linkAccount();
      if (!context.mounted) return;
      if (discord.isLinked) {
        context.showSuccessAlert(context.l10n.settingsDiscordConnected);
      }
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert(context.l10n.settingsDiscordConnectFailed('$e'));
    }
  }

  Future<void> _handleDisconnect(
    BuildContext context,
    DiscordService discord,
  ) async {
    try {
      await discord.unlinkAccount();
      if (!context.mounted) return;
      context.showSuccessAlert(context.l10n.settingsDiscordDisconnected);
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert(context.l10n.settingsDiscordDisconnectFailed('$e'));
    }
  }

  (Color, String) _linkedStatus(BuildContext context, DiscordService discord) {
    final colors = context.colors;
    final l10n = context.l10n;
    if (!discord.isPresenceEnabled) {
      return (colors.textMuted, l10n.settingsDiscordStatusPaused);
    }

    return switch (discord.connectionState) {
      DiscordConnectionState.connected => (
        Colors.green,
        l10n.settingsDiscordStatusConnected,
      ),
      DiscordConnectionState.connecting => (
        colors.isDark ? Colors.amber : Colors.amber[800]!,
        l10n.settingsDiscordStatusConnecting,
      ),
      DiscordConnectionState.offline => (
        colors.textMuted,
        l10n.settingsDiscordStatusOffline,
      ),
      DiscordConnectionState.authorizing ||
      DiscordConnectionState.sessionExpired ||
      DiscordConnectionState.unlinked => (
        colors.textMuted,
        l10n.settingsDiscordStatusIdle,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final discordPresenceEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.discordPresenceEnabled,
    );
    return Consumer<DiscordService>(
      builder: (context, discord, _) {
        final colors = context.colors;
        final isLinked = discord.isLinked;
        final isAuthorizing = discord.isAuthorizing;
        final user = discord.currentUser;
        final avatarUrl = user?.avatarUrl ?? '';
        final amberColor = colors.isDark ? Colors.amber : Colors.amber[800]!;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  _buildAvatar(isLinked, avatarUrl),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLinked && user != null
                              ? user.preferredName
                              : 'Discord',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        _buildStatusLine(
                          context,
                          discord,
                          isLinked: isLinked,
                          isAuthorizing: isAuthorizing,
                          username: user?.username ?? '',
                          amberColor: amberColor,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (isAuthorizing)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                child: GenericButton.outlinedIcon(
                  onPressed: discord.cancelLinking,
                  icon: const WispSpinner(size: 14, strokeWidth: 2),
                  label: Text(context.l10n.commonCancel),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              )
            else if (!isLinked)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                child: GenericButton.filledIcon(
                  onPressed: discord.isSupportedPlatform
                      ? () => _handleConnect(context, discord)
                      : null,
                  backgroundColor:
                      MobileConnectionsSettingsPage._discordBlurple,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.discord, size: 18),
                  label: Text(
                    discord.sessionExpired
                        ? context.l10n.settingsDiscordReconnectMobile
                        : context.l10n.settingsConnectDiscord,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              )
            else ...[
              MobileSettingsToggleTile(
                title: context.l10n.settingsDiscordActivityTitle,
                subtitle: context.l10n.settingsDiscordActivityMobileSubtitle,
                value: discordPresenceEnabled,
                onChanged: (value) async {
                  await context
                      .read<PreferencesProvider>()
                      .setDiscordPresenceEnabled(value);
                },
              ),
              MobileSettingsActionTile(
                leading: Icon(
                  Icons.link_off_rounded,
                  size: 20,
                  color: colors.isDark ? Colors.red[300] : Colors.red[700],
                ),
                title: context.l10n.settingsDiscordDisconnectMobile,
                isDestructive: true,
                showChevron: false,
                onTap: () => _handleDisconnect(context, discord),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildAvatar(bool isLinked, String avatarUrl) {
    if (isLinked && avatarUrl.isNotEmpty) {
      return ArtworkThumbnail(
        source: ArtworkSource.fromUrl(avatarUrl),
        size: ArtworkSize.small,
        sizeOverride: 44,
        shape: ArtworkShape.circle,
        placeholder: _discordBadge(),
        errorWidget: _discordBadge(),
      );
    }
    return _discordBadge();
  }

  Widget _discordBadge() {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: MobileConnectionsSettingsPage._discordBlurple.withValues(
          alpha: 0.16,
        ),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.discord,
        color: MobileConnectionsSettingsPage._discordBlurple,
        size: 22,
      ),
    );
  }

  Widget _buildStatusLine(
    BuildContext context,
    DiscordService discord, {
    required bool isLinked,
    required bool isAuthorizing,
    required String username,
    required Color amberColor,
  }) {
    final colors = context.colors;

    if (isLinked) {
      final (dotColor, statusLabel) = _linkedStatus(context, discord);
      final prefix = username.isNotEmpty ? '@$username · ' : '';
      return Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$prefix$statusLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ),
        ],
      );
    }

    if (isAuthorizing) {
      return Text(
        context.l10n.settingsDiscordAuthorizing,
        style: TextStyle(color: colors.textSecondary, fontSize: 13),
      );
    }

    if (discord.sessionExpired) {
      return Text(
        context.l10n.settingsDiscordExpiredShort,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: amberColor, fontSize: 13),
      );
    }

    return Text(
      context.l10n.settingsDiscordShareMobileSubtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: colors.textSecondary, fontSize: 13),
    );
  }
}

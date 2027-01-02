// Copyright © 2026 wizeshi

import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/trusted_devices_dialog.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'desktop_settings_components.dart';

/// Desktop Connections settings section: LAN handoff and Discord integration.
class DesktopConnectionsSection extends StatelessWidget {
  const DesktopConnectionsSection({super.key});

  static const Color _discordBlurple = Color(0xFF5865F2);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
    final l10n = context.l10n;
    final trustedSubtitle = state.trustedCount == 0
        ? l10n.settingsNoTrustedDevices
        : l10n.settingsDeviceCount(state.trustedCount);
    final hasDiscord = maybeReadProvider<DiscordService>(context) != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.connections.localizedTitle(l10n),
          subtitle: SettingsCategory.connections.localizedSubtitle(l10n),
        ),
        DesktopSettingsGroup(
          title: l10n.settingsLanHandoffGroup,
          children: [
            DesktopSettingsToggleRow(
              title: l10n.settingsLanConnectTitle,
              subtitle: l10n.settingsLanConnectSubtitle,
              value: state.lanConnectEnabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setLanConnectEnabled(value);
              },
            ),
            Padding(
              padding: kDesktopSettingsRowPadding,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsSecurityLevelTitle,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.settingsSecurityLevelSubtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  );
                  final control = DesktopSegmentedControl<HandoffSecurityLevel>(
                    options: [
                      DesktopSegmentOption(
                        value: HandoffSecurityLevel.keyExchange,
                        label: l10n.settingsSecurityKeyExchange,
                        tooltip: l10n.settingsSecurityKeyExchangeSub,
                      ),
                      DesktopSegmentOption(
                        value: HandoffSecurityLevel.pinBased,
                        label: l10n.settingsSecurityPin,
                        tooltip: l10n.settingsSecurityPinSub,
                      ),
                    ],
                    selectedValue: state.securityLevel,
                    onChanged: (value) {
                      context
                          .read<PreferencesProvider>()
                          .setHandoffSecurityLevel(value);
                    },
                  );

                  if (constraints.maxWidth < 500) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        textColumn,
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: control,
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: textColumn),
                      const SizedBox(width: 16),
                      control,
                    ],
                  );
                },
              ),
            ),
            DesktopSettingsActionRow(
              title: l10n.settingsTrustedDevicesTitle,
              subtitle: trustedSubtitle,
              trailing: GenericButton.outlined(
                onPressed: () => TrustedDevicesDialog.show(context),
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                padding: kDesktopSettingsButtonPadding,
                child: Text(l10n.settingsManage),
              ),
            ),
          ],
        ),
        if (hasDiscord) ...[
          const SizedBox(height: 24),
          const _DesktopDiscordGroup(),
        ],
        const SizedBox(height: 24),
        const _DesktopHandoffCartridgesGroup(),
        const SizedBox(height: 24),
        const _DesktopScrobblingGroup(),
      ],
    );
  }
}

class _DesktopHandoffCartridgesGroup extends StatelessWidget {
  const _DesktopHandoffCartridgesGroup();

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
        final statusSubtitle = active.isEmpty
            ? l10n.settingsNoHandoffCartridges
            : active.join(' · ');

        return DesktopSettingsGroup(
          title: l10n.settingsHandoffCartridgesGroup,
          children: [
            DesktopSettingsToggleRow(
              title: l10n.settingsHandoffCartridgesTitle,
              subtitle: l10n.settingsHandoffCartridgesSubtitle,
              value: enabled,
              onChanged: (value) {
                context
                    .read<PreferencesProvider>()
                    .setHandoffCartridgesEnabled(value);
              },
            ),
            DesktopSettingsActionRow(
              title: l10n.settingsActiveServicesTitle,
              subtitle: statusSubtitle,
            ),
          ],
        );
      },
    );
  }
}

class _DesktopScrobblingGroup extends StatelessWidget {
  const _DesktopScrobblingGroup();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scrobblingEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.scrobblingEnabled,
    );
    final prefs = context.read<PreferencesProvider>();
    final scrobbleManager = maybeReadProvider<ScrobbleSourceManager>(context);
    final tracker = maybeReadProvider<ScrobbleTrackerService>(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        ?scrobbleManager,
        ?tracker,
      ]),
      builder: (context, _) {
        final activeNames = scrobbleManager == null
            ? const <String>[]
            : scrobbleManager
                .getEnabledSources(prefs)
                .map((s) => s.name)
                .toList(growable: false);
        final pendingCount = tracker?.pendingQueueCount ?? 0;
        final l10n = context.l10n;
        final statusSubtitle = activeNames.isEmpty
            ? l10n.settingsNoScrobblingCartridges
            : (pendingCount > 0
                  ? l10n.settingsScrobblingActiveQueued(
                      activeNames.join(', '),
                      pendingCount,
                    )
                  : l10n.settingsScrobblingActive(activeNames.join(', ')));

        return DesktopSettingsGroup(
          title: l10n.settingsScrobblingGroup,
          children: [
            DesktopSettingsToggleRow(
              title: l10n.settingsScrobblingGroup,
              subtitle: l10n.settingsScrobblingSubtitle,
              value: scrobblingEnabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setScrobblingEnabled(value);
              },
            ),
            DesktopSettingsActionRow(
              title: l10n.settingsActiveServicesTitle,
              subtitle: statusSubtitle,
              trailing: pendingCount > 0 && tracker != null
                  ? GenericButton.outlined(
                      onPressed: () => tracker.flushRetryQueueNow(),
                      foregroundColor: colors.textPrimary,
                      side: BorderSide(color: colors.border),
                      padding: kDesktopSettingsButtonPadding,
                      child: Text(l10n.settingsFlushQueue),
                    )
                  : null,
            ),
          ],
        );
      },
    );
  }
}

class _DesktopDiscordGroup extends StatelessWidget {
  const _DesktopDiscordGroup();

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

  (Color, String) _statusMeta(BuildContext context, DiscordService discord) {
    final colors = context.colors;
    final l10n = context.l10n;
    if (!discord.isPresenceEnabled) {
      return (colors.textMuted, l10n.settingsDiscordStatusPaused);
    }
    return switch (discord.connectionState) {
      DiscordConnectionState.connected => (
        colors.isDark ? Colors.greenAccent : Colors.green.shade700,
        l10n.settingsDiscordStatusConnected,
      ),
      DiscordConnectionState.connecting => (
        colors.isDark ? Colors.amber : Colors.amber.shade800,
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
    final discord = maybeWatchProvider<DiscordService>(context);
    if (discord == null) return const SizedBox.shrink();
    final colors = context.colors;
    final presenceEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.discordPresenceEnabled,
    );
    final isLinked = discord.isLinked;
    final isAuthorizing = discord.isAuthorizing;
    final user = discord.currentUser;
    final avatarUrl = user?.avatarUrl ?? '';
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;
    final (badgeColor, badgeLabel) = _statusMeta(context, discord);

    final Widget trailingAction;
    if (isAuthorizing) {
      trailingAction = GenericButton.outlinedIcon(
        onPressed: discord.cancelLinking,
        icon: const WispSpinner(size: 14, strokeWidth: 2),
        label: Text(context.l10n.commonCancel),
        foregroundColor: colors.textSecondary,
        side: BorderSide(color: colors.border),
        padding: kDesktopSettingsButtonPadding,
      );
    } else if (isLinked) {
      trailingAction = GenericButton.outlinedIcon(
        onPressed: () => _handleDisconnect(context, discord),
        icon: Icon(Icons.link_off_rounded, size: 16, color: colors.textSecondary),
        label: Text(context.l10n.settingsDisconnectDiscord),
        foregroundColor: colors.textPrimary,
        side: BorderSide(color: colors.border),
        padding: kDesktopSettingsButtonPadding,
      );
    } else {
      trailingAction = GenericButton.filledIcon(
        onPressed: discord.isSupportedPlatform
            ? () => _handleConnect(context, discord)
            : null,
        backgroundColor: DesktopConnectionsSection._discordBlurple,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.discord, size: 17),
        label: Text(
          discord.sessionExpired
              ? context.l10n.settingsReconnectDiscord
              : context.l10n.settingsConnectDiscord,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      );
    }

    return DesktopSettingsGroup(
      title: 'Discord',
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopSettingsActionRow(
              leading: _buildAvatar(isLinked, avatarUrl),
              title: isLinked && user != null ? user.preferredName : 'Discord',
              titleBadge: isLinked
                  ? DesktopSettingsStatusBadge(
                      label: badgeLabel,
                      color: badgeColor,
                      showDot: true,
                    )
                  : null,
              subtitle: isLinked && user != null && user.username.isNotEmpty
                  ? '@${user.username}'
                  : context.l10n.settingsDiscordShareSubtitle,
              trailing: trailingAction,
            ),
            if (!isLinked && discord.sessionExpired)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: DesktopSettingsInlineBanner(
                  icon: Icons.info_outline_rounded,
                  color: amber,
                  message: context.l10n.settingsDiscordExpiredBanner,
                ),
              ),
          ],
        ),
        if (isLinked)
          DesktopSettingsToggleRow(
            title: context.l10n.settingsDiscordActivityTitle,
            subtitle: context.l10n.settingsDiscordActivitySubtitle,
            value: presenceEnabled,
            onChanged: (value) async {
              await context
                  .read<PreferencesProvider>()
                  .setDiscordPresenceEnabled(value);
            },
          ),
      ],
    );
  }

  Widget _buildAvatar(bool isLinked, String avatarUrl) {
    if (isLinked && avatarUrl.isNotEmpty) {
      return ArtworkThumbnail(
        source: ArtworkSource.fromUrl(avatarUrl),
        size: ArtworkSize.small,
        sizeOverride: 40,
        shape: ArtworkShape.circle,
        placeholder: _discordBadge(),
        errorWidget: _discordBadge(),
      );
    }
    return _discordBadge();
  }

  Widget _discordBadge() {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: DesktopConnectionsSection._discordBlurple.withValues(
          alpha: 0.16,
        ),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.discord,
        color: DesktopConnectionsSection._discordBlurple,
        size: 21,
      ),
    );
  }
}

// Copyright © 2026 wizeshi

import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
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
    final trustedSubtitle = state.trustedCount == 0
        ? 'No trusted devices yet'
        : '${state.trustedCount} trusted ${state.trustedCount == 1 ? 'device' : 'devices'}';
    final hasDiscord = maybeReadProvider<DiscordService>(context) != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.connections.title,
          subtitle: SettingsCategory.connections.subtitle,
        ),
        DesktopSettingsGroup(
          title: 'LAN Handoff',
          children: [
            DesktopSettingsToggleRow(
              title: 'LAN Connect',
              subtitle:
                  'Discover and hand off playback on your local network',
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
                        'Security level',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'How devices authenticate for handoff',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  );
                  final control = DesktopSegmentedControl<HandoffSecurityLevel>(
                    options: const [
                      DesktopSegmentOption(
                        value: HandoffSecurityLevel.keyExchange,
                        label: 'Key-Exchange',
                        tooltip: 'Easiest, recommended',
                      ),
                      DesktopSegmentOption(
                        value: HandoffSecurityLevel.pinBased,
                        label: 'PIN-based',
                        tooltip: 'Safer, requires PIN',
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
              title: 'Trusted devices',
              subtitle: trustedSubtitle,
              trailing: GenericButton.outlined(
                onPressed: () => TrustedDevicesDialog.show(context),
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                padding: kDesktopSettingsButtonPadding,
                child: const Text('Manage'),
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
        final active = manager == null
            ? const <String>[]
            : manager
                .getEnabledSources(prefs)
                .map((s) {
                  final st = manager.latestStatuses[s.id]?.state ?? 'disconnected';
                  return '${s.name} ($st)';
                })
                .toList(growable: false);
        final statusSubtitle = active.isEmpty
            ? 'No handoff cartridges enabled'
            : active.join(' · ');

        return DesktopSettingsGroup(
          title: 'Handoff Cartridges',
          children: [
            DesktopSettingsToggleRow(
              title: 'Handoff cartridges',
              subtitle:
                  'Enable cloud/external remote playback cartridges (e.g. Spotify Connect)',
              value: enabled,
              onChanged: (value) {
                context
                    .read<PreferencesProvider>()
                    .setHandoffCartridgesEnabled(value);
              },
            ),
            DesktopSettingsActionRow(
              title: 'Active services',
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
        final statusSubtitle = activeNames.isEmpty
            ? 'No scrobbling cartridges enabled'
            : 'Active: ${activeNames.join(', ')}'
                  '${pendingCount > 0 ? ' · $pendingCount queued' : ''}';

        return DesktopSettingsGroup(
          title: 'Scrobbling',
          children: [
            DesktopSettingsToggleRow(
              title: 'Scrobbling',
              subtitle:
                  'Sync listening history and now-playing activity to enabled scrobbling cartridges',
              value: scrobblingEnabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setScrobblingEnabled(value);
              },
            ),
            DesktopSettingsActionRow(
              title: 'Active services',
              subtitle: statusSubtitle,
              trailing: pendingCount > 0 && tracker != null
                  ? GenericButton.outlined(
                      onPressed: () => tracker.flushRetryQueueNow(),
                      foregroundColor: colors.textPrimary,
                      side: BorderSide(color: colors.border),
                      padding: kDesktopSettingsButtonPadding,
                      child: const Text('Flush queue'),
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
        context.showSuccessAlert('Connected to Discord!');
      }
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert('Discord connection failed: $e');
    }
  }

  Future<void> _handleDisconnect(
    BuildContext context,
    DiscordService discord,
  ) async {
    try {
      await discord.unlinkAccount();
      if (!context.mounted) return;
      context.showSuccessAlert('Disconnected from Discord');
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert('Failed to disconnect Discord: $e');
    }
  }

  (Color, String) _statusMeta(BuildContext context, DiscordService discord) {
    final colors = context.colors;
    if (!discord.isPresenceEnabled) {
      return (colors.textMuted, 'Paused');
    }
    return switch (discord.connectionState) {
      DiscordConnectionState.connected => (
        colors.isDark ? Colors.greenAccent : Colors.green.shade700,
        'Connected',
      ),
      DiscordConnectionState.connecting => (
        colors.isDark ? Colors.amber : Colors.amber.shade800,
        'Connecting',
      ),
      DiscordConnectionState.offline => (colors.textMuted, 'Offline'),
      DiscordConnectionState.authorizing ||
      DiscordConnectionState.sessionExpired ||
      DiscordConnectionState.unlinked => (colors.textMuted, 'Idle'),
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
        label: const Text('Cancel'),
        foregroundColor: colors.textSecondary,
        side: BorderSide(color: colors.border),
        padding: kDesktopSettingsButtonPadding,
      );
    } else if (isLinked) {
      trailingAction = GenericButton.outlinedIcon(
        onPressed: () => _handleDisconnect(context, discord),
        icon: Icon(Icons.link_off_rounded, size: 16, color: colors.textSecondary),
        label: const Text('Disconnect'),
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
        label: Text(discord.sessionExpired ? 'Reconnect' : 'Connect Discord'),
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
                  : 'Share what you are listening to on Discord',
              trailing: trailingAction,
            ),
            if (!isLinked && discord.sessionExpired)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: DesktopSettingsInlineBanner(
                  icon: Icons.info_outline_rounded,
                  color: amber,
                  message:
                      'Account disconnected. Reconnect to resume sharing your listening activity.',
                ),
              ),
          ],
        ),
        if (isLinked)
          DesktopSettingsToggleRow(
            title: 'Share listening activity',
            subtitle:
                'Display your current track and progress on your Discord profile',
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

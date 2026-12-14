// Copyright © 2026 wizeshi

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/trusted_devices_dialog.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'mobile_settings_components.dart';

/// Mobile Connections settings subpage: LAN Handoff and simplified Discord integration.
class MobileConnectionsSettingsPage extends StatelessWidget {
  const MobileConnectionsSettingsPage({super.key});

  static const Color _discordBlurple = Color(0xFF5865F2);

  String _securityLevelLabel(HandoffSecurityLevel level) => switch (level) {
    HandoffSecurityLevel.keyExchange => 'Key-Exchange',
    HandoffSecurityLevel.pinBased => 'PIN-based',
  };

  Future<void> _pickSecurityLevel(
    BuildContext context,
    HandoffSecurityLevel currentLevel,
  ) async {
    final selected = await showMobileSettingsPickerSheet<HandoffSecurityLevel>(
      context: context,
      title: 'Security level',
      selectedValue: currentLevel,
      options: const [
        MobileSettingsPickerOption(
          value: HandoffSecurityLevel.keyExchange,
          label: 'Key-Exchange',
          subtitle: 'Easiest, recommended',
        ),
        MobileSettingsPickerOption(
          value: HandoffSecurityLevel.pinBased,
          label: 'PIN-based',
          subtitle: 'Safer, requires PIN',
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
    final trustedSubtitle = trustedCount == 0
        ? 'Auto-allowed handoff devices'
        : '$trustedCount ${trustedCount == 1 ? 'device' : 'devices'}';

    return MobileSettingsSubpageScaffold(
      title: 'Connections',
      children: [
        MobileSettingsToggleTile(
          title: 'LAN Connect',
          subtitle: 'Hand off playback on local network',
          value: state.lanConnectEnabled,
          onChanged: (value) {
            context.read<PreferencesProvider>().setLanConnectEnabled(value);
          },
        ),
        MobileSettingsActionTile(
          title: 'Security level',
          subtitle: _securityLevelLabel(state.securityLevel),
          showChevron: true,
          onTap: () => _pickSecurityLevel(context, state.securityLevel),
        ),
        MobileSettingsActionTile(
          title: 'Trusted devices',
          subtitle: trustedSubtitle,
          showChevron: true,
          onTap: () => TrustedDevicesDialog.show(context),
        ),
        const MobileSettingsDivider(),
        const MobileSettingsSectionHeader('Discord'),
        const _MobileDiscordSection(),
      ],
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

  (Color, String) _linkedStatus(BuildContext context, DiscordService discord) {
    final colors = context.colors;
    if (!discord.isPresenceEnabled) {
      return (colors.textMuted, 'Paused');
    }

    return switch (discord.connectionState) {
      DiscordConnectionState.connected => (Colors.green, 'Connected'),
      DiscordConnectionState.connecting => (
        colors.isDark ? Colors.amber : Colors.amber[800]!,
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
                  icon: const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  label: const Text('Cancel'),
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
                        ? 'Reconnect Discord'
                        : 'Connect Discord',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              )
            else ...[
              MobileSettingsToggleTile(
                title: 'Share listening activity',
                subtitle: 'Show current track on your profile',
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
                title: 'Disconnect Discord',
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
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: avatarUrl,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => _discordBadge(),
        ),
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
        'Authorizing...',
        style: TextStyle(color: colors.textSecondary, fontSize: 13),
      );
    }

    if (discord.sessionExpired) {
      return Text(
        'Session expired · Reconnect to resume',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: amberColor, fontSize: 13),
      );
    }

    return Text(
      'Share listening activity on Discord',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: colors.textSecondary, fontSize: 13),
    );
  }
}

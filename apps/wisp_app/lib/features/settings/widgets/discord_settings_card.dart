// Copyright © 2026 wizeshi

library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

/// Settings card for linking a Discord account and toggling listening activity.
class DiscordSettingsCard extends StatelessWidget {
  const DiscordSettingsCard({super.key});

  static const Color _discordBlurple = Color(0xFF5865F2);

  Future<void> _handleConnect(BuildContext context, DiscordService discord) async {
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

  @override
  Widget build(BuildContext context) {
    return Consumer2<DiscordService, PreferencesProvider>(
      builder: (context, discord, prefs, _) {
        final colors = context.colors;
        final isLinked = discord.isLinked;
        final isAuthorizing = discord.isAuthorizing;
        final user = discord.currentUser;

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _buildLeadingAvatar(context, discord, user),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                isLinked && user != null
                                    ? user.preferredName
                                    : 'Discord',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            if (isLinked) ...[
                              const SizedBox(width: 8),
                              _buildStatusBadge(context, discord),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isLinked && user != null && user.username.isNotEmpty
                              ? '@${user.username}'
                              : 'Share what you are listening to on Discord across mobile and desktop',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (isAuthorizing)
                    GenericButton.outlinedIcon(
                      onPressed: discord.cancelLinking,
                      icon: const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      label: const Text('Cancel'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    )
                  else if (isLinked)
                    GenericButton.outlinedIcon(
                      onPressed: () => _handleDisconnect(context, discord),
                      icon: Icon(
                        Icons.link_off_rounded,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                      label: Text(
                        'Disconnect',
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    )
                  else
                    GenericButton.filledIcon(
                      onPressed: discord.isSupportedPlatform
                          ? () => _handleConnect(context, discord)
                          : null,
                      backgroundColor: _discordBlurple,
                      foregroundColor: Colors.white,
                      icon: const Icon(Icons.discord, size: 18),
                      label: Text(
                        discord.sessionExpired ? 'Reconnect' : (isMobilePlatform ? 'Connect' : 'Connect Discord'),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                ],
              ),
              if (!isLinked && discord.sessionExpired) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: (colors.isDark ? Colors.amber : Colors.amber[800]!)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (colors.isDark ? Colors.amber : Colors.amber[800]!)
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: colors.isDark ? Colors.amber : Colors.amber[800],
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Account disconnected. Reconnect to resume sharing your listening activity.',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (isLinked) ...[
                const SizedBox(height: 16),
                Divider(height: 1, color: colors.borderSubtle),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Share listening activity',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Display your current track and progress on your Discord profile',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GenericSwitch(
                      value: prefs.discordPresenceEnabled,
                      onChanged: (value) async {
                        await context
                            .read<PreferencesProvider>()
                            .setDiscordPresenceEnabled(value);
                      },
                      activeThumbColor: Theme.of(context).colorScheme.primary,
                      inactiveThumbColor:
                          Theme.of(context).colorScheme.onPrimary,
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

  Widget _buildLeadingAvatar(
    BuildContext context,
    DiscordService discord,
    dynamic user,
  ) {
    final avatarUrl = (user?.avatarUrl as String?) ?? '';
    if (discord.isLinked && avatarUrl.isNotEmpty) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: avatarUrl,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => _buildDiscordBadge(),
        ),
      );
    }
    return _buildDiscordBadge();
  }

  Widget _buildDiscordBadge() {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: _discordBlurple.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Icon(
        Icons.discord,
        color: _discordBlurple,
        size: 22,
      ),
    );
  }

  Widget _buildStatusBadge(BuildContext context, DiscordService discord) {
    final colors = context.colors;
    late final Color badgeColor;
    late final String label;

    if (!discord.isPresenceEnabled) {
      badgeColor = colors.textMuted;
      label = 'Paused';
    } else {
      switch (discord.connectionState) {
        case DiscordConnectionState.connected:
          badgeColor = Colors.green;
          label = 'Connected';
          break;
        case DiscordConnectionState.connecting:
          badgeColor = Colors.amber;
          label = 'Connecting';
          break;
        case DiscordConnectionState.offline:
          badgeColor = colors.textMuted;
          label = 'Offline';
          break;
        case DiscordConnectionState.authorizing:
        case DiscordConnectionState.sessionExpired:
        case DiscordConnectionState.unlinked:
          badgeColor = colors.textMuted;
          label = 'Idle';
          break;
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: badgeColor,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

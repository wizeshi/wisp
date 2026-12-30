// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'desktop_settings_components.dart';

/// Desktop Accounts settings section: YouTube Music, auth cartridges, and library writes.
class DesktopAccountsSection extends StatelessWidget {
  final VoidCallback? onOpenMarketplace;

  const DesktopAccountsSection({super.key, this.onOpenMarketplace});

  @override
  Widget build(BuildContext context) {
    final allowWriting = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.allowWriting,
    );
    final yt = maybeReadProvider<YouTubeMetadataCartridge?>(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.accounts.title,
          subtitle: SettingsCategory.accounts.subtitle,
        ),
        ListenableBuilder(
          listenable: AuthSourceManager.instance,
          builder: (context, _) {
            context.select<PreferencesProvider, String>(
              (prefs) => AuthSourceManager.instance.sources.values
                  .map(
                    (auth) =>
                        '${auth.id}:${prefs.isCartridgeEnabled(auth.id, type: 'auth')}',
                  )
                  .join(','),
            );
            final prefs = context.read<PreferencesProvider>();
            final authSources = AuthSourceManager.instance.sources.values
                .where(
                  (auth) => prefs.isCartridgeEnabled(auth.id, type: 'auth'),
                )
                .toList(growable: false);

            final serviceRows = <Widget>[
              if (yt != null && yt.supportsAuth)
                ListenableBuilder(
                  listenable: yt,
                  builder: (context, _) => _buildYouTubeRow(context, yt),
                ),
              for (final auth in authSources) _buildCartridgeRow(context, auth),
              if (authSources.isEmpty) _buildMarketplaceHintRow(context),
            ];

            return DesktopSettingsGroup(
              title: context.l10n.settingsServicesGroup,
              children: serviceRows,
            );
          },
        ),
        const SizedBox(height: 24),
        DesktopSettingsGroup(
          title: context.l10n.settingsLibraryGroup,
          children: [
            DesktopSettingsToggleRow(
              title: context.l10n.settingsAllowWritingTitle,
              subtitle: context.l10n.settingsAllowWritingSubtitle,
              value: allowWriting,
              onChanged: (value) {
                context.read<PreferencesProvider>().setAllowWriting(value);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildYouTubeRow(BuildContext context, YouTubeMetadataCartridge yt) {
    final colors = context.colors;
    final isConnected = yt.isAuthenticated;
    final connectedColor = colors.isDark
        ? Colors.greenAccent
        : Colors.green.shade700;

    return DesktopSettingsActionRow(
      leading: Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFFFF0000),
        ),
        child: const Icon(
          Icons.play_arrow_rounded,
          color: Colors.white,
          size: 20,
        ),
      ),
      title: 'YouTube Music',
      titleBadge: isConnected
          ? DesktopSettingsStatusBadge(
              label: context.l10n.settingsConnected,
              color: connectedColor,
              showDot: true,
            )
          : null,
      subtitle: isConnected
          ? (yt.userDisplayName ?? context.l10n.settingsAccountsYtConnectedFallback)
          : context.l10n.settingsAccountsYtSyncSubtitle,
      trailing: isConnected
          ? GenericButton.outlined(
              onPressed: () => handleYouTubeLogout(context, yt),
              foregroundColor: colors.textSecondary,
              side: BorderSide(color: colors.border),
              padding: kDesktopSettingsButtonPadding,
              child: Text(context.l10n.settingsSignOut),
            )
          : GenericButton.tonal(
              onPressed: () => showDesktopYouTubeLoginDialog(context, yt),
              padding: kDesktopSettingsButtonPadding,
              child: Text(context.l10n.settingsSignIn),
            ),
    );
  }

  Widget _buildCartridgeRow(BuildContext context, JsAuthSource auth) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final connectedColor = colors.isDark
        ? Colors.greenAccent
        : Colors.green.shade700;

    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final isConnected = auth.isAuthenticated;
        return DesktopSettingsActionRow(
          leading: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: CartridgeIcon(
                cartridgeId: auth.id,
                type: 'auth',
                size: 30,
                fallbackIcon: Icons.library_music_rounded,
                color: primary,
              ),
            ),
          ),
          title: auth.displayName,
          titleBadge: isConnected
              ? DesktopSettingsStatusBadge(
                  label: context.l10n.settingsConnected,
                  color: connectedColor,
                  showDot: true,
                )
              : null,
          subtitle: isConnected
              ? context.l10n.settingsAccountsCartridgeSynced
              : context.l10n.settingsAccountsCartridgeSignInSub,
          trailing: isConnected
              ? GenericButton.outlined(
                  onPressed: () => handleAuthSourceLogout(context, auth),
                  foregroundColor: colors.textSecondary,
                  side: BorderSide(color: colors.border),
                  padding: kDesktopSettingsButtonPadding,
                  child: Text(context.l10n.settingsSignOut),
                )
              : GenericButton.tonal(
                  onPressed: () => handleAuthSourceLogin(context, auth),
                  padding: kDesktopSettingsButtonPadding,
                  child: Text(context.l10n.settingsSignIn),
                ),
        );
      },
    );
  }

  Widget _buildMarketplaceHintRow(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return DesktopSettingsActionRow(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.storefront_outlined, color: primary, size: 19),
      ),
      title: context.l10n.settingsBrowseCartridgesTitle,
      subtitle: context.l10n.settingsBrowseCartridgesSubtitle,
      subtitleColor: colors.textSecondary,
      showChevron: true,
      onTap: () {
        if (onOpenMarketplace != null) {
          onOpenMarketplace!();
        } else {
          AppNavigation.instance.openMarketplace();
        }
      },
    );
  }
}

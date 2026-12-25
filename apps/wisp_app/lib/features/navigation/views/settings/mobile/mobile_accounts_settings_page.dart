// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'mobile_settings_components.dart';

/// Mobile Accounts settings subpage: YouTube Music, auth cartridges, and library writes.
class MobileAccountsSettingsPage extends StatelessWidget {
  const MobileAccountsSettingsPage({super.key});

  Future<void> _handleAuthLogin(BuildContext context, JsAuthSource auth) async {
    try {
      await auth.login();
      if (!context.mounted) return;
      if (auth.isAuthenticated) {
        context.showSuccessAlert(
          'Successfully authenticated with ${auth.displayName}!',
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert('Login failed: $e');
    }
  }

  Future<void> _handleAuthLogout(BuildContext context, JsAuthSource auth) async {
    try {
      await auth.logout();
      if (!context.mounted) return;
      context.showSuccessAlert('Logged out successfully');
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert('Logout failed: $e');
    }
  }

  Future<void> _handleYouTubeLogin(
    BuildContext context,
    YouTubeMetadataCartridge yt,
  ) async {
    final option = await showModalBottomSheet<String>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'YouTube Music',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Choose how to sign in',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 2,
                ),
                leading: Icon(Icons.public_rounded, color: colors.textPrimary),
                title: Text(
                  'Sign in with Webview',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () => Navigator.of(sheetContext).pop('webview'),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 2,
                ),
                leading: Icon(Icons.cookie_outlined, color: colors.textPrimary),
                title: Text(
                  'Import Cookies / Session',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () => Navigator.of(sheetContext).pop('cookies'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!context.mounted || option == null) return;

    if (option == 'webview') {
      try {
        await yt.login(context);
        if (context.mounted && yt.isAuthenticated) {
          context.showSuccessAlert('Successfully connected to YouTube Music!');
        }
      } catch (e) {
        if (context.mounted) {
          context.showErrorAlert('YouTube login failed: $e');
        }
      }
      return;
    }

    if (option == 'cookies') {
      final controller = TextEditingController();
      try {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            final colors = ctx.colors;
            return AlertDialog(
              backgroundColor: colors.surfaceElevated,
              title: Text(
                'Import YouTube Cookies',
                style: TextStyle(color: colors.textPrimary),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paste your YouTube cookies (e.g. "SAPISID=...; SID=..." or multi-line "SAPISID: ..."):',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    maxLines: 6,
                    style: TextStyle(color: colors.textPrimary, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: 'SAPISID=...\nSID=...\nLOGIN_INFO=...',
                      hintStyle: TextStyle(color: colors.textMuted),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                GenericTextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                GenericElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );

        if (!context.mounted || ok != true) return;

        final cookies = YouTubeMetadataCartridge.parseCookieString(
          controller.text,
        );
        if (cookies.isEmpty) {
          context.showWarningAlert('No valid cookies found in text');
          return;
        }
        final success = await yt.setCookies(cookies);
        if (!context.mounted) return;
        if (success) {
          context.showSuccessAlert('Successfully connected to YouTube Music!');
        } else {
          context.showErrorAlert(
            'Could not authenticate with provided cookies',
          );
        }
      } finally {
        controller.dispose();
      }
    }
  }

  Future<void> _handleYouTubeLogout(
    BuildContext context,
    YouTubeMetadataCartridge yt,
  ) async {
    try {
      await yt.logout();
      if (!context.mounted) return;
      context.showSuccessAlert('Disconnected from YouTube Music');
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert('Logout failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowWriting = context.select<PreferencesProvider, bool>(
      (p) => p.allowWriting,
    );
    final colors = context.colors;

    return MobileSettingsSubpageScaffold(
      title: 'Accounts',
      children: [
        const MobileSettingsSectionHeader('Services'),
        Consumer<YouTubeMetadataCartridge?>(
          builder: (context, yt, _) {
            if (yt == null || !yt.supportsAuth) return const SizedBox.shrink();
            final isConnected = yt.isAuthenticated;
            final subtitle = isConnected
                ? (yt.userDisplayName != null
                      ? 'Connected · ${yt.userDisplayName}'
                      : 'Connected')
                : 'Not connected';

            return MobileSettingsActionTile(
              leading: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFFF0000),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              title: 'YouTube Music',
              subtitle: subtitle,
              subtitleColor: isConnected
                  ? (colors.isDark ? Colors.green[300] : Colors.green[700])
                  : colors.textSecondary,
              trailing: isConnected
                  ? GenericTextButton(
                      onPressed: () => _handleYouTubeLogout(context, yt),
                      child: Text(
                        'Sign out',
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    )
                  : GenericButton.tonal(
                      onPressed: () => _handleYouTubeLogin(context, yt),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: const Text('Sign in'),
                    ),
            );
          },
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
                .where((auth) => prefs.isCartridgeEnabled(auth.id, type: 'auth'))
                .toList();

            if (authSources.isEmpty) {
              return const SizedBox.shrink();
            }

            return Column(
              children: authSources
                  .map((auth) => _buildCartridgeAccountRow(context, auth))
                  .toList(growable: false),
            );
          },
        ),
        const MobileSettingsDivider(),
        const MobileSettingsSectionHeader('Library'),
        MobileSettingsToggleTile(
          title: 'Allow writing',
          subtitle: 'Modify playlists and library',
          value: allowWriting,
          onChanged: (value) {
            context.read<PreferencesProvider>().setAllowWriting(value);
          },
        ),
      ],
    );
  }

  Widget _buildCartridgeAccountRow(BuildContext context, JsAuthSource auth) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final isConnected = auth.isAuthenticated;

        return MobileSettingsActionTile(
          leading: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: CartridgeIcon(
                cartridgeId: auth.id,
                type: 'auth',
                size: 32,
                fallbackIcon: Icons.library_music_rounded,
                color: primary,
              ),
            ),
          ),
          title: auth.displayName,
          subtitle: isConnected ? 'Connected' : 'Not connected',
          subtitleColor: isConnected
              ? (colors.isDark ? Colors.green[300] : Colors.green[700])
              : colors.textSecondary,
          trailing: isConnected
              ? GenericTextButton(
                  onPressed: () => _handleAuthLogout(context, auth),
                  child: Text(
                    'Sign out',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                )
              : GenericButton.tonal(
                  onPressed: () => _handleAuthLogin(context, auth),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: const Text('Sign in'),
                ),
        );
      },
    );
  }
}

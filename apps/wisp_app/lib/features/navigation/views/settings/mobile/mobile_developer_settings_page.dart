// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'mobile_settings_components.dart';

/// Mobile Developer settings subpage: debug mode, cartridge registration, and playlist recovery.
class MobileDeveloperSettingsPage extends StatelessWidget {
  const MobileDeveloperSettingsPage({super.key});

  Future<void> _showRecoverPlaylistDialog(BuildContext context) async {
    final idController = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final dialogColors = ctx.colors;
          return AlertDialog(
            backgroundColor: dialogColors.surfaceElevated,
            title: Text(
              'Unhide Cartridge Playlist',
              style: TextStyle(color: dialogColors.textPrimary),
            ),
            content: TextField(
              controller: idController,
              style: TextStyle(color: dialogColors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Cartridge playlist ID',
                labelStyle: TextStyle(color: dialogColors.textSecondary),
                hintText: 'e.g. spotify:playlist:... or playlist id',
                hintStyle: TextStyle(color: dialogColors.textMuted),
              ),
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
                child: const Text('Unhide'),
              ),
            ],
          );
        },
      );

      if (ok != true || !context.mounted) return;
      final cartridgeId = idController.text.trim();
      if (cartridgeId.isEmpty) {
        context.showWarningAlert('No ID entered');
        return;
      }

      await context.read<LocalPlaylistState>().unhideCartridgePlaylist(
        cartridgeId,
      );
      if (!context.mounted) return;
      context.showSuccessAlert(
        'Cartridge ID unhidden - open cartridge playlist to restore',
      );
    } finally {
      idController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Selector<PreferencesProvider, (bool, bool, bool)>(
      selector: (_, prefs) => (
        prefs.debugModeEnabled,
        prefs.autoRegisterLocalCartridges,
        prefs.bypassCartridgeMinVersion,
      ),
      builder: (context, state, _) {
        final (
          debugModeEnabled,
          autoRegisterLocalCartridges,
          bypassCartridgeMinVersion,
        ) = state;

        return MobileSettingsSubpageScaffold(
          title: 'Developer',
          children: [
            const MobileSettingsSectionHeader('Debug'),
            MobileSettingsToggleTile(
              title: 'Debug mode',
              subtitle: 'Show debug tools and menus',
              value: debugModeEnabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setDebugModeEnabled(value);
              },
            ),
            if (debugModeEnabled) ...[
              MobileSettingsToggleTile(
                title: 'Auto-register local cartridges',
                subtitle: 'Register cartridges from local repo automatically',
                value: autoRegisterLocalCartridges,
                onChanged: (value) {
                  context
                      .read<PreferencesProvider>()
                      .setAutoRegisterLocalCartridges(value);
                },
              ),
              MobileSettingsToggleTile(
                title: 'Bypass Cartridge minimum version',
                subtitle: 'Allow cartridges requiring a newer wisp version',
                value: bypassCartridgeMinVersion,
                onChanged: (value) {
                  context
                      .read<PreferencesProvider>()
                      .setBypassCartridgeMinVersion(value);
                },
              ),
            ],
            const MobileSettingsDivider(),
            const MobileSettingsSectionHeader('Cartridge tools'),
            MobileSettingsActionTile(
              leading: Icon(
                Icons.restore_page_outlined,
                color: colors.textSecondary,
                size: 22,
              ),
              title: 'Recover playlist by ID',
              subtitle: 'Unhide a hidden cartridge playlist',
              showChevron: true,
              onTap: () => _showRecoverPlaylistDialog(context),
            ),
          ],
        );
      },
    );
  }
}

// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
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
              ctx.l10n.settingsUnhidePlaylistTitle,
              style: TextStyle(color: dialogColors.textPrimary),
            ),
            content: TextField(
              controller: idController,
              style: TextStyle(color: dialogColors.textPrimary),
              decoration: InputDecoration(
                labelText: ctx.l10n.settingsUnhidePlaylistLabel,
                labelStyle: TextStyle(color: dialogColors.textSecondary),
                hintText: ctx.l10n.settingsUnhidePlaylistHint,
                hintStyle: TextStyle(color: dialogColors.textMuted),
              ),
            ),
            actions: [
              GenericTextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  ctx.l10n.commonCancel,
                  style: TextStyle(color: dialogColors.textSecondary),
                ),
              ),
              GenericElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ctx.l10n.settingsUnhide),
              ),
            ],
          );
        },
      );

      if (ok != true || !context.mounted) return;
      final cartridgeId = idController.text.trim();
      if (cartridgeId.isEmpty) {
        context.showWarningAlert(context.l10n.settingsNoIdEntered);
        return;
      }

      await context.read<LocalPlaylistState>().unhideCartridgePlaylist(
        cartridgeId,
      );
      if (!context.mounted) return;
      context.showSuccessAlert(context.l10n.settingsCartridgeIdUnhidden);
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
          title: context.l10n.settingsCatDeveloper,
          children: [
            MobileSettingsSectionHeader(context.l10n.settingsDebugGroup),
            MobileSettingsToggleTile(
              title: context.l10n.settingsDebugModeTitle,
              subtitle: context.l10n.settingsDebugShort,
              value: debugModeEnabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setDebugModeEnabled(value);
              },
            ),
            if (debugModeEnabled) ...[
              MobileSettingsToggleTile(
                title: context.l10n.settingsAutoRegisterCartridgesTitle,
                subtitle: context.l10n.settingsAutoRegisterShort,
                value: autoRegisterLocalCartridges,
                onChanged: (value) {
                  context
                      .read<PreferencesProvider>()
                      .setAutoRegisterLocalCartridges(value);
                },
              ),
              MobileSettingsToggleTile(
                title: context.l10n.settingsBypassMinVersionTitle,
                subtitle: context.l10n.settingsBypassMinVersionShort,
                value: bypassCartridgeMinVersion,
                onChanged: (value) {
                  context
                      .read<PreferencesProvider>()
                      .setBypassCartridgeMinVersion(value);
                },
              ),
            ],
            const MobileSettingsDivider(),
            MobileSettingsSectionHeader(context.l10n.settingsCartridgeToolsGroup),
            MobileSettingsActionTile(
              leading: Icon(
                Icons.restore_page_outlined,
                color: colors.textSecondary,
                size: 22,
              ),
              title: context.l10n.settingsRecoverPlaylistTitle,
              subtitle: context.l10n.settingsRecoverPlaylistSubtitle,
              showChevron: true,
              onTap: () => _showRecoverPlaylistDialog(context),
            ),
          ],
        );
      },
    );
  }
}

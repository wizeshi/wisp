// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'desktop_settings_components.dart';

/// Desktop Developer settings section: debug mode, cartridge flags, and playlist recovery.
class DesktopDeveloperSection extends StatelessWidget {
  const DesktopDeveloperSection({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = context.select<
      PreferencesProvider,
      ({bool debugMode, bool autoRegister, bool bypassMinVersion})
    >(
      (prefs) => (
        debugMode: prefs.debugModeEnabled,
        autoRegister: prefs.autoRegisterLocalCartridges,
        bypassMinVersion: prefs.bypassCartridgeMinVersion,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.developer.localizedTitle(context.l10n),
          subtitle: SettingsCategory.developer.localizedSubtitle(context.l10n),
        ),
        DesktopSettingsGroup(
          title: context.l10n.settingsDebugGroup,
          children: [
            DesktopSettingsToggleRow(
              title: context.l10n.settingsDebugModeTitle,
              subtitle: context.l10n.settingsDebugModeSubtitle,
              value: state.debugMode,
              onChanged: (value) {
                context.read<PreferencesProvider>().setDebugModeEnabled(value);
              },
            ),
            DesktopSettingsToggleRow(
              title: context.l10n.settingsAutoRegisterCartridgesTitle,
              subtitle: context.l10n.settingsAutoRegisterDesktopSub,
              value: state.autoRegister,
              onChanged: (value) {
                context
                    .read<PreferencesProvider>()
                    .setAutoRegisterLocalCartridges(value);
              },
            ),
            DesktopSettingsToggleRow(
              title: context.l10n.settingsBypassMinVersionTitle,
              subtitle: context.l10n.settingsBypassMinVersionDesktopSub,
              value: state.bypassMinVersion,
              onChanged: (value) {
                context
                    .read<PreferencesProvider>()
                    .setBypassCartridgeMinVersion(value);
              },
            ),
          ],
        ),
        const SizedBox(height: 24),
        DesktopSettingsGroup(
          title: context.l10n.settingsCartridgeToolsGroup,
          children: [
            DesktopSettingsActionRow(
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.restore_page_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  size: 19,
                ),
              ),
              title: context.l10n.settingsRecoverPlaylistTitle,
              subtitle: context.l10n.settingsRecoverPlaylistSubtitle,
              trailing: GenericButton.outlined(
                onPressed: () => showRecoverCartridgePlaylistDialog(context),
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                padding: kDesktopSettingsButtonPadding,
                child: Text(context.l10n.settingsUnhide),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

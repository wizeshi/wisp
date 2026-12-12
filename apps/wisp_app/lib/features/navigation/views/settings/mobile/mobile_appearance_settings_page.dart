// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

import 'mobile_settings_components.dart';

/// Mobile Appearance settings subpage: app style, theme mode, and animated canvas.
class MobileAppearanceSettingsPage extends StatelessWidget {
  const MobileAppearanceSettingsPage({super.key});

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };

  Future<void> _pickStyle(BuildContext context, AppStyle currentStyle) async {
    final selected = await showMobileSettingsPickerSheet<AppStyle>(
      context: context,
      title: 'Style',
      selectedValue: currentStyle,
      options: const [
        MobileSettingsPickerOption(
          value: AppStyle.Spotify,
          label: 'Spotify',
        ),
        MobileSettingsPickerOption(
          value: AppStyle.AppleMusic,
          label: 'Apple Music',
        ),
        MobileSettingsPickerOption(
          value: AppStyle.Original,
          label: 'Original',
        ),
      ],
    );

    if (!context.mounted || selected == null || selected == currentStyle) {
      return;
    }
    await context.read<PreferencesProvider>().setStyle(selected);
  }

  Future<void> _pickTheme(BuildContext context, ThemeMode currentMode) async {
    final selected = await showMobileSettingsPickerSheet<ThemeMode>(
      context: context,
      title: 'Theme',
      selectedValue: currentMode,
      options: const [
        MobileSettingsPickerOption(
          value: ThemeMode.system,
          label: 'System',
        ),
        MobileSettingsPickerOption(
          value: ThemeMode.light,
          label: 'Light',
        ),
        MobileSettingsPickerOption(
          value: ThemeMode.dark,
          label: 'Dark',
        ),
      ],
    );

    if (!context.mounted || selected == null || selected == currentMode) {
      return;
    }
    await context.read<PreferencesProvider>().setThemeMode(selected);
  }

  @override
  Widget build(BuildContext context) {
    final style = context.select<PreferencesProvider, AppStyle>(
      (prefs) => prefs.style,
    );
    final themeMode = context.select<PreferencesProvider, ThemeMode>(
      (prefs) => prefs.themeMode,
    );
    final animatedCanvasEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.animatedCanvasEnabled,
    );

    return MobileSettingsSubpageScaffold(
      title: 'Appearance',
      children: [
        MobileSettingsActionTile(
          title: 'Style',
          subtitle: style.toString(),
          showChevron: true,
          onTap: () => _pickStyle(context, style),
        ),
        MobileSettingsActionTile(
          title: 'Theme',
          subtitle: _themeModeLabel(themeMode),
          showChevron: true,
          onTap: () => _pickTheme(context, themeMode),
        ),
        const MobileSettingsDivider(),
        MobileSettingsToggleTile(
          title: 'Animated canvas',
          subtitle: 'Animated backgrounds (uses more battery)',
          value: animatedCanvasEnabled,
          onChanged: (value) {
            context.read<PreferencesProvider>().setAnimatedCanvasEnabled(value);
          },
        ),
      ],
    );
  }
}

// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

import 'mobile_settings_components.dart';

/// Mobile Appearance settings subpage: app style, theme mode, and animated canvas.
class MobileAppearanceSettingsPage extends StatelessWidget {
  const MobileAppearanceSettingsPage({super.key});

  String _themeModeLabel(ThemeMode mode, AppLocalizations l10n) => switch (mode) {
    ThemeMode.system => l10n.settingsThemeSystem,
    ThemeMode.light => l10n.settingsThemeLight,
    ThemeMode.dark => l10n.settingsThemeDark,
  };

  Future<void> _pickStyle(BuildContext context, AppStyle currentStyle) async {
    final selected = await showMobileSettingsPickerSheet<AppStyle>(
      context: context,
      title: context.l10n.settingsStyleTitle,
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
    final l10n = context.l10n;
    final selected = await showMobileSettingsPickerSheet<ThemeMode>(
      context: context,
      title: l10n.settingsThemeTitle,
      selectedValue: currentMode,
      options: [
        MobileSettingsPickerOption(
          value: ThemeMode.system,
          label: l10n.settingsThemeSystem,
        ),
        MobileSettingsPickerOption(
          value: ThemeMode.light,
          label: l10n.settingsThemeLight,
        ),
        MobileSettingsPickerOption(
          value: ThemeMode.dark,
          label: l10n.settingsThemeDark,
        ),
      ],
    );

    if (!context.mounted || selected == null || selected == currentMode) {
      return;
    }
    await context.read<PreferencesProvider>().setThemeMode(selected);
  }

  Future<void> _pickLanguage(
    BuildContext context,
    String? currentTag,
  ) async {
    final l10n = context.l10n;
    final detectedSystemLang = AppLocaleService.instance
        .detectedSystemLanguageEndonym();
    final selected = await showMobileSettingsPickerSheet<String>(
      context: context,
      title: l10n.settingsLanguagePickerTitle,
      selectedValue: currentTag ?? 'system',
      options: [
        MobileSettingsPickerOption(
          value: 'system',
          label: l10n.commonSystemDefaultWithValue(detectedSystemLang),
        ),
        for (final opt in WispLocaleInfo.supportedLanguageOptions)
          MobileSettingsPickerOption(
            value: opt.tag,
            label: opt.endonym,
          ),
      ],
    );
    if (!context.mounted || selected == null) return;
    await context.read<PreferencesProvider>().setAppLocaleTag(
      selected == 'system' ? null : selected,
    );
  }

  Future<void> _pickRegion(
    BuildContext context,
    String? currentRegion,
  ) async {
    final l10n = context.l10n;
    final selected = await showMobileSettingsPickerSheet<String>(
      context: context,
      title: l10n.settingsContentRegionPickerTitle,
      selectedValue: currentRegion ?? 'auto',
      options: [
        MobileSettingsPickerOption(
          value: 'auto',
          label: l10n.commonAutomaticAccountSystem,
        ),
        for (final opt in WispLocaleInfo.contentRegionOptions)
          MobileSettingsPickerOption(
            value: opt.code,
            label: '${opt.name} (${opt.code})',
          ),
      ],
    );
    if (!context.mounted || selected == null) return;
    await context.read<PreferencesProvider>().setContentRegionOverride(
      selected == 'auto' ? null : selected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = context.select<PreferencesProvider, AppStyle>(
      (prefs) => prefs.style,
    );
    final themeMode = context.select<PreferencesProvider, ThemeMode>(
      (prefs) => prefs.themeMode,
    );
    final appLocaleTag = context.select<PreferencesProvider, String?>(
      (prefs) => prefs.appLocaleTag,
    );
    final contentRegionOverride = context.select<PreferencesProvider, String?>(
      (prefs) => prefs.contentRegionOverride,
    );
    final animatedCanvasEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.animatedCanvasEnabled,
    );

    return MobileSettingsSubpageScaffold(
      title: l10n.settingsCatAppearance,
      children: [
        MobileSettingsSectionHeader(l10n.settingsLanguageRegionGroupTitle),
        ValueListenableBuilder<WispLocaleInfo>(
          valueListenable: AppLocaleService.instance.listenable,
          builder: (context, localeInfo, _) {
            final detectedSystemLang = AppLocaleService.instance
                .detectedSystemLanguageEndonym();
            final languageLabel = appLocaleTag == null
                ? l10n.commonSystemDefaultWithValue(detectedSystemLang)
                : WispLocaleInfo.endonymForLocale(localeInfo.uiLocale);
            final regionLabel = contentRegionOverride == null
                ? l10n.commonAutomaticAccountSystem
                : '${WispLocaleInfo.regionNameForCode(contentRegionOverride)} ($contentRegionOverride)';
            final regionShort = localeInfo.region.isNotEmpty
                ? localeInfo.region
                : l10n.settingsLocaleRegionAutoShort;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MobileSettingsActionTile(
                  title: l10n.settingsLanguageTitle,
                  subtitle: languageLabel,
                  showChevron: true,
                  onTap: () => _pickLanguage(context, appLocaleTag),
                ),
                MobileSettingsActionTile(
                  title: l10n.settingsContentRegionTitle,
                  subtitle: regionLabel,
                  showChevron: true,
                  onTap: () => _pickRegion(context, contentRegionOverride),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(
                    l10n.settingsLocaleActiveStatus(
                      localeInfo.tag,
                      regionShort,
                      localeInfo.timezone,
                    ),
                    style: TextStyle(
                      color: context.colors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const MobileSettingsDivider(),
        MobileSettingsActionTile(
          title: l10n.settingsStyleTitle,
          subtitle: style.toString(),
          showChevron: true,
          onTap: () => _pickStyle(context, style),
        ),
        MobileSettingsActionTile(
          title: l10n.settingsThemeTitle,
          subtitle: _themeModeLabel(themeMode, l10n),
          showChevron: true,
          onTap: () => _pickTheme(context, themeMode),
        ),
        const MobileSettingsDivider(),
        MobileSettingsToggleTile(
          title: l10n.settingsAnimatedCanvasTitle,
          subtitle: l10n.settingsAnimatedCanvasSubtitleMobile,
          value: animatedCanvasEnabled,
          onChanged: (value) {
            context.read<PreferencesProvider>().setAnimatedCanvasEnabled(value);
          },
        ),
      ],
    );
  }
}

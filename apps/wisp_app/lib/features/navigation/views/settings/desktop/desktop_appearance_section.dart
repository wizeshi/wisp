// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_radio.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';

import 'desktop_settings_components.dart';

/// Desktop Appearance settings section: style, theme, UI scale, and visual effects.
class DesktopAppearanceSection extends StatelessWidget {
  const DesktopAppearanceSection({super.key});

  String _backgroundWidgetsSummary({
    required AppLocalizations l10n,
    required int count,
    required int total,
    required BackgroundWidgetBehavior behavior,
    required int fps,
  }) {
    if (count == 0) return l10n.settingsBgWidgetsNone;
    final action = behavior == BackgroundWidgetBehavior.throttle
        ? l10n.settingsBgActionThrottled(fps)
        : l10n.settingsBgActionPaused;
    if (count == total) return l10n.settingsBgWidgetsAll(total, action);
    return l10n.settingsBgWidgetsSome(count, total, action);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = context.select<
      PreferencesProvider,
      ({
        AppStyle style,
        ThemeMode themeMode,
        String? appLocaleTag,
        String? contentRegionOverride,
        int uiScalePercent,
        bool animatedCanvas,
        int pausedCount,
        BackgroundWidgetBehavior backgroundBehavior,
        bool throttleFocused,
        int throttledFps,
      })
    >(
      (prefs) => (
        style: prefs.style,
        themeMode: prefs.themeMode,
        appLocaleTag: prefs.appLocaleTag,
        contentRegionOverride: prefs.contentRegionOverride,
        uiScalePercent: prefs.uiScalePercent,
        animatedCanvas: prefs.animatedCanvasEnabled,
        pausedCount: prefs.pausedBackgroundWidgetsEnabled.length,
        backgroundBehavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        throttledFps: prefs.throttledAnimationFps,
      ),
    );
    final l10n = context.l10n;
    final showFpsSlider =
        state.backgroundBehavior == BackgroundWidgetBehavior.throttle ||
        state.throttleFocused;
    final fpsStops = PreferencesProvider.throttledAnimationFpsStops;
    final fpsIndex = fpsStops.indexOf(state.throttledFps).clamp(0, fpsStops.length - 1);
    final shortcutPrefix = Platform.isMacOS ? '⌘' : 'Ctrl';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.appearance.localizedTitle(l10n),
          subtitle: l10n.settingsAppearanceSubtitle,
        ),
        ValueListenableBuilder<WispLocaleInfo>(
          valueListenable: AppLocaleService.instance.listenable,
          builder: (context, localeInfo, _) {
            final detectedSystemLang = AppLocaleService.instance
                .detectedSystemLanguageEndonym();
            final regionShort = localeInfo.region.isNotEmpty
                ? localeInfo.region
                : l10n.settingsLocaleRegionAutoShort;

            return DesktopSettingsGroup(
              title: l10n.settingsLanguageRegionGroupTitle,
              children: [
                _ResponsiveControlRow(
                  title: l10n.settingsLanguageTitle,
                  subtitle: l10n.settingsLanguageSubtitle,
                  control: _SettingsDropdown<String>(
                    value: state.appLocaleTag ?? 'system',
                    items: [
                      DropdownMenuItem(
                        value: 'system',
                        child: Text(
                          l10n.commonSystemDefaultWithValue(detectedSystemLang),
                        ),
                      ),
                      for (final opt in WispLocaleInfo.supportedLanguageOptions)
                        DropdownMenuItem(
                          value: opt.tag,
                          child: Text(opt.endonym),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      context.read<PreferencesProvider>().setAppLocaleTag(
                        value == 'system' ? null : value,
                      );
                    },
                  ),
                ),
                _ResponsiveControlRow(
                  title: l10n.settingsContentRegionTitle,
                  subtitle: l10n.settingsContentRegionSubtitle,
                  control: _SettingsDropdown<String>(
                    value: state.contentRegionOverride ?? 'auto',
                    items: [
                      DropdownMenuItem(
                        value: 'auto',
                        child: Text(l10n.commonAutomaticAccountSystem),
                      ),
                      for (final opt in WispLocaleInfo.contentRegionOptions)
                        DropdownMenuItem(
                          value: opt.code,
                          child: Text('${opt.name} (${opt.code})'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      context
                          .read<PreferencesProvider>()
                          .setContentRegionOverride(
                            value == 'auto' ? null : value,
                          );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Text(
                    l10n.settingsLocaleActiveStatus(
                      localeInfo.tag,
                      regionShort,
                      localeInfo.timezone,
                    ),
                    style: TextStyle(
                      color: colors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        DesktopSettingsGroup(
          title: l10n.settingsThemeStyleGroup,
          children: [
            _ResponsiveControlRow(
              title: l10n.settingsStyleTitle,
              subtitle: l10n.settingsStyleSubtitle,
              control: DesktopSegmentedControl<AppStyle>(
                options: [
                  DesktopSegmentOption(
                    value: AppStyle.Original,
                    label: 'Original',
                    accentDot: AppStyle.Original.brandColor,
                  ),
                  DesktopSegmentOption(
                    value: AppStyle.Spotify,
                    label: 'Spotify',
                    accentDot: AppStyle.Spotify.brandColor,
                  ),
                  DesktopSegmentOption(
                    value: AppStyle.AppleMusic,
                    label: 'Apple Music',
                    accentDot: AppStyle.AppleMusic.brandColor,
                  ),
                ],
                selectedValue: state.style,
                onChanged: (value) {
                  context.read<PreferencesProvider>().setStyle(value);
                },
              ),
            ),
            _ResponsiveControlRow(
              title: l10n.settingsThemeTitle,
              subtitle: l10n.settingsThemeSubtitle,
              control: DesktopSegmentedControl<ThemeMode>(
                options: [
                  DesktopSegmentOption(
                    value: ThemeMode.system,
                    label: l10n.settingsThemeSystem,
                    icon: Icons.brightness_auto_rounded,
                  ),
                  DesktopSegmentOption(
                    value: ThemeMode.light,
                    label: l10n.settingsThemeLight,
                    icon: Icons.light_mode_outlined,
                  ),
                  DesktopSegmentOption(
                    value: ThemeMode.dark,
                    label: l10n.settingsThemeDark,
                    icon: Icons.dark_mode_outlined,
                  ),
                ],
                selectedValue: state.themeMode,
                onChanged: (value) {
                  context.read<PreferencesProvider>().setThemeMode(value);
                },
              ),
            ),
            Padding(
              padding: kDesktopSettingsRowPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.settingsUiScaleTitle,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.settingsUiScaleSubtitle(shortcutPrefix),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 14),
                  GenericHorizontalRadioGroup<int>(
                    options: kUiScalePercentOptions
                        .map(
                          (percent) => GenericRadioOption<int>(
                            value: percent,
                            label: '$percent%',
                          ),
                        )
                        .toList(growable: false),
                    groupValue: state.uiScalePercent,
                    onChanged: (value) {
                      context.read<PreferencesProvider>().setUiScalePercent(
                        value,
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        DesktopSettingsGroup(
          title: l10n.settingsVisualEffectsGroup,
          children: [
            DesktopSettingsToggleRow(
              title: l10n.settingsAnimatedCanvasTitle,
              subtitle: l10n.settingsAnimatedCanvasSubtitleDesktop,
              value: state.animatedCanvas,
              onChanged: (value) {
                context.read<PreferencesProvider>().setAnimatedCanvasEnabled(
                  value,
                );
              },
            ),
            _ResponsiveControlRow(
              title: l10n.settingsBackgroundWidgetsTitle,
              subtitle: _backgroundWidgetsSummary(
                l10n: l10n,
                count: state.pausedCount,
                total: PausedBackgroundWidget.values.length,
                behavior: state.backgroundBehavior,
                fps: state.throttledFps,
              ),
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DesktopSegmentedControl<BackgroundWidgetBehavior>(
                    options: [
                      DesktopSegmentOption(
                        value: BackgroundWidgetBehavior.pause,
                        label: l10n.settingsBackgroundPause,
                      ),
                      DesktopSegmentOption(
                        value: BackgroundWidgetBehavior.throttle,
                        label: l10n.settingsBackgroundThrottle,
                      ),
                    ],
                    selectedValue: state.backgroundBehavior,
                    onChanged: (value) {
                      context
                          .read<PreferencesProvider>()
                          .setBackgroundWidgetBehavior(value);
                    },
                  ),
                  const SizedBox(width: 8),
                  GenericButton.outlined(
                    onPressed: () => showPausedBackgroundWidgetsDialog(context),
                    foregroundColor: colors.textPrimary,
                    side: BorderSide(color: colors.border),
                    padding: kDesktopSettingsButtonPadding,
                    child: Text(l10n.settingsManage),
                  ),
                ],
              ),
            ),
            DesktopSettingsToggleRow(
              title: l10n.settingsThrottleFocusedTitle,
              subtitle: l10n.settingsThrottleFocusedSubtitle,
              value: state.throttleFocused,
              onChanged: (value) {
                context
                    .read<PreferencesProvider>()
                    .setThrottleFocusedPlaybackAnimations(value);
              },
            ),
            if (showFpsSlider)
              Padding(
                padding: kDesktopSettingsRowPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.settingsAnimationFrameRate,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          '${state.throttledFps} FPS',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    GenericSlider(
                      value: fpsIndex.toDouble(),
                      min: 0,
                      max: (fpsStops.length - 1).toDouble(),
                      divisions: fpsStops.length - 1,
                      label: '${state.throttledFps} FPS',
                      onChanged: (raw) {
                        final idx = raw.round().clamp(0, fpsStops.length - 1);
                        context
                            .read<PreferencesProvider>()
                            .setThrottledAnimationFps(fpsStops[idx]);
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ResponsiveControlRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget control;

  const _ResponsiveControlRow({
    required this.title,
    required this.subtitle,
    required this.control,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: kDesktopSettingsRowPadding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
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
    );
  }
}

class _SettingsDropdown<T> extends StatelessWidget {
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _SettingsDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: 210, maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          dropdownColor: colors.surfaceElevated,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: colors.textSecondary,
            size: 18,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

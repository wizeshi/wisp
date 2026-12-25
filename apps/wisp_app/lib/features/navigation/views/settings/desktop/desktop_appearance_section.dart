// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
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
    required int count,
    required int total,
    required BackgroundWidgetBehavior behavior,
    required int fps,
  }) {
    if (count == 0) return 'No widgets affected when unfocused';
    final action = behavior == BackgroundWidgetBehavior.throttle
        ? 'throttled to $fps FPS'
        : 'paused';
    if (count == total) return 'All $total widgets $action when unfocused';
    return '$count of $total $action when unfocused';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = context.select<
      PreferencesProvider,
      ({
        AppStyle style,
        ThemeMode themeMode,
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
        uiScalePercent: prefs.uiScalePercent,
        animatedCanvas: prefs.animatedCanvasEnabled,
        pausedCount: prefs.pausedBackgroundWidgetsEnabled.length,
        backgroundBehavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        throttledFps: prefs.throttledAnimationFps,
      ),
    );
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
          title: SettingsCategory.appearance.title,
          subtitle: SettingsCategory.appearance.subtitle,
        ),
        DesktopSettingsGroup(
          title: 'Theme & Style',
          children: [
            _ResponsiveControlRow(
              title: 'Style',
              subtitle: 'Switch layout and visual language',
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
              title: 'Theme',
              subtitle: 'Match your system or pick Light / Dark',
              control: DesktopSegmentedControl<ThemeMode>(
                options: const [
                  DesktopSegmentOption(
                    value: ThemeMode.system,
                    label: 'System',
                    icon: Icons.brightness_auto_rounded,
                  ),
                  DesktopSegmentOption(
                    value: ThemeMode.light,
                    label: 'Light',
                    icon: Icons.light_mode_outlined,
                  ),
                  DesktopSegmentOption(
                    value: ThemeMode.dark,
                    label: 'Dark',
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
                    'UI scale',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Adjust interface size ($shortcutPrefix +/- to zoom, $shortcutPrefix 0 to reset)',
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
          title: 'Visual Effects & Performance',
          children: [
            DesktopSettingsToggleRow(
              title: 'Animated canvas',
              subtitle:
                  'Animated backgrounds during playback (uses more CPU)',
              value: state.animatedCanvas,
              onChanged: (value) {
                context.read<PreferencesProvider>().setAnimatedCanvasEnabled(
                  value,
                );
              },
            ),
            _ResponsiveControlRow(
              title: 'Background widgets',
              subtitle: _backgroundWidgetsSummary(
                count: state.pausedCount,
                total: PausedBackgroundWidget.values.length,
                behavior: state.backgroundBehavior,
                fps: state.throttledFps,
              ),
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DesktopSegmentedControl<BackgroundWidgetBehavior>(
                    options: const [
                      DesktopSegmentOption(
                        value: BackgroundWidgetBehavior.pause,
                        label: 'Pause',
                      ),
                      DesktopSegmentOption(
                        value: BackgroundWidgetBehavior.throttle,
                        label: 'Throttle',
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
                    child: const Text('Manage'),
                  ),
                ],
              ),
            ),
            DesktopSettingsToggleRow(
              title: 'Throttle playback animations when focused',
              subtitle:
                  'Limit waveform, word-fill lyrics, marquee, progress bar, and rotating cover FPS while focused',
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
                          'Animation frame rate',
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

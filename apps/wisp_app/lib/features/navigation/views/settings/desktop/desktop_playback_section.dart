// Copyright © 2026 wizeshi

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/state/shortcut_registry.dart';
import 'package:wisp/features/settings/widgets/equalizer_graph.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'desktop_settings_components.dart';

/// Desktop Playback settings section: streaming quality, gapless, crossfade, and YouTube engines.
class DesktopPlaybackSection extends StatelessWidget {
  const DesktopPlaybackSection({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = context.select<
      PreferencesProvider,
      ({
        AudioQuality quality,
        bool keepPos,
        bool gapless,
        bool crossfade,
        double crossfadeSecs,
        bool loudnessNorm,
        bool eqEnabled,
        List<double> eqBands,
        String eqPreset,
        String djProvider,
        bool autoSkipDJVoice,
      })
    >(
      (prefs) => (
        quality: prefs.preferredAudioQuality,
        keepPos: prefs.keepPositionBetweenRestarts,
        gapless: prefs.gaplessPlaybackEnabled,
        crossfade: prefs.crossfadeEnabled,
        crossfadeSecs: prefs.crossfadeDurationSeconds,
        loudnessNorm: prefs.loudnessNormalizationEnabled,
        eqEnabled: prefs.equalizerEnabled,
        eqBands: prefs.equalizerBands,
        eqPreset: prefs.equalizerPreset,
        djProvider: prefs.preferredDJProvider,
        autoSkipDJVoice: prefs.autoSkipDJVoice,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.playback.localizedTitle(context.l10n),
          subtitle: SettingsCategory.playback.localizedSubtitle(context.l10n),
        ),
        DesktopSettingsGroup(
          title: context.l10n.settingsAudioGroup,
          children: [
            DesktopSettingsActionRow(
              title: context.l10n.settingsStreamingQualityTitle,
              subtitle: context.l10n.settingsStreamingQualityDesktopSub,
              trailing: DesktopDropdownButton<AudioQuality>(
                value: state.quality,
                options: AudioQuality.values
                    .map(
                      (q) => DesktopDropdownOption<AudioQuality>(
                        value: q,
                        label: q.label,
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) async {
                  await context
                      .read<PreferencesProvider>()
                      .setPreferredAudioQuality(value);
                  if (context.mounted) {
                    maybeReadProvider<WispAudioHandler>(
                      context,
                    )?.setPreferredAudioQuality(value);
                  }
                },
              ),
            ),
            DesktopSettingsToggleRow(
              title: context.l10n.settingsKeepPositionTitle,
              subtitle: context.l10n.settingsKeepPositionSubtitle,
              value: state.keepPos,
              onChanged: (value) async {
                await context
                    .read<PreferencesProvider>()
                    .setKeepPositionBetweenRestarts(value);
                if (context.mounted) {
                  maybeReadProvider<WispAudioHandler>(
                    context,
                  )?.setKeepPositionBetweenRestarts(value);
                }
              },
            ),
            DesktopSettingsToggleRow(
              title: context.l10n.settingsGaplessTitle,
              subtitle: context.l10n.settingsGaplessSubtitle,
              value: state.gapless,
              onChanged: (value) async {
                await context
                    .read<PreferencesProvider>()
                    .setGaplessPlaybackEnabled(value);
                if (context.mounted) {
                  await maybeReadProvider<WispAudioHandler>(
                    context,
                  )?.setGaplessPlaybackEnabled(value);
                }
              },
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopSettingsToggleRow(
                  title: context.l10n.settingsCrossfadeTitle,
                  subtitle: context.l10n.settingsCrossfadeSubtitle,
                  value: state.crossfade,
                  onChanged: (value) async {
                    await context
                        .read<PreferencesProvider>()
                        .setCrossfadeEnabled(value);
                    if (context.mounted) {
                      await maybeReadProvider<WispAudioHandler>(
                        context,
                      )?.setCrossfadeEnabled(value);
                    }
                  },
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: state.crossfade
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 18,
                              endIndent: 18,
                              color: colors.borderSubtle,
                            ),
                            DesktopSettingsSliderRow(
                              title: context.l10n.settingsCrossfadeDurationTitle,
                              subtitle: context.l10n.settingsCrossfadeDurationSubtitle,
                              valueLabel: '${state.crossfadeSecs.toInt()}s',
                              valueLabelBuilder: (v) => '${v.toInt()}s',
                              value: state.crossfadeSecs
                                  .clamp(1.0, 6.0)
                                  .toInt()
                                  .toDouble(),
                              min: 1,
                              max: 6,
                              divisions: 5,
                              onChangeEnd: (value) async {
                                await context
                                    .read<PreferencesProvider>()
                                    .setCrossfadeDurationSeconds(value);
                                if (context.mounted) {
                                  await maybeReadProvider<WispAudioHandler>(
                                    context,
                                  )?.setCrossfadeDurationSeconds(value);
                                }
                              },
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
            DesktopSettingsToggleRow(
              title: context.l10n.settingsLoudnessNormTitle,
              subtitle: context.l10n.settingsLoudnessNormSubtitle,
              value: state.loudnessNorm,
              onChanged: (value) async {
                await context
                    .read<PreferencesProvider>()
                    .setLoudnessNormalizationEnabled(value);
                if (context.mounted) {
                  await maybeReadProvider<WispAudioHandler>(
                    context,
                  )?.setLoudnessNormalizationEnabled(value);
                }
              },
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopSettingsToggleRow(
                  title: context.l10n.settingsEqualizerTitle,
                  subtitle: context.l10n.settingsEqualizerSubtitle,
                  value: state.eqEnabled,
                  onChanged: (value) async {
                    await context
                        .read<PreferencesProvider>()
                        .setEqualizerEnabled(value);
                    if (context.mounted) {
                      await maybeReadProvider<WispAudioHandler>(
                        context,
                      )?.setEqualizerEnabled(value);
                    }
                  },
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: state.eqEnabled
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 18,
                              endIndent: 18,
                              color: colors.borderSubtle,
                            ),
                            EqualizerGraphWidget(
                              bands: state.eqBands,
                              preset: state.eqPreset,
                              onLiveBandsChanged: (bands) {
                                maybeReadProvider<WispAudioHandler>(
                                  context,
                                )?.setEqualizerBands(bands);
                              },
                              onBandsCommitted: (bands, preset) async {
                                await context
                                    .read<PreferencesProvider>()
                                    .setEqualizerBands(bands, preset: preset);
                                if (context.mounted) {
                                  await maybeReadProvider<WispAudioHandler>(
                                    context,
                                  )?.setEqualizerBands(bands);
                                }
                              },
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 24),
        _buildDJGroup(context, state.djProvider, state.autoSkipDJVoice),
        const SizedBox(height: 24),
        DesktopSettingsGroup(
          title: 'YouTube',
          children: [
            ListenableBuilder(
              listenable: YouTubeEnginesService.instance,
              builder: (context, _) {
                final prefs = context.watch<PreferencesProvider>();
                final service = YouTubeEnginesService.instance;
                final updates = service.updatesAvailableCount;
                final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;

                return DesktopSettingsActionRow(
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: (updates > 0
                              ? amber
                              : Theme.of(context).colorScheme.primary)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.tune_rounded,
                      color: updates > 0
                          ? amber
                          : Theme.of(context).colorScheme.primary,
                      size: 19,
                    ),
                  ),
                  title: context.l10n.settingsYoutubeEnginesTitle,
                  titleBadge: updates > 0
                      ? DesktopSettingsStatusBadge(
                          label: context.l10n.settingsUpdateCountBadge(updates),
                          color: amber,
                          icon: Icons.arrow_upward_rounded,
                        )
                      : null,
                  subtitle: service.buildSummaryLabel(prefs),
                  showChevron: true,
                  onTap: () => AppNavigation.instance.openYouTubeEngines(),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 24),
        const _DesktopKeyboardShortcutsGroup(),
      ],
    );
  }

  Widget _buildDJGroup(
    BuildContext context,
    String preferredProvider,
    bool autoSkipVoice,
  ) {
    final metadata = maybeReadProvider<MetadataManager>(context);
    final djCartridges = metadata?.djCapableCartridges ?? const [];
    final l10n = context.l10n;
    final options = <DesktopDropdownOption<String>>[
      DesktopDropdownOption(value: 'auto', label: l10n.settingsDjAutoBest),
      for (final c in djCartridges)
        DesktopDropdownOption(
          value: c.cartridgeId.toLowerCase(),
          label: '${c.displayName} DJ',
        ),
      DesktopDropdownOption(
        value: 'builtin',
        label: l10n.settingsDjBuiltin,
      ),
    ];
    final selectedValue = options.any((o) => o.value == preferredProvider)
        ? preferredProvider
        : 'auto';

    return DesktopSettingsGroup(
      title: 'DJ',
      children: [
        DesktopSettingsActionRow(
          title: l10n.settingsDjProviderTitle,
          subtitle: l10n.settingsDjProviderSubtitle,
          trailing: DesktopDropdownButton<String>(
            value: selectedValue,
            options: options,
            onChanged: (value) async {
              await context
                  .read<PreferencesProvider>()
                  .setPreferredDJProvider(value);
            },
          ),
        ),
        DesktopSettingsToggleRow(
          title: l10n.settingsAutoSkipDjVoiceTitle,
          subtitle: l10n.settingsAutoSkipDjDesktopSub,
          value: autoSkipVoice,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setAutoSkipDJVoice(value);
            if (context.mounted) {
              maybeReadProvider<WispAudioHandler>(
                context,
              )?.setAutoSkipDJVoice(value);
            }
          },
        ),
      ],
    );
  }
}

class _DesktopKeyboardShortcutsGroup extends StatefulWidget {
  const _DesktopKeyboardShortcutsGroup();

  @override
  State<_DesktopKeyboardShortcutsGroup> createState() =>
      _DesktopKeyboardShortcutsGroupState();
}

class _DesktopKeyboardShortcutsGroupState
    extends State<_DesktopKeyboardShortcutsGroup> {
  WispShortcutAction? _capturingAction;

  Future<void> _startCapture(WispShortcutAction action) async {
    setState(() => _capturingAction = action);
    final focusNode = FocusNode();
    KeyShortcutBinding? captured;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final colors = dialogCtx.colors;
        return KeyboardListener(
          focusNode: focusNode,
          autofocus: true,
          onKeyEvent: (event) {
            if (event is! KeyDownEvent) return;
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.escape) {
              Navigator.of(dialogCtx).pop();
              return;
            }
            if (key == LogicalKeyboardKey.controlLeft ||
                key == LogicalKeyboardKey.controlRight ||
                key == LogicalKeyboardKey.shiftLeft ||
                key == LogicalKeyboardKey.shiftRight ||
                key == LogicalKeyboardKey.altLeft ||
                key == LogicalKeyboardKey.altRight ||
                key == LogicalKeyboardKey.metaLeft ||
                key == LogicalKeyboardKey.metaRight) {
              return;
            }
            final keyboard = HardwareKeyboard.instance;
            captured = KeyShortcutBinding(
              key: key,
              ctrl: keyboard.isControlPressed || keyboard.isMetaPressed,
              alt: keyboard.isAltPressed,
              shift: keyboard.isShiftPressed,
            );
            Navigator.of(dialogCtx).pop();
          },
          child: AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              dialogCtx.l10n.settingsPressShortcutFor(
                action.localizedLabel(dialogCtx.l10n),
              ),
              style: TextStyle(color: colors.textPrimary, fontSize: 16),
            ),
            content: Text(
              dialogCtx.l10n.settingsPressShortcutHint,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            actions: [
              GenericTextButton(
                onPressed: () {
                  captured = KeyShortcutBinding.parse(action.defaultBinding);
                  Navigator.of(dialogCtx).pop();
                },
                child: Text(dialogCtx.l10n.settingsReset),
              ),
              GenericTextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: Text(dialogCtx.l10n.commonCancel),
              ),
            ],
          ),
        );
      },
    );
    focusNode.dispose();

    if (!mounted) return;
    setState(() => _capturingAction = null);
    final nextBinding = captured;
    if (nextBinding == null) return;
    final displaced = await WispShortcutRegistry.instance.setBinding(
      action,
      nextBinding,
    );
    if (!mounted) return;
    final l10n = context.l10n;
    if (displaced != null) {
      context.showWarningAlert(
        l10n.settingsShortcutConflict(
          action.localizedLabel(l10n),
          displaced.localizedLabel(l10n),
        ),
      );
    } else {
      context.showSuccessAlert(
        l10n.settingsShortcutUpdated(
          action.localizedLabel(l10n),
          nextBinding.displayLabel(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: WispShortcutRegistry.instance,
      builder: (context, _) {
        final registry = WispShortcutRegistry.instance;
        return DesktopSettingsGroup(
          title: l10n.settingsKeyboardShortcutsGroup,
          children: [
            if (registry.hasAnyOverrides)
              DesktopSettingsActionRow(
                title: l10n.settingsCustomShortcutsActive,
                subtitle: l10n.settingsCustomShortcutsSubtitle,
                trailing: GenericOutlinedButton(
                  onPressed: () async {
                    await registry.resetAll();
                    if (context.mounted) {
                      context.showSuccessAlert(l10n.settingsShortcutsReset);
                    }
                  },
                  child: Text(l10n.settingsResetAll),
                ),
              ),
            for (final action in WispShortcutAction.values)
              DesktopSettingsActionRow(
                title: action.localizedLabel(l10n),
                trailing: GenericOutlinedButton(
                  onPressed: () => _startCapture(action),
                  child: Text(
                    _capturingAction == action
                        ? l10n.settingsPressKeys
                        : registry.labelFor(action),
                    style: TextStyle(
                      color: registry.hasCustomOverride(action)
                          ? Theme.of(context).colorScheme.primary
                          : colors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

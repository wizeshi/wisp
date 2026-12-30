// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/equalizer_graph.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/android_background_audio_service.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'mobile_settings_components.dart';

/// Mobile Playback settings subpage: streaming quality, gapless, crossfade, and Android background playback.
class MobilePlaybackSettingsPage extends StatefulWidget {
  const MobilePlaybackSettingsPage({super.key});

  @override
  State<MobilePlaybackSettingsPage> createState() =>
      _MobilePlaybackSettingsPageState();
}

class _MobilePlaybackSettingsPageState
    extends State<MobilePlaybackSettingsPage> {
  Future<bool>? _batteryOptimizationFuture;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      _batteryOptimizationFuture =
          AndroidBackgroundAudioService.instance.isIgnoringBatteryOptimizations();
    }
  }

  Future<void> _pickQuality(
    BuildContext context,
    AudioQuality currentQuality,
  ) async {
    final selected = await showMobileSettingsPickerSheet<AudioQuality>(
      context: context,
      title: context.l10n.settingsStreamingQualityTitle,
      subtitle: context.l10n.settingsQualityFallbackNote,
      selectedValue: currentQuality,
      options: AudioQuality.values
          .map(
            (q) => MobileSettingsPickerOption<AudioQuality>(
              value: q,
              label: q.label,
            ),
          )
          .toList(growable: false),
    );

    if (!context.mounted || selected == null || selected == currentQuality) {
      return;
    }

    await context.read<PreferencesProvider>().setPreferredAudioQuality(selected);
    if (context.mounted) {
      context.read<WispAudioHandler>().setPreferredAudioQuality(selected);
    }
  }

  Future<void> _pickDJProvider(
    BuildContext context,
    String currentProvider,
    List<MobileSettingsPickerOption<String>> options,
  ) async {
    final selected = await showMobileSettingsPickerSheet<String>(
      context: context,
      title: context.l10n.settingsDjProviderTitle,
      subtitle: context.l10n.settingsDjAutoSelectNote,
      selectedValue: currentProvider,
      options: options,
    );
    if (!context.mounted || selected == null || selected == currentProvider) {
      return;
    }
    await context.read<PreferencesProvider>().setPreferredDJProvider(selected);
  }

  @override
  Widget build(BuildContext context) {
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
    final metadata = context.watch<MetadataManager?>();
    final djCartridges = metadata?.djCapableCartridges ?? const [];
    final l10n = context.l10n;
    final djOptions = <MobileSettingsPickerOption<String>>[
      MobileSettingsPickerOption(
        value: 'auto',
        label: l10n.settingsDjAutoBest,
      ),
      for (final c in djCartridges)
        MobileSettingsPickerOption(
          value: c.cartridgeId.toLowerCase(),
          label: '${c.displayName} DJ',
        ),
      MobileSettingsPickerOption(
        value: 'builtin',
        label: l10n.settingsDjBuiltin,
      ),
    ];
    final selectedDJProvider =
        djOptions.any((o) => o.value == state.djProvider)
            ? state.djProvider
            : 'auto';
    final selectedDJLabel = djOptions
        .firstWhere((o) => o.value == selectedDJProvider)
        .label;
    final selectedQuality = state.quality;
    final crossfadeEnabled = state.crossfade;
    final crossfadeDurationSeconds = state.crossfadeSecs;

    return MobileSettingsSubpageScaffold(
      title: l10n.settingsCatPlayback,
      children: [
        MobileSettingsActionTile(
          title: l10n.settingsStreamingQualityTitle,
          subtitle: selectedQuality.label,
          showChevron: true,
          onTap: () => _pickQuality(context, selectedQuality),
        ),
        MobileSettingsToggleTile(
          title: l10n.settingsKeepPositionTitle,
          subtitle: l10n.settingsKeepPositionShort,
          value: state.keepPos,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setKeepPositionBetweenRestarts(value);
            if (context.mounted) {
              context
                  .read<WispAudioHandler>()
                  .setKeepPositionBetweenRestarts(value);
            }
          },
        ),
        MobileSettingsToggleTile(
          title: l10n.settingsGaplessTitle,
          subtitle: l10n.settingsGaplessShort,
          value: state.gapless,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setGaplessPlaybackEnabled(value);
            if (context.mounted) {
              await context
                  .read<WispAudioHandler>()
                  .setGaplessPlaybackEnabled(value);
            }
          },
        ),
        MobileSettingsToggleTile(
          title: l10n.settingsCrossfadeTitle,
          subtitle: l10n.settingsCrossfadeShort,
          value: crossfadeEnabled,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setCrossfadeEnabled(value);
            if (context.mounted) {
              await context
                  .read<WispAudioHandler>()
                  .setCrossfadeEnabled(value);
            }
          },
        ),
        if (crossfadeEnabled)
          MobileSettingsSliderTile(
            title: l10n.settingsCrossfadeDurationTitle,
            valueLabel: '${crossfadeDurationSeconds.toInt()}s',
            valueLabelBuilder: (v) => '${v.toInt()}s',
            value: crossfadeDurationSeconds.clamp(1.0, 6.0).toInt().toDouble(),
            min: 1,
            max: 6,
            divisions: 5,
            onChangeEnd: (value) async {
              await context
                  .read<PreferencesProvider>()
                  .setCrossfadeDurationSeconds(value);
              if (context.mounted) {
                await context
                    .read<WispAudioHandler>()
                    .setCrossfadeDurationSeconds(value);
              }
            },
          ),
        MobileSettingsToggleTile(
          title: l10n.settingsLoudnessTitle,
          subtitle: l10n.settingsLoudnessShort,
          value: state.loudnessNorm,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setLoudnessNormalizationEnabled(value);
            if (context.mounted) {
              await context
                  .read<WispAudioHandler>()
                  .setLoudnessNormalizationEnabled(value);
            }
          },
        ),
        MobileSettingsToggleTile(
          title: l10n.settingsEqualizerTitle,
          subtitle: l10n.settingsEqualizerShort,
          value: state.eqEnabled,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setEqualizerEnabled(value);
            if (context.mounted) {
              await context
                  .read<WispAudioHandler>()
                  .setEqualizerEnabled(value);
            }
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: state.eqEnabled
              ? EqualizerGraphWidget(
                  bands: state.eqBands,
                  preset: state.eqPreset,
                  compact: true,
                  onLiveBandsChanged: (bands) {
                    context.read<WispAudioHandler>().setEqualizerBands(bands);
                  },
                  onBandsCommitted: (bands, preset) async {
                    await context
                        .read<PreferencesProvider>()
                        .setEqualizerBands(bands, preset: preset);
                    if (context.mounted) {
                      await context
                          .read<WispAudioHandler>()
                          .setEqualizerBands(bands);
                    }
                  },
                )
              : const SizedBox.shrink(),
        ),
        MobileSettingsActionTile(
          title: l10n.settingsDjProviderTitle,
          subtitle: selectedDJLabel,
          showChevron: true,
          onTap: () =>
              _pickDJProvider(context, selectedDJProvider, djOptions),
        ),
        MobileSettingsToggleTile(
          title: l10n.settingsAutoSkipDjVoiceTitle,
          subtitle: l10n.settingsAutoSkipDjShort,
          value: state.autoSkipDJVoice,
          onChanged: (value) async {
            await context
                .read<PreferencesProvider>()
                .setAutoSkipDJVoice(value);
            if (context.mounted) {
              context.read<WispAudioHandler>().setAutoSkipDJVoice(value);
            }
          },
        ),
        if (Platform.isAndroid)
          _buildAndroidBatteryOptimizationTile(context),
        ListenableBuilder(
          listenable: YouTubeEnginesService.instance,
          builder: (context, _) {
            final prefs = context.watch<PreferencesProvider>();
            final summary =
                YouTubeEnginesService.instance.buildSummaryLabel(prefs);
            return MobileSettingsActionTile(
              title: l10n.ytEnginesTitle,
              subtitle: summary,
              showChevron: true,
              onTap: () => AppNavigation.instance.openYouTubeEngines(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildAndroidBatteryOptimizationTile(BuildContext context) {
    final colors = context.colors;

    return FutureBuilder<bool>(
      future: _batteryOptimizationFuture,
      builder: (context, snapshot) {
        final isIgnoring = snapshot.data ?? true;
        final amberColor = colors.isDark ? Colors.amber : Colors.amber[800]!;

        return MobileSettingsActionTile(
          title: context.l10n.settingsBackgroundPlaybackTitle,
          subtitle: isIgnoring
              ? context.l10n.settingsBatteryUnrestricted
              : context.l10n.settingsBatteryAllow,
          subtitleColor: isIgnoring ? colors.textSecondary : amberColor,
          onTap: isIgnoring
              ? null
              : () async {
                  await AndroidBackgroundAudioService.instance
                      .requestIgnoreBatteryOptimizations();
                  if (mounted) {
                    setState(() {
                      _batteryOptimizationFuture =
                          AndroidBackgroundAudioService.instance
                              .isIgnoringBatteryOptimizations();
                    });
                  }
                },
          trailing: isIgnoring
              ? const Icon(
                  Icons.check_circle_outline_rounded,
                  color: Colors.green,
                  size: 20,
                )
              : GenericButton.tonal(
                  onPressed: () async {
                    await AndroidBackgroundAudioService.instance
                        .requestIgnoreBatteryOptimizations();
                    if (mounted) {
                      setState(() {
                        _batteryOptimizationFuture =
                            AndroidBackgroundAudioService.instance
                                .isIgnoringBatteryOptimizations();
                      });
                    }
                  },
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(context.l10n.settingsAllow),
                ),
        );
      },
    );
  }
}

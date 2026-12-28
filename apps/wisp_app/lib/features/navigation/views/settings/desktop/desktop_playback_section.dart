// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/equalizer_graph.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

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
          title: SettingsCategory.playback.title,
          subtitle: SettingsCategory.playback.subtitle,
        ),
        DesktopSettingsGroup(
          title: 'Audio',
          children: [
            DesktopSettingsActionRow(
              title: 'Streaming quality',
              subtitle:
                  'Preferred stream quality (falls back if unsupported)',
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
              title: 'Keep position on restart',
              subtitle: 'Resume playback from where you left off',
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
              title: 'Gapless playback',
              subtitle: 'Remove silence between consecutive tracks',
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
                  title: 'Crossfade',
                  subtitle: 'Smoothly fade between tracks',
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
                              title: 'Crossfade duration',
                              subtitle: 'Length of the overlap between tracks',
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
              title: 'Loudness normalization',
              subtitle: 'Keep perceived volume consistent across tracks',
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
                  title: 'Equalizer',
                  subtitle: '5-band graphic equalizer curve',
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
                  title: 'YouTube engines',
                  titleBadge: updates > 0
                      ? DesktopSettingsStatusBadge(
                          label:
                              '$updates ${updates == 1 ? 'update' : 'updates'}',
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
    final options = <DesktopDropdownOption<String>>[
      const DesktopDropdownOption(value: 'auto', label: 'Auto (best available)'),
      for (final c in djCartridges)
        DesktopDropdownOption(
          value: c.cartridgeId.toLowerCase(),
          label: '${c.displayName} DJ',
        ),
      const DesktopDropdownOption(
        value: 'builtin',
        label: 'wisp DJ (Built-in)',
      ),
    ];
    final selectedValue = options.any((o) => o.value == preferredProvider)
        ? preferredProvider
        : 'auto';

    return DesktopSettingsGroup(
      title: 'DJ',
      children: [
        DesktopSettingsActionRow(
          title: 'DJ provider',
          subtitle: 'Choose a cartridge DJ override or wisp\'s built-in DJ',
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
          title: 'Auto-skip DJ voice',
          subtitle:
              'Skip spoken DJ commentary while keeping transcripts in DJ chat',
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

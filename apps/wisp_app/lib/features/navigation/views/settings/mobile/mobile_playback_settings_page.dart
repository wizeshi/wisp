// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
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
  Future<void> _pickQuality(
    BuildContext context,
    AudioQuality currentQuality,
  ) async {
    final selected = await showMobileSettingsPickerSheet<AudioQuality>(
      context: context,
      title: 'Streaming quality',
      subtitle: 'Falls back to highest available if unsupported.',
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

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<PreferencesProvider>();
    final selectedQuality = prefs.preferredAudioQuality;
    final crossfadeEnabled = prefs.crossfadeEnabled;
    final crossfadeDurationSeconds = prefs.crossfadeDurationSeconds;

    return MobileSettingsSubpageScaffold(
      title: 'Playback',
      children: [
        MobileSettingsActionTile(
          title: 'Streaming quality',
          subtitle: selectedQuality.label,
          showChevron: true,
          onTap: () => _pickQuality(context, selectedQuality),
        ),
        MobileSettingsToggleTile(
          title: 'Keep position on restart',
          subtitle: 'Resume where you left off',
          value: prefs.keepPositionBetweenRestarts,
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
          title: 'Gapless playback',
          subtitle: 'Remove silence between tracks',
          value: prefs.gaplessPlaybackEnabled,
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
          title: 'Crossfade',
          subtitle: 'Fade between tracks',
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
            title: 'Crossfade duration',
            valueLabel: '${crossfadeDurationSeconds.toInt()}s',
            value: crossfadeDurationSeconds.clamp(1.0, 6.0).toInt().toDouble(),
            min: 1,
            max: 6,
            divisions: 5,
            onChanged: (value) async {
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
        if (Platform.isAndroid)
          _buildAndroidBatteryOptimizationTile(context),
      ],
    );
  }

  Widget _buildAndroidBatteryOptimizationTile(BuildContext context) {
    final colors = context.colors;

    return FutureBuilder<bool>(
      future: AndroidBackgroundAudioService.instance
          .isIgnoringBatteryOptimizations(),
      builder: (context, snapshot) {
        final isIgnoring = snapshot.data ?? true;
        final amberColor = colors.isDark ? Colors.amber : Colors.amber[800]!;

        return MobileSettingsActionTile(
          title: 'Background playback',
          subtitle: isIgnoring
              ? 'Unrestricted battery enabled'
              : 'Allow unrestricted battery usage',
          subtitleColor: isIgnoring ? colors.textSecondary : amberColor,
          onTap: isIgnoring
              ? null
              : () async {
                  await AndroidBackgroundAudioService.instance
                      .requestIgnoreBatteryOptimizations();
                  if (mounted) setState(() {});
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
                    if (mounted) setState(() {});
                  },
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: const Text('Allow'),
                ),
        );
      },
    );
  }
}

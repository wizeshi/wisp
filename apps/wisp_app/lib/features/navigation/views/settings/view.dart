// Copyright © 2026 wizeshi

/// Settings page with Spotify authentication
library;

import 'dart:io' show Directory, Platform, Process;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/style/generic_radio.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/features/settings/widgets/settings_content.dart';
import 'package:wisp/features/settings/widgets/cache_deletion_dialog.dart';
import 'package:wisp/features/settings/widgets/discord_settings_card.dart';
import 'package:wisp/features/settings/widgets/trusted_devices_dialog.dart';
import 'package:wisp/features/settings/widgets/update_widget.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_category.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_category_page.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_home.dart';
import 'package:wisp/services/system/android_background_audio_service.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/inputs/owned_text_controller_builder.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class SettingsPage extends StatefulWidget {
  final String? initialSection;

  const SettingsPage({super.key, this.initialSection});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

typedef SettingsView = SettingsPage;

class _SettingsPageState extends State<SettingsPage> {
  bool get _isMobile => isMobilePlatform;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final prefs = context.read<PreferencesProvider>();
        CartridgesRepositoryService.instance.checkForUpdates(preferences: prefs);
      }
    });
  }

  Future<void> _showCacheDeleteDialog() => CacheDeletionDialog.show(context);

  Future<void> _handleAuthLogin(JsAuthSource auth) async {
    try {
      await auth.login();
      if (mounted) {
        context.showSuccessAlert(
          'Successfully authenticated with ${auth.displayName}!',
        );
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert('Login failed: $e');
      }
    }
  }

  Future<void> _handleAuthLogout(JsAuthSource auth) async {
    try {
      await auth.logout();
      if (mounted) {
        context.showSuccessAlert('Logged out successfully');
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert('Logout failed: $e');
      }
    }
  }

  Future<void> _handleYouTubeLogin(YouTubeMetadataCartridge yt) async {
    final option = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final colors = ctx.colors;
        return AlertDialog(
          backgroundColor: colors.surfaceElevated,
          title: Text(
            'YouTube Music Login',
            style: TextStyle(color: colors.textPrimary),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose how you want to sign in to YouTube Music:',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              GenericElevatedButton(
                onPressed: () => Navigator.pop(ctx, 'webview'),
                child: const Text('Sign in with Webview'),
              ),
              const SizedBox(height: 12),
              GenericOutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'cookies'),
                child: const Text('Import Cookies / Session'),
              ),
            ],
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: Text(
                'Cancel',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          ],
        );
      },
    );

    if (!mounted) return;

    if (option == 'webview') {
      try {
        await yt.login(context);
        if (mounted && yt.isAuthenticated) {
          context.showSuccessAlert('Successfully connected to YouTube Music!');
        }
      } catch (e) {
        if (mounted) context.showErrorAlert('YouTube login failed: $e');
      }
    } else if (option == 'cookies') {
      final String? rawCookies = await showDialog<String>(
        context: context,
        builder: (ctx) => OwnedTextControllerBuilder(
          builder: (ctx, controller) {
            final colors = ctx.colors;
            return AlertDialog(
              backgroundColor: colors.surfaceElevated,
              title: Text(
                'Import YouTube Cookies',
                style: TextStyle(color: colors.textPrimary),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paste your YouTube cookies (e.g. "SAPISID=...; SID=..." or multi-line "SAPISID: ..."):',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    maxLines: 6,
                    style: TextStyle(color: colors.textPrimary, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: 'SAPISID=...\nSID=...\nLOGIN_INFO=...',
                      hintStyle: TextStyle(color: colors.textMuted),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                GenericTextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                GenericElevatedButton(
                  onPressed: () => Navigator.pop(ctx, controller.text),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        ),
      );

      if (!mounted) return;

      if (rawCookies != null) {
        final cookies = YouTubeMetadataCartridge.parseCookieString(rawCookies);
        if (cookies.isEmpty) {
          context.showWarningAlert('No valid cookies found in text');
          return;
        }
        final success = await yt.setCookies(cookies);
        if (mounted) {
          if (success) {
            context.showSuccessAlert(
              'Successfully connected to YouTube Music!',
            );
          } else {
            context.showErrorAlert(
              'Could not authenticate with provided cookies',
            );
          }
        }
      }
    }
  }

  Future<void> _handleYouTubeLogout(YouTubeMetadataCartridge yt) async {
    try {
      await yt.logout();
      if (mounted) {
        context.showSuccessAlert('Disconnected from YouTube Music');
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert('Logout failed: $e');
      }
    }
  }

  String _handoffSecurityPageLabel(HandoffSecurityLevel level) {
    switch (level) {
      case HandoffSecurityLevel.keyExchange:
        return 'Key-Exchange';
      case HandoffSecurityLevel.pinBased:
        return 'PIN-based';
    }
  }

  String _handoffSecuritySheetDescription(HandoffSecurityLevel level) {
    switch (level) {
      case HandoffSecurityLevel.keyExchange:
        return 'Easiest, Recommended';
      case HandoffSecurityLevel.pinBased:
        return 'Safer, Inconvenient';
    }
  }

  String _handoffSecurityTooltip(HandoffSecurityLevel level) {
    switch (level) {
      case HandoffSecurityLevel.keyExchange:
        return 'Easiest, Recommended';
      case HandoffSecurityLevel.pinBased:
        return 'Safer, Inconvenient';
    }
  }

  Future<void> _showTrustedDevicesDialog() =>
      TrustedDevicesDialog.show(context);

  void _showSnackBar(String message) {
    if (!mounted) return;
    context.showInfoAlert(message);
  }

  bool get _isDesktop => isDesktopPlatform;

  Future<Directory> _resolveAudioCacheDirectory() async {
    await AudioCacheManager.instance.initialize();
    final appDir = await getApplicationCacheDirectory();
    final cacheDir = Directory('${appDir.path}/audio_cache');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  Future<void> _openAudioCacheFolder() async {
    if (!_isDesktop) {
      return;
    }

    try {
      final cacheDir = await _resolveAudioCacheDirectory();
      if (Platform.isWindows) {
        final normalizedPath = cacheDir.absolute.path.replaceAll('/', '\\');
        await Process.start('explorer.exe', [normalizedPath]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [cacheDir.path]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [cacheDir.path]);
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert('Could not open cache folder: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = isDesktopPlatform;

    if (!isDesktop) {
      final mappedCategory = MobileSettingsCategory.fromSection(
        widget.initialSection,
      );
      if (mappedCategory != null) {
        return MobileSettingsCategoryPage(category: mappedCategory);
      }
      return const MobileSettingsHome();
    }

    final content = SettingsContent(
      initialSection: widget.initialSection,
      buildYouTubeCard: _buildYouTubeCard,
      buildCartridgeCard: _buildCartridgeCard,
      buildCacheSettingsCard: _buildCacheSettingsCard,
      buildStylePreferenceRow: _buildStylePreferenceRow,
      buildThemePreferenceRow: _buildThemePreferenceRow,
      buildUiScalePreferenceRow: _buildUiScalePreferenceRow,
      buildAudioPreferenceRow: _buildAudioPreferenceRow,
      buildHandoffPreferenceRow: _buildHandoffPreferenceRow,
      buildSocialSection: (context) => const DiscordSettingsCard(),
      buildAnimatedCanvasRow: _buildAnimatedCanvasPreferenceRow,
      buildAllowWritingRow: _buildAllowWritingPreferenceRow,
      buildPausedBackgroundWidgetsRow: _buildPausedBackgroundWidgetsRow,
      buildCreditsSection: _buildCreditsSection,
      buildDebugSection: _buildDebugSection,
      showSnackBar: _showSnackBar,
    );

    return Scaffold(backgroundColor: Colors.transparent, body: content);
  }

  Widget _buildUiScalePreferenceRow() {
    final colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'UI Scale',
            style: TextStyle(color: colors.textPrimary, fontSize: 14),
          ),
          Text(
            'Adjust interface size for your monitor',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 16),
          Selector<PreferencesProvider, int>(
            selector: (_, prefs) => prefs.uiScalePercent,
            builder: (context, selectedPercent, _) {
              return GenericHorizontalRadioGroup<int>(
                options: kUiScalePercentOptions
                    .map(
                      (percent) => GenericRadioOption<int>(
                        value: percent,
                        label: '$percent%',
                      ),
                    )
                    .toList(growable: false),
                groupValue: selectedPercent,
                onChanged: (value) {
                  context.read<PreferencesProvider>().setUiScalePercent(value);
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCacheSettingsCard(BuildContext context) {
    return ListenableBuilder(
      listenable: AudioCacheManager.instance,
      builder: (context, _) {
        final cacheManager = AudioCacheManager.instance;
        final colors = context.colors;
        final isDesktop = _isDesktop;
        final userMB = cacheManager.userDownloadsSizeMB;
        final autoMB = cacheManager.autoCacheSizeMB;
        final maxMB = cacheManager.maxCacheSizeMB;
        final freeMB = (maxMB - (userMB + autoMB)).clamp(0, maxMB);
        final autoCacheLegendColor = colors.isDark
            ? Colors.purpleAccent[100]!
            : Colors.purple[400]!;

        Color statusColor;
        String statusLabel;
        switch (cacheManager.storageStatus) {
          case StorageStatus.fullPaused:
            statusColor = Colors.redAccent;
            statusLabel = 'Cache full (Auto-cache paused)';
            break;
          case StorageStatus.warning:
            statusColor = colors.isDark
                ? Colors.amberAccent
                : Colors.amber[800]!;
            statusLabel = 'Near limit';
            break;
          case StorageStatus.normal:
            statusColor = Theme.of(context).colorScheme.primary;
            statusLabel = 'Operational';
            break;
        }

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.storage, color: statusColor, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Storage & Audio Cache',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: statusColor.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                statusLabel,
                                style: TextStyle(
                                  color: statusColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${cacheManager.currentCacheSizeMB} MB of $maxMB MB used '
                          '• ${cacheManager.cachedTrackCount} tracks total',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Segmented Storage Bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    children: [
                      if (userMB > 0)
                        Expanded(
                          flex: userMB,
                          child: Container(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      if (autoMB > 0)
                        Expanded(
                          flex: autoMB,
                          child: Container(color: autoCacheLegendColor),
                        ),
                      if (freeMB > 0)
                        Expanded(
                          flex: freeMB,
                          child: Container(color: colors.trackInactive),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Storage Legend
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  _buildLegendItem(
                    color: Theme.of(context).colorScheme.primary,
                    label:
                        '${cacheManager.userDownloadCount} downloaded ($userMB MB)',
                  ),
                  _buildLegendItem(
                    color: autoCacheLegendColor,
                    label: '${cacheManager.autoCacheCount} cached ($autoMB MB)',
                  ),
                  _buildLegendItem(
                    color: colors.textMuted,
                    label: '$freeMB MB free',
                  ),
                ],
              ),
              if (cacheManager.isStorageFull)
                Container(
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.redAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Storage limit reached. Playback auto-caching is paused to protect your downloaded music. Clear cache or raise limit to resume.',
                          style: TextStyle(
                            color: colors.isDark
                                ? Colors.red[200]
                                : Colors.red[900],
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (cacheManager.storageStatus == StorageStatus.warning)
                Container(
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color:
                          (colors.isDark
                                  ? Colors.amberAccent
                                  : Colors.amber[800]!)
                              .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: colors.isDark
                            ? Colors.amberAccent
                            : Colors.amber[800],
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Storage is nearly full. Oldest auto-cached tracks will be pruned when new music is streamed.',
                          style: TextStyle(
                            color: colors.isDark
                                ? Colors.amber[200]
                                : Colors.amber[900],
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              _buildSliderSetting(
                'Maximum Cache Size',
                '${cacheManager.maxCacheSizeMB} MB',
                cacheManager.maxCacheSizeMB.toDouble(),
                100,
                4096,
                (value) {
                  cacheManager.setMaxCacheSize(value.toInt() * 1024 * 1024);
                },
                divisions: 19,
                valueLabelBuilder: (v) => '${v.toInt()} MB',
              ),
              const SizedBox(height: 16),
              _buildSliderSetting(
                'Pre-cache Next Tracks',
                '${cacheManager.preCacheCount} tracks',
                cacheManager.preCacheCount.toDouble(),
                0,
                5,
                (value) {
                  cacheManager.setPreCacheCount(value.toInt());
                },
                divisions: 5,
                valueLabelBuilder: (v) => '${v.toInt()} tracks',
              ),
              const SizedBox(height: 16),
              _buildSliderSetting(
                'Concurrent Downloads',
                '${cacheManager.maxConcurrentDownloads}',
                cacheManager.maxConcurrentDownloads.toDouble(),
                1,
                5,
                (value) {
                  cacheManager.setMaxConcurrentDownloads(value.toInt());
                },
                divisions: 4,
                valueLabelBuilder: (v) => '${v.toInt()}',
              ),
              Divider(color: colors.borderSubtle, height: 32),
              _buildToggleSetting(
                'Auto-cache while playing',
                'Download tracks as you play them',
                cacheManager.autoCacheEnabled,
                (value) {
                  cacheManager.setAutoCacheEnabled(value);
                },
              ),
              const SizedBox(height: 12),
              _buildToggleSetting(
                'WiFi/Ethernet-only downloads',
                'Only download when connected to WiFi or Ethernet',
                cacheManager.wifiOnlyDownloads,
                (value) {
                  cacheManager.setWifiOnlyDownloads(value);
                },
              ),
              const SizedBox(height: 12),
              _buildToggleSetting(
                'Network-only mode',
                'Only stream tracks, no caching',
                cacheManager.networkOnlyMode,
                (value) {
                  cacheManager.setNetworkOnlyMode(value);
                },
              ),
              Divider(color: colors.borderSubtle, height: 32),
              Row(
                children: [
                  if (isDesktop) ...[
                    Expanded(
                      child: GenericOutlinedButton.icon(
                        onPressed: _openAudioCacheFolder,
                        icon: const Icon(Icons.folder_open_outlined, size: 18),
                        label: const Text('Go to Folder'),
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.border),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: GenericOutlinedButton.icon(
                      onPressed: () => AppNavigation.instance.openDownloads(),
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('Downloads'),
                      foregroundColor: colors.textSecondary,
                      side: BorderSide(color: colors.border),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GenericOutlinedButton.icon(
                      onPressed: () => _showCacheDeleteDialog(),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Clear'),
                      foregroundColor: Colors.red[400],
                      side: BorderSide(color: Colors.red[700]!),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLegendItem({required Color color, required String label}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(color: context.colors.textSecondary, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildSliderSetting(
    String label,
    String valueLabel,
    double value,
    double min,
    double max,
    ValueChanged<double> onChangeEnd, {
    int? divisions,
    String Function(double)? valueLabelBuilder,
  }) {
    return _DeferredSettingsSlider(
      label: label,
      valueLabel: valueLabel,
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      valueLabelBuilder: valueLabelBuilder,
      onChangeEnd: onChangeEnd,
    );
  }

  Widget _buildToggleSetting(
    String label,
    String description,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    final colors = context.colors;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        GenericSwitch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: Theme.of(context).colorScheme.primary,
        ),
      ],
    );
  }

  Widget _buildCartridgeCard(
    BuildContext context,
    JsAuthSource auth,
    String name,
    IconData icon,
    Color accentColor,
  ) {
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final isConnected = auth.isAuthenticated;
        final colors = context.colors;

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CartridgeIcon(
                    cartridgeId: auth.id,
                    type: 'auth',
                    size: 32,
                    fallbackIcon: icon,
                    color: accentColor,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            if (isConnected) ...[
                              const SizedBox(width: 8),
                              Icon(
                                Icons.check_circle,
                                color: colors.isDark
                                    ? Colors.greenAccent
                                    : Colors.green.shade700,
                                size: 16,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isConnected) ...[
                        GenericIconButton(
                          icon: Icon(Icons.logout, color: colors.textSecondary),
                          onPressed: () => _handleAuthLogout(auth),
                          tooltip: 'Sign out',
                        ),
                      ] else ...[
                        GenericIconButton(
                          icon: Icon(Icons.login, color: accentColor),
                          onPressed: () => _handleAuthLogin(auth),
                          tooltip: 'Sign in',
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              if (!isConnected) ...[
                const SizedBox(height: 12),
                Text(
                  'Sign in to sync your library and lyrics',
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildYouTubeCard(BuildContext context) {
    return Consumer<YouTubeMetadataCartridge?>(
      builder: (context, yt, _) {
        if (yt == null) return const SizedBox.shrink();

        final isConnected = yt.isAuthenticated;
        final colors = context.colors;
        const accentColor = Color(0xFFFF0000);

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: accentColor,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'YouTube Music',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: colors.textPrimary,
                              ),
                            ),
                            if (isConnected) ...[
                              const SizedBox(width: 8),
                              Icon(
                                Icons.check_circle,
                                color: colors.isDark
                                    ? Colors.greenAccent
                                    : Colors.green.shade700,
                                size: 16,
                              ),
                            ],
                          ],
                        ),
                        if (isConnected && yt.userDisplayName != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            yt.userDisplayName!,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isConnected) ...[
                        GenericIconButton(
                          icon: Icon(Icons.logout, color: colors.textSecondary),
                          onPressed: () => _handleYouTubeLogout(yt),
                          tooltip: 'Sign out',
                        ),
                      ] else ...[
                        GenericIconButton(
                          icon: const Icon(Icons.login, color: accentColor),
                          onPressed: () => _handleYouTubeLogin(yt),
                          tooltip: 'Sign in',
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              if (!isConnected) ...[
                const SizedBox(height: 12),
                Text(
                  'Sign in to sync your YouTube Music library and liked tracks',
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildStylePreferenceRow() {
    final options = [AppStyle.Spotify, AppStyle.AppleMusic, AppStyle.Original];
    final colors = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Style',
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
              Text(
                "Replicates a style you're familiar with",
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Selector<PreferencesProvider, AppStyle>(
          selector: (context, prefs) => prefs.style,
          builder: (context, selectedStyle, child) {
            if (_isMobile) {
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showStyleSelectionSheet(selectedStyle, options),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        selectedStyle.toString(),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.keyboard_arrow_down,
                        color: colors.textPrimary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              );
            }

            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: DropdownButton<AppStyle>(
                value: selectedStyle,
                mouseCursor: SystemMouseCursors.click,
                items: options
                    .map(
                      (style) => DropdownMenuItem(
                        value: style,
                        child: Text(
                          style.toString(),
                          style: TextStyle(color: colors.textPrimary),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value == null) return;
                  context.read<PreferencesProvider>().setStyle(value);
                },
                dropdownColor: colors.surfaceElevated,
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
            );
          },
        ),
      ],
    );
  }

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };

  Widget _buildThemePreferenceRow() {
    const options = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];
    final colors = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Theme',
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
              Text(
                'Choose Light, Dark, or match your system',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Selector<PreferencesProvider, ThemeMode>(
          selector: (context, prefs) => prefs.themeMode,
          builder: (context, selectedMode, child) {
            if (_isMobile) {
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showThemeSelectionSheet(selectedMode, options),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _themeModeLabel(selectedMode),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.keyboard_arrow_down,
                        color: colors.textPrimary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              );
            }

            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: DropdownButton<ThemeMode>(
                value: selectedMode,
                mouseCursor: SystemMouseCursors.click,
                items: options
                    .map(
                      (mode) => DropdownMenuItem(
                        value: mode,
                        child: Text(
                          _themeModeLabel(mode),
                          style: TextStyle(color: colors.textPrimary),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value == null) return;
                  context.read<PreferencesProvider>().setThemeMode(value);
                },
                dropdownColor: colors.surfaceElevated,
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _showThemeSelectionSheet(
    ThemeMode selectedMode,
    List<ThemeMode> options,
  ) async {
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final sheetColors = sheetContext.colors;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              ...options.map(
                (mode) => ListTile(
                  title: Text(
                    _themeModeLabel(mode),
                    style: TextStyle(color: sheetColors.textPrimary),
                  ),
                  trailing: mode == selectedMode
                      ? Icon(
                          Icons.check,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(mode),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null || selected == selectedMode) {
      return;
    }

    await context.read<PreferencesProvider>().setThemeMode(selected);
  }

  Future<void> _showStyleSelectionSheet(
    AppStyle selectedStyle,
    List<AppStyle> options,
  ) async {
    final selected = await showModalBottomSheet<AppStyle>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final sheetColors = sheetContext.colors;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              ...options.map(
                (style) => ListTile(
                  title: Text(
                    style.toString(),
                    style: TextStyle(color: sheetColors.textPrimary),
                  ),
                  trailing: style == selectedStyle
                      ? Icon(
                          Icons.check,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(style),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null || selected == selectedStyle) {
      return;
    }

    await context.read<PreferencesProvider>().setStyle(selected);
  }

  Future<void> _showQualitySelectionSheet(
    AudioQuality selectedQuality,
    List<AudioQuality> options,
  ) async {
    final selected = await showModalBottomSheet<AudioQuality>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final sheetColors = sheetContext.colors;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              ...options.map(
                (q) => ListTile(
                  title: Text(
                    q.label,
                    style: TextStyle(color: sheetColors.textPrimary),
                  ),
                  trailing: q == selectedQuality
                      ? Icon(
                          Icons.check,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(q),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null || selected == selectedQuality) {
      return;
    }

    await context.read<PreferencesProvider>().setPreferredAudioQuality(
      selected,
    );
    if (mounted) {
      context
          .read<global_audio_player.WispAudioHandler>()
          .setPreferredAudioQuality(selected);
    }
  }

  Widget _buildAudioPreferenceRow() {
    return Consumer<PreferencesProvider>(
      builder: (context, prefs, child) {
        final crossfadeEnabled = prefs.crossfadeEnabled;
        final crossfadeDurationSeconds = prefs.crossfadeDurationSeconds;
        final selectedQuality = prefs.preferredAudioQuality;
        const qualityOptions = AudioQuality.values;
        final colors = context.colors;

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Streaming Quality',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Preferred audio stream quality (cascades to highest available if unsupported)',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_isMobile)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _showQualitySelectionSheet(
                        selectedQuality,
                        qualityOptions,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              selectedQuality.label,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.keyboard_arrow_down,
                              color: colors.textPrimary,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: DropdownButton<AudioQuality>(
                        value: selectedQuality,
                        mouseCursor: SystemMouseCursors.click,
                        items: qualityOptions
                            .map(
                              (q) => DropdownMenuItem(
                                value: q,
                                child: Text(
                                  q.label,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) async {
                          if (value == null) return;
                          await context
                              .read<PreferencesProvider>()
                              .setPreferredAudioQuality(value);
                          if (context.mounted) {
                            context
                                .read<global_audio_player.WispAudioHandler>()
                                .setPreferredAudioQuality(value);
                          }
                        },
                        dropdownColor: colors.surfaceElevated,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Keep position between restarts',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Resume playback from the exact position where you left off',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GenericSwitch(
                    value: prefs.keepPositionBetweenRestarts,
                    onChanged: (value) async {
                      await context
                          .read<PreferencesProvider>()
                          .setKeepPositionBetweenRestarts(value);
                      if (context.mounted) {
                        context
                            .read<global_audio_player.WispAudioHandler>()
                            .setKeepPositionBetweenRestarts(value);
                      }
                    },
                    activeThumbColor: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gapless Playback',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Minimizes empty space between tracks',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GenericSwitch(
                    value: prefs.gaplessPlaybackEnabled,
                    onChanged: (value) async {
                      await context
                          .read<PreferencesProvider>()
                          .setGaplessPlaybackEnabled(value);
                      if (context.mounted) {
                        await context
                            .read<global_audio_player.WispAudioHandler>()
                            .setGaplessPlaybackEnabled(value);
                      }
                    },
                    activeThumbColor: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Crossfade',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Seamlessly transition between songs',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GenericSwitch(
                    value: crossfadeEnabled,
                    onChanged: (value) async {
                      await context
                          .read<PreferencesProvider>()
                          .setCrossfadeEnabled(value);

                      if (context.mounted) {
                        await context
                            .read<global_audio_player.WispAudioHandler>()
                            .setCrossfadeEnabled(value);
                      }
                    },
                    activeThumbColor: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
              if (crossfadeEnabled) ...[
                const SizedBox(height: 16),
                _DeferredSettingsSlider(
                  label: 'Crossfade Duration',
                  subtitle: 'How long the crossfade lasts',
                  valueLabel: '${crossfadeDurationSeconds.toInt()}s',
                  value: crossfadeDurationSeconds
                      .clamp(1.0, 6.0)
                      .toInt()
                      .toDouble(),
                  min: 1,
                  max: 6,
                  divisions: 5,
                  valueLabelBuilder: (v) => '${v.toInt()}s',
                  onChangeEnd: (value) async {
                    await context
                        .read<PreferencesProvider>()
                        .setCrossfadeDurationSeconds(value);
                    if (context.mounted) {
                      await context
                          .read<global_audio_player.WispAudioHandler>()
                          .setCrossfadeDurationSeconds(value);
                    }
                  },
                ),
              ],
              if (Platform.isAndroid) ...[
                const SizedBox(height: 16),
                _buildAndroidBatteryOptimizationRow(),
              ],
              const SizedBox(height: 16),
              _buildYouTubeEnginesRow(prefs),
            ],
          ),
        );
      },
    );
  }

  Widget _buildYouTubeEnginesRow(PreferencesProvider prefs) {
    final colors = context.colors;
    return ListenableBuilder(
      listenable: YouTubeEnginesService.instance,
      builder: (context, _) {
        final service = YouTubeEnginesService.instance;
        final updates = service.updatesAvailableCount;
        final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;
        final summary = service.buildSummaryLabel(prefs);

        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'YouTube Engines',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                      if (updates > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: amberAccent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$updates ${updates == 1 ? 'update' : 'updates'}',
                            style: TextStyle(
                              color: amberAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    summary,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            GenericOutlinedButton(
              onPressed: () => AppNavigation.instance.openYouTubeEngines(),
              child: const Text('Manage'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAndroidBatteryOptimizationRow() {
    final colors = context.colors;
    return FutureBuilder<bool>(
      future: AndroidBackgroundAudioService.instance
          .isIgnoringBatteryOptimizations(),
      builder: (context, snapshot) {
        final isIgnoring = snapshot.data ?? true;
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Background Playback',
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                  Text(
                    isIgnoring
                        ? 'Battery optimization is disabled'
                        : 'Allow unrestricted battery usage for background streaming',
                    style: TextStyle(
                      color: isIgnoring
                          ? colors.textSecondary
                          : (colors.isDark ? Colors.amber : Colors.amber[800]),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (!isIgnoring)
              GenericButton(
                child: const Text('Allow'),
                onPressed: () async {
                  await AndroidBackgroundAudioService.instance
                      .requestIgnoreBatteryOptimizations();
                  if (mounted) setState(() {});
                },
              )
            else
              const Icon(
                Icons.check_circle_outline,
                color: Colors.green,
                size: 20,
              ),
          ],
        );
      },
    );
  }

  Widget _buildHandoffPreferenceRow() {
    return Consumer<PreferencesProvider>(
      builder: (context, prefs, child) {
        final options = const [
          HandoffSecurityLevel.keyExchange,
          HandoffSecurityLevel.pinBased,
        ];
        final selectedLevel = prefs.handoffSecurityLevel;
        final colors = context.colors;

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LAN Connect',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Discover and hand off playback with wisp devices on your network',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GenericSwitch(
                    value: prefs.lanConnectEnabled,
                    onChanged: (value) async {
                      await context
                          .read<PreferencesProvider>()
                          .setLanConnectEnabled(value);
                    },
                    activeThumbColor: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Security Level',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Determines how securely devices are authenticated for handoff',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_isMobile)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _showHandoffSecuritySelectionSheet(
                        selectedLevel,
                        options,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _handoffSecurityPageLabel(selectedLevel),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.keyboard_arrow_down,
                              color: colors.textPrimary,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SegmentedButton<HandoffSecurityLevel>(
                      segments: options
                          .map(
                            (level) => ButtonSegment<HandoffSecurityLevel>(
                              value: level,
                              label: Tooltip(
                                message: _handoffSecurityTooltip(level),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  child: Text(level.label),
                                ),
                              ),
                            ),
                          )
                          .toList(growable: false),
                      selected: {selectedLevel},
                      onSelectionChanged: (selection) async {
                        await context
                            .read<PreferencesProvider>()
                            .setHandoffSecurityLevel(selection.first);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Trusted Devices',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Devices that are auto-allowed for handoff',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GenericTextButton(
                    onPressed: _showTrustedDevicesDialog,
                    child: const Text('View'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showHandoffSecuritySelectionSheet(
    HandoffSecurityLevel selectedLevel,
    List<HandoffSecurityLevel> options,
  ) async {
    final selected = await showModalBottomSheet<HandoffSecurityLevel>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final sheetColors = sheetContext.colors;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              ...options.map(
                (level) => ListTile(
                  title: Text(
                    _handoffSecurityPageLabel(level),
                    style: TextStyle(color: sheetColors.textPrimary),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _handoffSecuritySheetDescription(level),
                      style: TextStyle(
                        color: sheetColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  trailing: level == selectedLevel
                      ? Icon(
                          Icons.check,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(level),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null || selected == selectedLevel) {
      return;
    }

    await context.read<PreferencesProvider>().setHandoffSecurityLevel(selected);
  }

  Widget _buildAnimatedCanvasPreferenceRow() {
    final colors = context.colors;
    return Selector<PreferencesProvider, bool>(
      selector: (context, prefs) => prefs.animatedCanvasEnabled,
      builder: (context, enabled, child) {
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Animated Canvas',
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                  Text(
                    'Enable animated canvas rendering. This increases CPU usage, but looks better.',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GenericSwitch(
              value: enabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setAnimatedCanvasEnabled(
                  value,
                );
              },
              activeThumbColor: Theme.of(context).colorScheme.primary,
            ),
          ],
        );
      },
    );
  }

  Widget _buildPausedBackgroundWidgetsRow(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paused Background Widgets',
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
              ),
              Text(
                'Widgets paused when app is in the background',
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        GenericFilledButton(
          onPressed: () {
            final initialWidgets = List<PausedBackgroundWidget>.from(
              context.read<PreferencesProvider>().pausedBackgroundWidgetsEnabled,
            );
            showDialog(
              context: context,
              builder: (dialogContext) {
                final dialogColors = dialogContext.colors;
                final onPrimary = Theme.of(dialogContext).colorScheme.onPrimary;
                var draftWidgets = initialWidgets;
                return StatefulBuilder(
                  builder: (dialogContext, setDialogState) {
                    return AlertDialog(
                      backgroundColor: dialogColors.surfaceElevated,
                      title: Text(
                        'Paused Background Widgets',
                        style: TextStyle(color: dialogColors.textPrimary),
                      ),
                      content: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 420),
                        child: WispSingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Some background widgets are paused when the app is not in focus.\n'
                                'This saves CPU performance while you\'re doing other things, like gaming or streaming.\n'
                                'If you want some widgets to be active, because you have a multi-monitor setup, you can disable this for them below.',
                                style: TextStyle(
                                  color: dialogColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Column(
                                children: PausedBackgroundWidget.values.map((
                                  widgetItem,
                                ) {
                                  final isSelected = draftWidgets.contains(
                                    widgetItem,
                                  );
                                  return CheckboxListTile(
                                    title: Text(
                                      widgetItem.displayName,
                                      style: TextStyle(
                                        color: dialogColors.textPrimary,
                                      ),
                                    ),
                                    value: isSelected,
                                    onChanged: (value) {
                                      setDialogState(() {
                                        draftWidgets = isSelected
                                            ? draftWidgets
                                                  .where(
                                                    (w) => w != widgetItem,
                                                  )
                                                  .toList()
                                            : [...draftWidgets, widgetItem];
                                      });
                                    },
                                    activeColor: Theme.of(
                                      dialogContext,
                                    ).colorScheme.primary,
                                    checkColor: onPrimary,
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      actions: [
                        GenericTextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              color: dialogColors.textSecondary,
                            ),
                          ),
                        ),
                        GenericFilledButton(
                          onPressed: () {
                            dialogContext
                                .read<PreferencesProvider>()
                                .setPausedBackgroundWidgetsEnabled(
                                  draftWidgets,
                                );
                            Navigator.of(dialogContext).pop();
                          },
                          child: Text(
                            'Save',
                            style: TextStyle(color: onPrimary),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
          backgroundColor: Theme.of(context).colorScheme.primary,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            'Manage',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onPrimary,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAllowWritingPreferenceRow() {
    final colors = context.colors;
    return Selector<PreferencesProvider, bool>(
      selector: (context, prefs) => prefs.allowWriting,
      builder: (context, enabled, child) {
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Allow Writing',
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                  Text(
                    'Allow modifications to playlists/library',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GenericSwitch(
              value: enabled,
              onChanged: (value) {
                context.read<PreferencesProvider>().setAllowWriting(value);
              },
              activeThumbColor: Theme.of(context).colorScheme.primary,
            ),
          ],
        );
      },
    );
  }

  Widget _buildDebugSection() {
    final colors = context.colors;
    return Selector<PreferencesProvider, (bool, bool, bool)>(
      selector: (context, prefs) => (
        prefs.debugModeEnabled,
        prefs.autoRegisterLocalCartridges,
        prefs.bypassCartridgeMinVersion,
      ),
      builder: (context, state, child) {
        final (
          debugModeEnabled,
          autoRegisterLocalCartridges,
          bypassCartridgeMinVersion,
        ) = state;
        if (_isDesktop && !debugModeEnabled) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Text(
              'DEVELOPER',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: colors.textMuted,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  _buildToggleSetting(
                    'Debug Mode',
                    'Enables debug features, such as the menu on the titlebar.\nA certain code is required to enable this feature.',
                    debugModeEnabled,
                    (value) {
                      context.read<PreferencesProvider>().setDebugModeEnabled(
                        value,
                      );
                    },
                  ),
                  if ((!_isDesktop && debugModeEnabled) || _isDesktop) ...[
                    Divider(color: colors.borderSubtle, height: 24),
                    _buildToggleSetting(
                      'Enable automatic cartridge registration',
                      'Registers all cartridges found from the local repo. When disabled, they are only shown as available for install.',
                      autoRegisterLocalCartridges,
                      (value) {
                        context
                            .read<PreferencesProvider>()
                            .setAutoRegisterLocalCartridges(value);
                      },
                    ),
                    Divider(color: colors.borderSubtle, height: 24),
                    _buildToggleSetting(
                      'Bypass Cartridge minimum version',
                      'Allows loading and installing cartridges that require a newer wisp version.',
                      bypassCartridgeMinVersion,
                      (value) {
                        context
                            .read<PreferencesProvider>()
                            .setBypassCartridgeMinVersion(value);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCreditsSection() {
    // ignore: no_leading_underscores_for_local_identifiers
    Future<void> _launchUrl(String url) async {
      if (await canLaunchUrl(Uri.parse(url))) {
        await launchUrl(Uri.parse(url));
      } else {
        logger.e("[Settings/Update]: Could not launch $url");
      }
    }

    final colors = context.colors;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: Row(
              spacing: 16,
              children: [
                GenericIconButton(
                  padding: EdgeInsets.zero,
                  icon: Image.asset(
                    WispIcons.logo,
                    width: _isDesktop ? 96 : 32,
                    height: _isDesktop ? 96 : 32,
                    filterQuality: FilterQuality.high,
                  ),
                  onPressed: () {
                    _launchUrl(WispInfo.github);
                  },
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'wisp',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'made with <3 by wizeshi',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          UpdateWidget(),
        ],
      ),
    );
  }
}

class _DeferredSettingsSlider extends StatefulWidget {
  final String label;
  final String? subtitle;
  final String valueLabel;
  final String Function(double)? valueLabelBuilder;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChangeEnd;

  const _DeferredSettingsSlider({
    required this.label,
    this.subtitle,
    required this.valueLabel,
    this.valueLabelBuilder,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChangeEnd,
  });

  @override
  State<_DeferredSettingsSlider> createState() =>
      _DeferredSettingsSliderState();
}

class _DeferredSettingsSliderState extends State<_DeferredSettingsSlider> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant _DeferredSettingsSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _dragValue != null) {
      _dragValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final effectiveValue = (_dragValue ?? widget.value)
        .clamp(widget.min, widget.max)
        .toDouble();
    final effectiveLabel = _dragValue != null && widget.valueLabelBuilder != null
        ? widget.valueLabelBuilder!(effectiveValue)
        : widget.valueLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.label,
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                  if (widget.subtitle != null)
                    Text(
                      widget.subtitle!,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              effectiveLabel,
              style: TextStyle(
                color: primary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        SizedBox(height: widget.subtitle != null ? 0 : 8),
        GenericSlider(
          value: effectiveValue,
          min: widget.min,
          max: widget.max,
          divisions: widget.divisions,
          onChanged: (value) {
            setState(() => _dragValue = value);
          },
          onChangeEnd: (value) {
            setState(() => _dragValue = null);
            widget.onChangeEnd(value);
          },
          activeTrackColor: primary,
          inactiveTrackColor: colors.trackInactive,
          thumbColor: primary,
          overlayColor: primary.withValues(alpha: 0.2),
          trackHeight: 4,
        ),
      ],
    );
  }
}

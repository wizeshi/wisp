// Copyright © 2026 wizeshi

import 'dart:io' show Directory, Platform, Process;

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/inputs/owned_text_controller_builder.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp_assets/wisp_assets.dart';

/// Defensively watches a provider of type [T], returning `null` if absent.
T? maybeWatchProvider<T>(BuildContext context) {
  try {
    return context.watch<T>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Defensively reads a provider of type [T], returning `null` if absent.
T? maybeReadProvider<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Extracts the first `major.minor.patch` triple from a version string.
List<int>? _extractVersionTriple(String input) {
  final match = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(input);
  if (match == null) return null;
  return [
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  ];
}

/// Returns whether [input] carries a pre-release label (e.g. `pre-`, `-beta`).
bool _isPrereleaseVersion(String input) {
  return RegExp(
    r'(^|[-_\s])(pre|alpha|beta|rc)([-_.\d\s]|$)',
    caseSensitive: false,
  ).hasMatch(input);
}

/// Compares [currentVersion] against [latestVersion].
///
/// Returns `true` if up to date, `false` if an update is available, or `null`
/// if either version string does not contain a `major.minor.patch` triple.
bool? isAppVersionUpToDate({
  required String currentVersion,
  required String latestVersion,
}) {
  final latestParts = _extractVersionTriple(latestVersion);
  final currentParts = _extractVersionTriple(currentVersion);
  if (latestParts == null || currentParts == null) {
    return null;
  }

  for (var i = 0; i < 3; i++) {
    if (latestParts[i] > currentParts[i]) return false;
    if (latestParts[i] < currentParts[i]) return true;
  }

  if (_isPrereleaseVersion(currentVersion) &&
      !_isPrereleaseVersion(latestVersion)) {
    return false;
  }

  return true;
}

/// Strips letters and dashes from a version tag (e.g. `pre-1.2.3` -> `1.2.3`).
String cleanVersionString(String input) {
  return input.replaceAll(RegExp(r'[A-Za-z-]'), '');
}

/// Checks GitHub releases to determine whether the running build is up to date.
///
/// Returns `true` if up to date, `false` if an update is available, or `null`
/// if the check could not complete.
Future<bool?> fetchIsAppUpToDate() async {
  final response = await http
      .get(
        Uri.parse(
          'https://api.github.com/repos/${WispInfo.author}/wisp/releases/latest',
        ),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'wisp',
        },
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) {
    logger.e(
      '[Settings/About]: Failed to fetch latest release info. Status code: ${response.statusCode}',
    );
    return null;
  }

  final decoded = await JsonUtils.decode(response.body);
  if (decoded is! Map) return null;
  final tagName = (decoded['tag_name'] as String?)?.trim();
  final releaseName = (decoded['name'] as String?)?.trim();
  final latestRaw = (tagName != null && tagName.isNotEmpty)
      ? tagName
      : releaseName;
  if (latestRaw == null || latestRaw.isEmpty) return null;

  return isAppVersionUpToDate(
    currentVersion: WispInfo.version,
    latestVersion: latestRaw,
  );
}

/// Opens an external HTTP(S) URL from Settings.
Future<void> launchExternalSettingsUrl(String url) async {
  final uri = Uri.parse(url);
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      logger.e('[Settings]: Could not launch $url');
    }
  } catch (e) {
    logger.e('[Settings]: Failed to launch $url: $e');
  }
}

/// Signs in to a JS auth cartridge and displays feedback alerts.
Future<void> handleAuthSourceLogin(
  BuildContext context,
  JsAuthSource auth,
) async {
  try {
    await auth.login();
    if (!context.mounted) return;
    if (auth.isAuthenticated) {
      context.showSuccessAlert(
        context.l10n.settingsAuthSuccess(auth.displayName),
      );
    }
  } catch (e) {
    if (!context.mounted) return;
    context.showErrorAlert(context.l10n.onboardingLoginFailed('$e'));
  }
}

/// Signs out from a JS auth cartridge and displays feedback alerts.
Future<void> handleAuthSourceLogout(
  BuildContext context,
  JsAuthSource auth,
) async {
  try {
    await auth.logout();
    if (!context.mounted) return;
    context.showSuccessAlert(context.l10n.settingsLoggedOut);
  } catch (e) {
    if (!context.mounted) return;
    context.showErrorAlert(context.l10n.onboardingLogoutFailed('$e'));
  }
}

/// Opens the desktop YouTube Music login dialog (Webview or Cookie import).
Future<void> showDesktopYouTubeLoginDialog(
  BuildContext context,
  YouTubeMetadataCartridge yt,
) async {
  final option = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final colors = ctx.colors;
      return AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: Text(
          ctx.l10n.settingsYtLoginTitle,
          style: TextStyle(color: colors.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ctx.l10n.settingsYtLoginChoose,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            GenericButton.filledIcon(
              onPressed: () => Navigator.pop(ctx, 'webview'),
              icon: const Icon(Icons.public_rounded, size: 18),
              label: Text(ctx.l10n.settingsYtSignInWebview),
            ),
            const SizedBox(height: 10),
            GenericButton.outlinedIcon(
              onPressed: () => Navigator.pop(ctx, 'cookies'),
              icon: const Icon(Icons.cookie_outlined, size: 18),
              label: Text(ctx.l10n.settingsYtImportCookiesBtn),
            ),
          ],
        ),
        actions: [
          GenericTextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: Text(
              ctx.l10n.commonCancel,
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
        ],
      );
    },
  );

  if (!context.mounted || option == null) return;

  if (option == 'webview') {
    try {
      await yt.login(context);
      if (context.mounted && yt.isAuthenticated) {
        context.showSuccessAlert(context.l10n.settingsYtConnected);
      }
    } catch (e) {
      if (context.mounted) {
        context.showErrorAlert(context.l10n.settingsYtLoginFailed('$e'));
      }
    }
    return;
  }

  if (option == 'cookies') {
    final rawCookies = await showDialog<String>(
      context: context,
      builder: (ctx) => OwnedTextControllerBuilder(
        builder: (ctx, controller) {
          final colors = ctx.colors;
          return AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              ctx.l10n.settingsYtImportCookiesTitle,
              style: TextStyle(color: colors.textPrimary),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ctx.l10n.settingsYtImportCookiesPrompt,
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
                  ctx.l10n.commonCancel,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
              GenericElevatedButton(
                onPressed: () => Navigator.pop(ctx, controller.text),
                child: Text(ctx.l10n.commonSave),
              ),
            ],
          );
        },
      ),
    );

    if (!context.mounted || rawCookies == null) return;

    final cookies = YouTubeMetadataCartridge.parseCookieString(rawCookies);
    if (cookies.isEmpty) {
      context.showWarningAlert(context.l10n.settingsYtNoValidCookies);
      return;
    }
    final success = await yt.setCookies(cookies);
    if (!context.mounted) return;
    if (success) {
      context.showSuccessAlert(context.l10n.settingsYtConnected);
    } else {
      context.showErrorAlert(context.l10n.settingsYtInvalidCookies);
    }
  }
}

/// Disconnects YouTube Music and displays feedback alerts.
Future<void> handleYouTubeLogout(
  BuildContext context,
  YouTubeMetadataCartridge yt,
) async {
  try {
    await yt.logout();
    if (!context.mounted) return;
    context.showSuccessAlert(context.l10n.settingsYtDisconnected);
  } catch (e) {
    if (!context.mounted) return;
    context.showErrorAlert(context.l10n.onboardingLogoutFailed('$e'));
  }
}

/// Confirms and permanently deletes a trashed local playlist.
Future<void> confirmAndDeleteTrashedPlaylist(
  BuildContext context,
  String playlistId,
) async {
  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final dialogColors = ctx.colors;
      return AlertDialog(
        backgroundColor: dialogColors.surfaceElevated,
        title: Text(
          ctx.l10n.settingsDeletePermanently,
          style: TextStyle(color: dialogColors.textPrimary),
        ),
        content: Text(
          ctx.l10n.settingsDeletePermanentBody,
          style: TextStyle(color: dialogColors.textSecondary),
        ),
        actions: [
          GenericTextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              ctx.l10n.commonCancel,
              style: TextStyle(color: dialogColors.textSecondary),
            ),
          ),
          GenericElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            backgroundColor: Colors.red[700],
            foregroundColor: Colors.white,
            child: Text(ctx.l10n.commonDelete),
          ),
        ],
      );
    },
  );

  if (confirm != true || !context.mounted) return;
  await context.read<LocalPlaylistState>().permanentlyDeletePlaylist(
    playlistId,
  );
  if (!context.mounted) return;
  context.showSuccessAlert(context.l10n.menuPlaylistDeleted);
}

/// Opens a dialog to unhide a hidden cartridge playlist by its ID.
Future<void> showRecoverCartridgePlaylistDialog(BuildContext context) async {
  final rawId = await showDialog<String>(
    context: context,
    builder: (ctx) => OwnedTextControllerBuilder(
      builder: (ctx, idController) {
        final dialogColors = ctx.colors;
        return AlertDialog(
          backgroundColor: dialogColors.surfaceElevated,
          title: Text(
            ctx.l10n.settingsUnhidePlaylistTitle,
            style: TextStyle(color: dialogColors.textPrimary),
          ),
          content: TextField(
            controller: idController,
            style: TextStyle(color: dialogColors.textPrimary),
            decoration: InputDecoration(
              labelText: ctx.l10n.settingsUnhidePlaylistLabel,
              labelStyle: TextStyle(color: dialogColors.textSecondary),
              hintText: ctx.l10n.settingsUnhidePlaylistHint,
              hintStyle: TextStyle(color: dialogColors.textMuted),
            ),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                ctx.l10n.commonCancel,
                style: TextStyle(color: dialogColors.textSecondary),
              ),
            ),
            GenericElevatedButton(
              onPressed: () => Navigator.pop(ctx, idController.text),
              child: Text(ctx.l10n.settingsUnhide),
            ),
          ],
        );
      },
    ),
  );

  if (rawId == null || !context.mounted) return;
  final cartridgeId = rawId.trim();
  if (cartridgeId.isEmpty) {
    context.showWarningAlert(context.l10n.settingsNoIdEntered);
    return;
  }

  await context.read<LocalPlaylistState>().unhideCartridgePlaylist(
    cartridgeId,
  );
  if (!context.mounted) return;
  context.showSuccessAlert(context.l10n.settingsCartridgeIdUnhidden);
}

/// Opens the desktop dialog for choosing which background widgets pause when unfocused.
Future<void> showPausedBackgroundWidgetsDialog(BuildContext context) async {
  final initialWidgets = List<PausedBackgroundWidget>.from(
    context.read<PreferencesProvider>().pausedBackgroundWidgetsEnabled,
  );
  var draftWidgets = List<PausedBackgroundWidget>.from(initialWidgets);
  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final dialogColors = dialogContext.colors;
      final onPrimary = Theme.of(dialogContext).colorScheme.onPrimary;
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return AlertDialog(
            backgroundColor: dialogColors.surfaceElevated,
            title: Text(
              dialogContext.l10n.settingsPausedWidgetsTitle,
              style: TextStyle(color: dialogColors.textPrimary),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: WispSingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dialogContext.l10n.settingsPausedWidgetsBody,
                      style: TextStyle(color: dialogColors.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    Column(
                      children: PausedBackgroundWidget.values.map((widgetItem) {
                        final isSelected = draftWidgets.contains(widgetItem);
                        return CheckboxListTile(
                          title: Text(
                            widgetItem.localizedDisplayName(dialogContext.l10n),
                            style: TextStyle(color: dialogColors.textPrimary),
                          ),
                          value: isSelected,
                          onChanged: (_) {
                            setDialogState(() {
                              draftWidgets = isSelected
                                  ? draftWidgets
                                        .where((w) => w != widgetItem)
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
                  dialogContext.l10n.commonCancel,
                  style: TextStyle(color: dialogColors.textSecondary),
                ),
              ),
              GenericFilledButton(
                onPressed: () {
                  dialogContext
                      .read<PreferencesProvider>()
                      .setPausedBackgroundWidgetsEnabled(draftWidgets);
                  Navigator.of(dialogContext).pop();
                },
                child: Text(
                  dialogContext.l10n.commonSave,
                  style: TextStyle(color: onPrimary),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Opens the audio cache directory in the native desktop file manager.
Future<void> openDesktopAudioCacheFolder(BuildContext context) async {
  if (!isDesktopPlatform) return;

  try {
    await AudioCacheManager.instance.initialize();
    final cacheDir = AudioStorageService.instance.cacheDirectory ??
        Directory('${(await getApplicationCacheDirectory()).path}/audio_cache');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }

    if (Platform.isWindows) {
      final normalizedPath = cacheDir.absolute.path.replaceAll('/', '\\');
      await Process.start('explorer.exe', [normalizedPath]);
    } else if (Platform.isMacOS) {
      await Process.start('open', [cacheDir.path]);
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [cacheDir.path]);
    }
  } catch (e) {
    if (context.mounted) {
      context.showErrorAlert(context.l10n.settingsOpenCacheFolderError('$e'));
    }
  }
}

/// Discrete audio storage cap stops (in MiB), from 100 MB up to 12 GB.
const List<int> kStorageCapStopsMB = [
  100,
  250,
  500,
  750,
  1024,
  1536,
  2048,
  3072,
  4096,
  5120,
  6144,
  7168,
  8192,
  9216,
  10240,
  11264,
  12288,
];

/// Returns the index in [kStorageCapStopsMB] closest to [mb].
int storageCapStopIndexForMB(int mb) {
  var bestIndex = 0;
  var bestDistance = (kStorageCapStopsMB[0] - mb).abs();
  for (var i = 1; i < kStorageCapStopsMB.length; i++) {
    final distance = (kStorageCapStopsMB[i] - mb).abs();
    if (distance < bestDistance) {
      bestDistance = distance;
      bestIndex = i;
    }
  }
  return bestIndex;
}

/// Returns the storage cap (in MiB) corresponding to a discrete [sliderIndex].
int storageCapMBForStopIndex(double sliderIndex) {
  final idx = sliderIndex.round().clamp(0, kStorageCapStopsMB.length - 1);
  return kStorageCapStopsMB[idx];
}

/// Formats a storage cap value given in MiB as either `X MB`, `X GB`, or `X.Y GB`.
String formatStorageCapMB(int mb) {
  if (mb >= 1024) {
    if (mb % 1024 == 0) {
      return '${mb ~/ 1024} GB';
    }
    return '${(mb / 1024).toStringAsFixed(1)} GB';
  }
  return '$mb MB';
}

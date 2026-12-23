// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/inputs/owned_text_controller_builder.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

class SettingsContent extends StatefulWidget {
  final String? initialSection;
  final Widget Function(BuildContext, JsAuthSource, String, IconData, Color)
  buildCartridgeCard;
  final Widget Function(BuildContext)? buildYouTubeCard;
  final Widget Function(BuildContext) buildCacheSettingsCard;
  final Widget Function() buildStylePreferenceRow;
  final Widget Function() buildThemePreferenceRow;
  final Widget Function()? buildUiScalePreferenceRow;
  final Widget Function() buildAudioPreferenceRow;
  final Widget Function() buildHandoffPreferenceRow;
  final Widget Function(BuildContext)? buildSocialSection;
  final Widget Function() buildAnimatedCanvasRow;
  final Widget Function() buildAllowWritingRow;
  final Widget Function() buildCreditsSection;
  final Widget Function() buildDebugSection;
  final Widget Function(BuildContext) buildPausedBackgroundWidgetsRow;
  final void Function(String)? showSnackBar;

  const SettingsContent({
    super.key,
    this.initialSection,
    required this.buildCartridgeCard,
    this.buildYouTubeCard,
    required this.buildCacheSettingsCard,
    required this.buildStylePreferenceRow,
    required this.buildThemePreferenceRow,
    this.buildUiScalePreferenceRow,
    required this.buildAudioPreferenceRow,
    required this.buildHandoffPreferenceRow,
    this.buildSocialSection,
    required this.buildAnimatedCanvasRow,
    required this.buildPausedBackgroundWidgetsRow,
    required this.buildAllowWritingRow,
    required this.buildCreditsSection,
    required this.buildDebugSection,
    this.showSnackBar,
  });

  @override
  State<SettingsContent> createState() => _SettingsContentState();
}

class _SettingsContentState extends State<SettingsContent> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _sectionKeys = {
    'accounts': GlobalKey(),
    'appearance': GlobalKey(),
    'playback': GlobalKey(),
    'connections': GlobalKey(),
    'storage': GlobalKey(),
    'developer': GlobalKey(),
    'about': GlobalKey(),
  };

  static const Map<String, String> _sectionAliases = {
    'preferences': 'appearance',
    'audio': 'playback',
    'handoff': 'connections',
    'social': 'connections',
    'cache': 'storage',
    'trash': 'storage',
    'debug': 'developer',
    'credits': 'about',
  };

  @override
  void initState() {
    super.initState();
    _scheduleScrollToSection(widget.initialSection);
  }

  @override
  void didUpdateWidget(covariant SettingsContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSection != oldWidget.initialSection) {
      _scheduleScrollToSection(widget.initialSection);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleScrollToSection(String? section) {
    final normalized = section?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return;
    final resolved = _sectionAliases[normalized] ?? normalized;
    if (!_sectionKeys.containsKey(resolved)) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _sectionKeys[resolved]?.currentContext;
      if (targetContext == null) return;
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        alignment: 0.05,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ListenableBuilder(
      listenable: AuthSourceManager.instance,
      builder: (context, _) {
        context.select<PreferencesProvider, String>(
          (prefs) => AuthSourceManager.instance.sources.values
              .map(
                (auth) =>
                    '${auth.id}:${prefs.isCartridgeEnabled(auth.id, type: 'auth')}',
              )
              .join(','),
        );
        final prefs = context.read<PreferencesProvider>();
        final authSources = AuthSourceManager.instance.sources.values.where((auth) {
          return prefs.isCartridgeEnabled(auth.id, type: 'auth');
        }).toList();

        final cartridgeCards = authSources
            .map(
              (auth) => widget.buildCartridgeCard(
                context,
                auth,
                auth.displayName,
                Icons.library_music,
                Theme.of(context).colorScheme.primary,
              ),
            )
            .expand((w) => [w, const SizedBox(height: 16)])
            .toList();

        return WispSingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'ACCOUNTS',
                key: _sectionKeys['accounts'],
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: colors.textMuted,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              if (widget.buildYouTubeCard != null) ...[
                widget.buildYouTubeCard!(context),
                const SizedBox(height: 16),
              ],
              ...cartridgeCards,
              _buildMarketplaceRow(context),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: widget.buildAllowWritingRow(),
              ),
              const SizedBox(height: 16),
              Text(
                'APPEARANCE',
                key: _sectionKeys['appearance'],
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
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    widget.buildStylePreferenceRow(),
                    const SizedBox(height: 12),
                    widget.buildThemePreferenceRow(),
                    if (!isMobilePlatform &&
                        widget.buildUiScalePreferenceRow != null) ...[
                      const SizedBox(height: 12),
                      widget.buildUiScalePreferenceRow!(),
                    ],
                    const SizedBox(height: 12),
                    widget.buildAnimatedCanvasRow(),
                    if (!isMobilePlatform) ...[
                      const SizedBox(height: 12),
                      widget.buildPausedBackgroundWidgetsRow(context),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'PLAYBACK',
                key: _sectionKeys['playback'],
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: colors.textMuted,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              widget.buildAudioPreferenceRow(),
              const SizedBox(height: 16),
              Text(
                'CONNECTIONS',
                key: _sectionKeys['connections'],
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: colors.textMuted,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              widget.buildHandoffPreferenceRow(),
              if (widget.buildSocialSection != null) ...[
                const SizedBox(height: 16),
                widget.buildSocialSection!(context),
              ],
              const SizedBox(height: 16),
              Text(
                'STORAGE & DOWNLOADS',
                key: _sectionKeys['storage'],
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: colors.textMuted,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              widget.buildCacheSettingsCard(context),
              const SizedBox(height: 12),
        Consumer<LocalPlaylistState>(
          builder: (context, trashState, child) {
            final trashed = trashState.trashedPlaylists;
            if (trashed.isEmpty) {
              return Container(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No trashed playlists',
                  style: TextStyle(color: colors.textMuted),
                ),
              );
            }
            return Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                children: trashed.map((p) {
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      p.title,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                    subtitle: Text(
                      p.authorName,
                      style: TextStyle(color: colors.textMuted, fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GenericIconButton(
                          tooltip: 'Restore',
                          icon: Icon(
                            Icons.restore_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          onPressed: () async {
                            await context
                                .read<LocalPlaylistState>()
                                .restorePlaylist(p.id);
                            if (!context.mounted) return;
                            context.showSuccessAlert('Playlist restored');
                            widget.showSnackBar?.call('Playlist restored');
                          },
                        ),
                        GenericIconButton(
                          tooltip: 'Delete permanently',
                          icon: Icon(
                            Icons.delete_outline,
                            color: Colors.red[400],
                          ),
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) {
                                final dialogColors = ctx.colors;
                                return AlertDialog(
                                  backgroundColor: dialogColors.surfaceElevated,
                                  title: Text(
                                    'Delete permanently',
                                    style: TextStyle(
                                      color: dialogColors.textPrimary,
                                    ),
                                  ),
                                  content: Text(
                                    'This will permanently delete the playlist and its thumbnail. '
                                    'This cannot be undone.',
                                    style: TextStyle(
                                      color: dialogColors.textSecondary,
                                    ),
                                  ),
                                  actions: [
                                    GenericTextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: Text(
                                        'Cancel',
                                        style: TextStyle(
                                          color: dialogColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                    GenericElevatedButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      backgroundColor: Colors.red[700],
                                      foregroundColor: Colors.white,
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                );
                              },
                            );
                            if (confirm == true) {
                              if (!context.mounted) return;
                              await context
                                  .read<LocalPlaylistState>()
                                  .permanentlyDeletePlaylist(p.id);
                              if (!context.mounted) return;
                              context.showSuccessAlert('Playlist deleted');
                              widget.showSnackBar?.call('Playlist deleted');
                            }
                          },
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            );
          },
        ),
        KeyedSubtree(
          key: _sectionKeys['developer'],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.buildDebugSection(),
              Selector<PreferencesProvider, bool>(
                selector: (_, p) => p.debugModeEnabled,
                builder: (context, debugModeEnabled, _) {
                  if (isDesktopPlatform && !debugModeEnabled) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Recover a cartridge playlist by ID',
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  'If you accidentally hid (not deleted) a playlist, and you know its cartridge ID, you can unhide it here. This is intended for advanced users.',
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
                            onPressed: () async {
                              final String? rawId = await showDialog<String>(
                                context: context,
                                builder: (ctx) => OwnedTextControllerBuilder(
                                  builder: (ctx, idController) {
                                    final dialogColors = ctx.colors;
                                    return AlertDialog(
                                      backgroundColor:
                                          dialogColors.surfaceElevated,
                                      title: Text(
                                        'Unhide Cartridge Playlist',
                                        style: TextStyle(
                                          color: dialogColors.textPrimary,
                                        ),
                                      ),
                                      content: TextField(
                                        controller: idController,
                                        style: TextStyle(
                                          color: dialogColors.textPrimary,
                                        ),
                                        decoration: InputDecoration(
                                          labelText: 'Cartridge playlist ID',
                                          labelStyle: TextStyle(
                                            color: dialogColors.textSecondary,
                                          ),
                                          hintText:
                                              'e.g. spotify:playlist:... or playlist ID',
                                        ),
                                      ),
                                      actions: [
                                        GenericTextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: Text(
                                            'Cancel',
                                            style: TextStyle(
                                              color:
                                                  dialogColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                        GenericElevatedButton(
                                          onPressed: () => Navigator.pop(
                                            ctx,
                                            idController.text,
                                          ),
                                          child: const Text('Unhide'),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              );
                              if (rawId != null) {
                                if (!context.mounted) return;
                                final cartridgeId = rawId.trim();
                                if (cartridgeId.isEmpty) {
                                  context.showWarningAlert('No ID entered');
                                  widget.showSnackBar?.call('No ID entered');
                                  return;
                                }
                                if (!context.mounted) return;
                                await context
                                    .read<LocalPlaylistState>()
                                    .unhideCartridgePlaylist(cartridgeId);
                                if (!context.mounted) return;
                                const msg =
                                    'Cartridge ID unhidden - open cartridge playlist to restore';
                                context.showSuccessAlert(msg);
                                widget.showSnackBar?.call(msg);
                              }
                            },
                            child: const Text('Unhide'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        Text(
          'ABOUT',
          key: _sectionKeys['about'],
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: colors.textMuted,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 16),

        widget.buildCreditsSection(),
      ],
    ),
  );
      },
    );
  }

  Widget _buildMarketplaceRow(BuildContext context) {
    final colors = context.colors;
    return ValueListenableBuilder<int>(
      valueListenable: CartridgesRepositoryService.instance.updatesAvailableCount,
      builder: (context, updateCount, child) {
        final hasUpdates = updateCount > 0;
        final primaryColor = Theme.of(context).colorScheme.primary;
        final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8),
            border: hasUpdates
                ? Border.all(
                    color: amberAccent.withValues(alpha: 0.5),
                    width: 1.2,
                  )
                : null,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: (hasUpdates ? amberAccent : primaryColor)
                          .withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      hasUpdates
                          ? Icons.system_update_alt
                          : Icons.storefront_outlined,
                      color: hasUpdates ? amberAccent : primaryColor,
                      size: 22,
                    ),
                  ),
                  if (hasUpdates)
                    Positioned(
                      top: -3,
                      right: -3,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: amberAccent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.surface,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Marketplace',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (hasUpdates) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: amberAccent.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: amberAccent.withValues(alpha: 0.6),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.arrow_upward,
                                  size: 10,
                                  color: amberAccent,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '$updateCount ${updateCount == 1 ? "update" : "updates"} available',
                                  style: TextStyle(
                                    color: amberAccent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hasUpdates
                          ? 'New version available for installed cartridges'
                          : 'Browse, install, and update modular metadata, audio & lyrics cartridges',
                      style: TextStyle(
                        color: hasUpdates
                            ? (colors.isDark ? Colors.amber[200] : Colors.amber[900])
                            : colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GenericButton.tonalIcon(
                onPressed: () =>
                    AppNavigation.instance.openMarketplace(),
                icon: Icon(
                  hasUpdates ? Icons.system_update_alt : Icons.arrow_forward,
                  size: 16,
                ),
                label: Text(hasUpdates ? 'Updates ($updateCount)' : 'Browse'),
                backgroundColor: (hasUpdates ? amberAccent : primaryColor)
                    .withValues(alpha: 0.2),
                foregroundColor: hasUpdates ? amberAccent : primaryColor,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}


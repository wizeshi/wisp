// Copyright © 2026 wizeshi

import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/shared/widgets/rows/album_row.dart';
import 'package:wisp/shared/widgets/rows/artist_row.dart';
import 'package:wisp/shared/widgets/rows/show_row.dart';
import 'package:wisp/shared/widgets/rows/folder_row.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/rows/playlist_row.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_item_builder.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/library/state/sidebar_hidden_store.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'mobile/spotify.dart';
import 'mobile/original.dart';
import 'mobile/apple_music.dart';

class WispNavigation extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final double expandedWidth;
  final double collapsedWidth;
  final VoidCallback? onToggleExpanded;

  const WispNavigation({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.expandedWidth = 240,
    this.collapsedWidth = 88,
    this.onToggleExpanded,
  });

  @override
  State<WispNavigation> createState() => _WispNavigationState();
}

class _WispNavigationState extends State<WispNavigation> {
  bool _isCollapsed = false;
  final ValueNotifier<bool> _hoveringHeaderNotifier = ValueNotifier<bool>(false);
  bool _layoutCollapsed = false;
  LibraryState? _observedLibraryState;
  LibraryFolderState? _observedFolderState;
  LocalPlaylistState? _observedLocalPlaylistState;
  List<LibraryDisplayEntry>? _cachedLibraryItems;
  LibraryView? _cachedLibraryView;
  double _sidebarHorizontalAccum = 0.0;
  DateTime? _lastSidebarSwitchAt;

  void _cycleLibraryCartridge(
    LibraryState libraryState,
    List<MetadataCartridge> cartridges,
    int delta,
  ) {
    if (cartridges.length <= 1) return;
    final now = DateTime.now();
    if (_lastSidebarSwitchAt != null &&
        now.difference(_lastSidebarSwitchAt!) <
            const Duration(milliseconds: 250)) {
      return;
    }
    _lastSidebarSwitchAt = now;
    _sidebarHorizontalAccum = 0.0;
    final currentId = libraryState.selectedCartridgeId;
    final currentIndex = cartridges.indexWhere(
      (c) => c.cartridgeId.toLowerCase() == currentId,
    );
    final baseIndex = currentIndex >= 0 ? currentIndex : 0;
    final nextIndex =
        (baseIndex + delta + cartridges.length) % cartridges.length;
    unawaited(
      libraryState.setSelectedCartridge(
        cartridges[nextIndex].cartridgeId.toLowerCase(),
      ),
    );
  }

  void _handleSidebarPointerSignal(
    PointerSignalEvent event,
    LibraryState libraryState,
    List<MetadataCartridge> cartridges,
  ) {
    if (cartridges.length <= 1 || event is! PointerScrollEvent) return;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final double delta;
    if (event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs() &&
        event.scrollDelta.dx.abs() > 0) {
      delta = event.scrollDelta.dx;
    } else if (isShift && event.scrollDelta.dy.abs() > 0) {
      delta = event.scrollDelta.dy;
    } else {
      return;
    }
    _sidebarHorizontalAccum += delta;
    if (_sidebarHorizontalAccum.abs() >= 48.0) {
      _cycleLibraryCartridge(
        libraryState,
        cartridges,
        _sidebarHorizontalAccum > 0 ? 1 : -1,
      );
    }
  }

  void _handleSidebarPanZoomUpdate(
    PointerPanZoomUpdateEvent event,
    LibraryState libraryState,
    List<MetadataCartridge> cartridges,
  ) {
    if (cartridges.length <= 1) return;
    if (event.localPanDelta.dx.abs() <= event.localPanDelta.dy.abs()) return;
    _sidebarHorizontalAccum -= event.localPanDelta.dx;
    if (_sidebarHorizontalAccum.abs() >= 60.0) {
      _cycleLibraryCartridge(
        libraryState,
        cartridges,
        _sidebarHorizontalAccum > 0 ? 1 : -1,
      );
    }
  }

  Widget _buildSidebarCartridgeIndicator(
    LibraryState libraryState,
    List<MetadataCartridge> cartridges,
  ) {
    if (cartridges.length <= 1) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final activeId = libraryState.selectedCartridgeId;
    final activeCartridge = cartridges.firstWhere(
      (c) => c.cartridgeId.toLowerCase() == activeId,
      orElse: () => cartridges.first,
    );

    if (_layoutCollapsed) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Tooltip(
          message: activeCartridge.displayName,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _cycleLibraryCartridge(libraryState, cartridges, 1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < cartridges.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Container(
                      width: cartridges[i].cartridgeId.toLowerCase() == activeId
                          ? 12
                          : 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color:
                            cartridges[i].cartridgeId.toLowerCase() == activeId
                            ? primary
                            : colors.textMuted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => _cycleLibraryCartridge(libraryState, cartridges, 1),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CartridgeIcon(
                cartridgeId: activeCartridge.cartridgeId.toLowerCase(),
                type: 'metadata',
                size: 13,
                fallbackIcon: Icons.music_note,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  activeCartridge.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              for (var i = 0; i < cartridges.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Container(
                  width: cartridges[i].cartridgeId.toLowerCase() == activeId
                      ? 10
                      : 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cartridges[i].cartridgeId.toLowerCase() == activeId
                        ? primary
                        : colors.textMuted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      final library = context.read<LibraryState>();
      if (!identical(_observedLibraryState, library)) {
        _observedLibraryState?.removeListener(_invalidateLibraryCache);
        _observedLibraryState = library;
        _observedLibraryState?.addListener(_invalidateLibraryCache);
        _cachedLibraryItems = null;
      }
    } catch (_) {}
    try {
      final folders = context.read<LibraryFolderState>();
      if (!identical(_observedFolderState, folders)) {
        _observedFolderState?.removeListener(_invalidateLibraryCache);
        _observedFolderState = folders;
        _observedFolderState?.addListener(_invalidateLibraryCache);
        _cachedLibraryItems = null;
      }
    } catch (_) {}
    try {
      final localPlaylists = context.read<LocalPlaylistState>();
      if (!identical(_observedLocalPlaylistState, localPlaylists)) {
        _observedLocalPlaylistState?.removeListener(_invalidateLibraryCache);
        _observedLocalPlaylistState = localPlaylists;
        _observedLocalPlaylistState?.addListener(_invalidateLibraryCache);
        _cachedLibraryItems = null;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _observedLibraryState?.removeListener(_invalidateLibraryCache);
    _observedFolderState?.removeListener(_invalidateLibraryCache);
    _observedLocalPlaylistState?.removeListener(_invalidateLibraryCache);
    _hoveringHeaderNotifier.dispose();
    super.dispose();
  }

  void _invalidateLibraryCache() {
    _cachedLibraryItems = null;
  }

  List<LibraryDisplayEntry> _getMemoizedLibraryItems(
    LibraryState library,
    LibraryFolderState folderState,
    LocalPlaylistState? localPlaylistState,
    LibraryView view,
  ) {
    if (_cachedLibraryItems != null && _cachedLibraryView == view) {
      return _cachedLibraryItems!;
    }
    _cachedLibraryView = view;
    _cachedLibraryItems = buildLibraryDisplayEntries(
      library: library,
      folderState: folderState,
      localPlaylistState: localPlaylistState,
      view: view,
    );
    return _cachedLibraryItems!;
  }

  bool _isDesktop() {
    return isDesktopPlatform;
  }

  LocalPlaylistState? _maybeWatchLocalPlaylists(BuildContext context) {
    try {
      return context.watch<LocalPlaylistState>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _isDesktop() ? _buildDesktopSidebar() : _buildMobileBottomNav();
  }

  Widget _buildDesktopSidebar() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: _isCollapsed ? widget.collapsedWidth : widget.expandedWidth,
      clipBehavior: Clip.hardEdge,
      color: context.colors.sidebar,
      onEnd: () {
        if (_layoutCollapsed != _isCollapsed) {
          setState(() => _layoutCollapsed = _isCollapsed);
        }
      },
      child: ListenableBuilder(
        listenable: SidebarHiddenStore.instance,
        builder: (context, _) {
          final libraryState = context.watch<LibraryState>();
          final folderState = context.watch<LibraryFolderState>();
          final localPlaylistState = _maybeWatchLocalPlaylists(context);
          final libraryCartridges = context
              .select<MetadataManager, List<MetadataCartridge>>(
                (m) =>
                    m.getCartridgesWithCapability(MetadataCapability.library),
              );
          final hiddenStore = SidebarHiddenStore.instance;
          final rawLibraryItems = _getMemoizedLibraryItems(
            libraryState,
            folderState,
            localPlaylistState,
            LibraryView.all,
          );
          final libraryItems = rawLibraryItems.where((entry) {
            final item = entry.item;
            if (item is PlaylistFolder) {
              return !hiddenStore.isHidden(type: 'folder', id: item.id);
            }
            if (item is GenericPlaylist) {
              return !hiddenStore.isHidden(type: 'playlist', id: item.id);
            }
            return true;
          }).toList(growable: false);
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerSignal: (event) => _handleSidebarPointerSignal(
              event,
              libraryState,
              libraryCartridges,
            ),
            onPointerPanZoomUpdate: (event) => _handleSidebarPanZoomUpdate(
              event,
              libraryState,
              libraryCartridges,
            ),
            onPointerPanZoomEnd: (_) => _sidebarHorizontalAccum = 0.0,
            child: Column(
              crossAxisAlignment: _layoutCollapsed
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                // Library view selector
                Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                  child: Column(
                    crossAxisAlignment: _layoutCollapsed
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: [
                      _layoutCollapsed
                          ? _buildCollapsedViewSelector()
                          : _buildExpandedViewSelector(libraryState),
                      _buildSidebarCartridgeIndicator(
                        libraryState,
                        libraryCartridges,
                      ),
                    ],
                  ),
                ),

                if (libraryState.isRefreshing && libraryItems.isNotEmpty)
                  const RepaintBoundary(
                    child: SizedBox(
                      height: 2,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  ),

                // Library items list
                Expanded(
                  child: WispListView.builder(
                  itemCount: libraryItems.length,
                  itemBuilder: (context, index) {
                    final entry = libraryItems[index];
                    return _buildLibraryItem(
                      entry,
                      isCollapsed: _layoutCollapsed,
                      folderState: folderState,
                    );
                  },
                ),
              ),
            ],
            ),
          );
        },
      ),
    );
  }

  void _showCreateMenu(BuildContext buttonContext) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final box = buttonContext.findRenderObject() as RenderBox;
    final position = overlay.globalToLocal(box.localToGlobal(Offset.zero));

    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      useRootNavigator: true,
      builder: (dialogContext) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(dialogContext).pop(),
          child: Stack(
            children: [
              Positioned(
                left: position.dx,
                top: position.dy + box.size.height,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {},
                  child: Material(
                    color: dialogContext.colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    elevation: 6,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 220,
                        maxWidth: 280,
                      ),
                      child: IntrinsicWidth(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildCreateMenuItem(
                                dialogContext,
                                icon: Icons.create_new_folder_outlined,
                                label: dialogContext.l10n.modalCreateFolder,
                                onTap: () =>
                                    PlaylistFolderModals.showCreateFolderDialog(
                                      context,
                                    ),
                              ),
                              _buildCreateMenuItem(
                                dialogContext,
                                icon: Icons.playlist_add,
                                label: dialogContext.l10n.modalCreatePlaylist,
                                onTap: () {
                                  PlaylistFolderModals.showCreatePlaylistDialog(
                                    context,
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCreateMenuItem(
    BuildContext dialogContext, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final colors = dialogContext.colors;
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: () {
        Navigator.of(dialogContext).pop();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: colors.textSecondary, size: 20),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(color: colors.textPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedViewSelector(LibraryState libraryState) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: MouseRegion(
                onEnter: (_) => _hoveringHeaderNotifier.value = true,
                onExit: (_) => _hoveringHeaderNotifier.value = false,
                child: Row(
                  spacing: 4,
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: _hoveringHeaderNotifier,
                      builder: (context, isHovering, _) => AnimatedContainer(
                        duration: const Duration(milliseconds: 85),
                        curve: Curves.easeOut,
                        width: isHovering ? 24 : 0,
                        child: ClipRect(
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 100),
                            opacity: isHovering ? 1 : 0,
                            alwaysIncludeSemantics: true,
                            child: IgnorePointer(
                              ignoring: !isHovering,
                              child: GenericIconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minHeight: 24,
                                  minWidth: 24,
                                  maxHeight: 24,
                                  maxWidth: 24,
                                ),
                                tooltip: context.l10n.navCollapseSidebar,
                                icon: Icon(
                                  Symbols.left_panel_close,
                                  color: colors.textPrimary,
                                  size: 20,
                                ),
                                onPressed: () {
                                  setState(() => _isCollapsed = !_isCollapsed);
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        context.l10n.navYourLibrary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (SidebarHiddenStore.instance.hasHiddenItems) ...[
              const SizedBox(width: 4),
              SizedBox(
                height: 24,
                width: 24,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  tooltip: context.l10n.menuShowHiddenItems,
                  color: colors.surfaceElevated,
                  onSelected: (key) {
                    if (key == '__unhide_all__') {
                      unawaited(SidebarHiddenStore.instance.unhideAll());
                    } else {
                      unawaited(SidebarHiddenStore.instance.unhide(key));
                    }
                  },
                  itemBuilder: (_) {
                    final entries =
                        SidebarHiddenStore.instance.hiddenItems.entries.toList();
                    return [
                      for (final e in entries)
                        PopupMenuItem<String>(
                          value: e.key,
                          child: Row(
                            children: [
                              Icon(
                                Icons.visibility_outlined,
                                size: 16,
                                color: colors.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  e.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (entries.length > 1) ...[
                        const PopupMenuDivider(),
                        PopupMenuItem<String>(
                          value: '__unhide_all__',
                          child: Text(
                            context.l10n.menuShowAllHidden(entries.length),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ];
                  },
                  icon: Icon(
                    Icons.visibility_off_outlined,
                    color: colors.textMuted,
                    size: 16,
                  ),
                ),
              ),
            ],
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: SizedBox(
                height: 24,
                width: 24,
                child: PopupMenuButton<LibrarySortMode>(
                  padding: EdgeInsets.zero,
                  tooltip: context.l10n.navSort,
                  color: colors.surfaceElevated,
                  onSelected: (mode) {
                    unawaited(libraryState.setSortModeAndReload(mode));
                  },
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.comfortable,
                  ),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: LibrarySortMode.recent,
                      child: Text(
                        context.l10n.navSortRecent,
                        style: TextStyle(color: context.colors.textPrimary),
                      ),
                    ),
                    PopupMenuItem(
                      value: LibrarySortMode.recentlyAdded,
                      child: Text(
                        context.l10n.navSortRecentlyAdded,
                        style: TextStyle(color: context.colors.textPrimary),
                      ),
                    ),
                    PopupMenuItem(
                      value: LibrarySortMode.alphabetical,
                      child: Text(
                        context.l10n.navSortAlphabetical,
                        style: TextStyle(color: context.colors.textPrimary),
                      ),
                    ),
                  ],
                  icon: Icon(Icons.sort, color: colors.textMuted, size: 16),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Builder(
              builder: (buttonContext) {
                return GenericFilledButton.icon(
                  label: Text(
                    context.l10n.commonCreate,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  backgroundColor: colors.inputFill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  icon: Icon(Icons.add, color: colors.textPrimary, size: 15),
                  onPressed: () => _showCreateMenu(buttonContext),
                );
              },
            ),
            if (widget.onToggleExpanded != null) ...[
              const SizedBox(width: 4),
              SizedBox(
                height: 24,
                width: 24,
                child: GenericIconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minHeight: 24,
                    minWidth: 24,
                    maxHeight: 24,
                    maxWidth: 24,
                  ),
                  tooltip: context.l10n.navExpandYourLibrary,
                  icon: Icon(
                    Icons.open_in_full,
                    color: colors.textMuted,
                    size: 16,
                  ),
                  onPressed: widget.onToggleExpanded,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildCollapsedViewSelector() {
    final colors = context.colors;
    return MouseRegion(
      onEnter: (_) => _hoveringHeaderNotifier.value = true,
      onExit: (_) => _hoveringHeaderNotifier.value = false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: _hoveringHeaderNotifier,
            builder: (context, isHovering, _) => isHovering
                ? GenericIconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minHeight: 32,
                      minWidth: 32,
                      maxHeight: 32,
                      maxWidth: 32,
                    ),
                    tooltip: context.l10n.navExpandSidebar,
                    icon: Icon(
                      Symbols.left_panel_open,
                    color: colors.textPrimary,
                    size: 28,
                  ),
                  onPressed: () => setState(() => _isCollapsed = !_isCollapsed),
                )
              : Container(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minHeight: 32,
                    minWidth: 32,
                    maxHeight: 32,
                    maxWidth: 32,
                  ),
                  child: Icon(
                    Symbols.library_music,
                    color: colors.textPrimary,
                    size: 28,
                  ),
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryItem(
    LibraryDisplayEntry entry, {
    required bool isCollapsed,
    required LibraryFolderState folderState,
  }) {
    final resolvedItem = entry.item;

    const basePadding = EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0);
    const folderChildIndent = 8.0;
    final rowPadding = isCollapsed
        ? const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0)
        : (entry.folderId != null
            ? basePadding.add(const EdgeInsets.only(left: folderChildIndent))
            : basePadding);

    const playButtonPosition = GenericRowPlayPosition.cover;

    Widget tile;
    if (resolvedItem is PlaylistFolder) {
      tile = FolderRow(
        folder: resolvedItem,
        padding: rowPadding,
        playPosition: playButtonPosition,
        isCollapsed: isCollapsed,
        fromSidebar: true,
      );
    } else if (resolvedItem is GenericPlaylist) {
      tile = PlaylistRow(
        playlist: resolvedItem,
        padding: rowPadding,
        playPosition: playButtonPosition,
        isCollapsed: isCollapsed,
        fromSidebar: true,
      );
    } else if (resolvedItem is GenericAlbum ||
        resolvedItem is GenericSimpleAlbum) {
      tile = AlbumRow(
        album: resolvedItem,
        padding: rowPadding,
        playPosition: playButtonPosition,
        isCollapsed: isCollapsed,
      );
    } else if (resolvedItem is GenericSimpleArtist ||
        resolvedItem is GenericArtist) {
      tile = ArtistRow(
        artist: resolvedItem,
        padding: rowPadding,
        playPosition: playButtonPosition,
        isCollapsed: isCollapsed,
      );
    } else if (resolvedItem is GenericShow) {
      tile = ShowRow(
        show: resolvedItem,
        padding: rowPadding,
        isCollapsed: isCollapsed,
      );
    } else if (resolvedItem is GenericSimpleShow) {
      tile = ShowRow.fromSimpleShow(
        show: resolvedItem,
        padding: rowPadding,
        isCollapsed: isCollapsed,
      );
    } else if (resolvedItem is GenericSong) {
      tile = TrackRow(
        track: resolvedItem,
        padding: rowPadding,
        isCollapsed: isCollapsed,
        playIconLocation: PlayIconLocation.art,
        onTap: () async {
          final coordinator = context.read<PlaybackCoordinator>();
          await coordinator.setQueue([resolvedItem], startIndex: 0, play: true);
        },
      );
    } else {
      return const SizedBox.shrink();
    }

    // Folders can no longer be dragged themselves, but they still act as
    // drop targets so playlists can be dragged into them.
    if (resolvedItem is PlaylistFolder) {
      return DragTarget<_SidebarPlaylistDragData>(
        onWillAcceptWithDetails: (_) => true,
        onAcceptWithDetails: (details) {
          final data = details.data;
          folderState.movePlaylistIntoFolder(data.playlistId, resolvedItem.id);
          context.read<MetadataManager>().addPlaylistToFolder(
            playlistId: data.playlistId,
            folderId: resolvedItem.id,
          );
        },
        builder: (context, candidate, rejected) => Container(
          decoration: candidate.isNotEmpty
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.colors.border),
                )
              : null,
          child: tile,
        ),
      );
    }

    final isLiked =
        resolvedItem is GenericPlaylist &&
        isLikedSongsPlaylistId(resolvedItem.id);

    if (resolvedItem is GenericPlaylist && !isLiked) {
      final feedbackWidth = isCollapsed
          ? widget.collapsedWidth
          : widget.expandedWidth;

      return Draggable<_SidebarPlaylistDragData>(
        data: _SidebarPlaylistDragData(resolvedItem.id, entry.folderId),
        feedback: _SidebarDragFeedback(width: feedbackWidth, child: tile),
        childWhenDragging: Opacity(opacity: 0.4, child: tile),
        child: tile,
      );
    }

    return tile;
  }

  Widget _buildMobileBottomNav() {
    final appStyle = context.select<PreferencesProvider, AppStyle>(
      (provider) => provider.style,
    );

    return switch (appStyle) {
      AppStyle.Spotify => WispMobileSpotifyNavBar(
        selectedIndex: widget.selectedIndex,
        onDestinationSelected: widget.onDestinationSelected,
      ),
      AppStyle.Original => WispMobileOriginalNavBar(
        selectedIndex: widget.selectedIndex,
        onDestinationSelected: widget.onDestinationSelected,
      ),
      AppStyle.AppleMusic => WispMobileAppleMusicNavBar(
        selectedIndex: widget.selectedIndex,
        onDestinationSelected: widget.onDestinationSelected,
      ),
    };
  }
}

class _SidebarPlaylistDragData {
  final String playlistId;
  final String? folderId;

  const _SidebarPlaylistDragData(this.playlistId, this.folderId);
}

/// Drag feedback that mirrors the actual sidebar row (instead of a compact
/// icon+title chip), so what follows the cursor while dragging a playlist
/// looks the same as the row does at rest.
class _SidebarDragFeedback extends StatelessWidget {
  final double width;
  final Widget child;

  const _SidebarDragFeedback({required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surfaceElevated,
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: width,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'dart:io' show Platform;
import 'package:window_manager/window_manager.dart';
import 'package:provider/provider.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/router/app_routes.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/search/state/search_state.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/social/widgets/whats_new_sheet.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/services/notifications/desktop_notification_center.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';

class WispTitleBar extends StatelessWidget implements PreferredSizeWidget {
  final VoidCallback? onSettingsTap;
  final VoidCallback? onHomeTap;
  final TextEditingController? searchController;
  final FocusNode? searchFocusNode;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onSearchSubmitted;
  final VoidCallback? onSearchCleared;
  final List<String> availableSources;
  final String selectedSource;
  final ValueChanged<String>? onSourceChanged;

  const WispTitleBar({
    super.key,
    this.onSettingsTap,
    this.onHomeTap,
    this.searchController,
    this.searchFocusNode,
    this.onSearchChanged,
    this.onSearchSubmitted,
    this.onSearchCleared,
    this.availableSources = const <String>[],
    this.selectedSource = '',
    this.onSourceChanged,
  });

  bool _isDesktop() {
    return isDesktopPlatform;
  }

  @override
  Size get preferredSize => Size.fromHeight(_isDesktop() ? 32 : 0);

  Widget buildBrandedArea(BuildContext context) {
    final colors = context.colors;
    final cachePx = (16 * MediaQuery.devicePixelRatioOf(context)).round();
    Widget icon = SizedBox(
      height: 16,
      width: 16,
      child: Image.asset(
        WispIcons.logo,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        cacheWidth: cachePx,
        cacheHeight: cachePx,
      ),
    );

    return Row(
      spacing: 8,
      children: [
        const SizedBox(width: 4),
        icon,
        Text(
          'wisp',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget buildNavButtons(
    BuildContext context,
    bool canGoBack,
    bool canGoForward,
    Route<dynamic>? route,
  ) {
    final isHome = route?.settings.name == "/home";
    final tokens = context.tokens;

    return Row(
      children: [
        const SizedBox(width: 8),
        // Build the home button on the left on Mac.
        if (Platform.isMacOS)
          Row(
            children: [
              _buildNavButton(
                context,
                isHome ? tokens.homeIcon : Icons.home_outlined,
                !isHome ? () => onHomeTap?.call() : null,
                enabled: !isHome,
                tooltip: context.l10n.navHome,
              ),
              const SizedBox(width: 8),
            ],
          ),
        _buildNavButton(
          context,
          Icons.chevron_left,
          canGoBack ? () => NavigationHistory.instance.goBack() : null,
          enabled: canGoBack,
          tooltip: context.l10n.shortcutNavBack,
        ),
        const SizedBox(width: 8),
        _buildNavButton(
          context,
          Icons.chevron_right,
          canGoForward ? () => NavigationHistory.instance.goForward() : null,
          enabled: canGoForward,
          tooltip: context.l10n.shortcutNavForward,
        ),
        // Build the home button on the right on non-Mac.
        if (!Platform.isMacOS)
          Row(
            children: [
              const SizedBox(width: 8),
              _buildNavButton(
                context,
                isHome ? tokens.homeIcon : Icons.home_outlined,
                !isHome ? () => onHomeTap?.call() : null,
                enabled: !isHome,
                tooltip: context.l10n.navHome,
              ),
              const SizedBox(width: 16),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_isDesktop()) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final debugModeEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.debugModeEnabled,
    );
    final supportsSocial = context.select<MetadataManager, bool>(
      (m) => m.hasAnyCapability(MetadataCapability.userSocial),
    );

    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: colors.chrome,
        border: Border(
          bottom: BorderSide(color: colors.borderSubtle, width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isMac = Platform.isMacOS;
          final leadingReserved = isMac ? 84.0 : 204.0;
          final socialExtra = supportsSocial ? 64.0 : 0.0;
          final trailingReserved = isMac
              ? (debugModeEnabled ? 204.0 : 172.0) + socialExtra
              : (debugModeEnabled ? 224.0 : 192.0) + socialExtra;
          const sideClusterWidth = 64.0; // [DJ (24) + gap (8)] + [gap (8) + Habits (24)]
          const maxCenterWidth = 400.0 + sideClusterWidth;
          final barWidth = constraints.maxWidth;
          final canCenterGlobally =
              (barWidth - maxCenterWidth) / 2.0 >=
              math.max(leadingReserved, trailingReserved) + 12.0;
          final responsivePillWidth =
              (barWidth - leadingReserved - trailingReserved - sideClusterWidth - 16.0)
                  .clamp(120.0, 400.0);
          final searchWidget = _TitleBarSearchHistory(
            controller: searchController,
            focusNode: searchFocusNode,
            onSearchChanged: onSearchChanged,
            onSearchSubmitted: onSearchSubmitted,
            onSearchCleared: onSearchCleared,
            availableSources: availableSources,
            selectedSource: selectedSource,
            onSourceChanged: onSourceChanged,
            pillWidth: canCenterGlobally ? 400.0 : responsivePillWidth,
          );
          final centerCluster = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildDJButton(context),
              const SizedBox(width: 8),
              searchWidget,
              const SizedBox(width: 8),
              _buildHabitsButton(context),
            ],
          );
          final navButtons = ValueListenableBuilder<Route<dynamic>?>(
            valueListenable: NavigationHistory.instance.currentRoute,
            builder: (context, route, _) => buildNavButtons(
              context,
              NavigationHistory.instance.canGoBack,
              NavigationHistory.instance.canGoForward,
              route,
            ),
          );

          return Stack(
            children: [
              Positioned.fill(child: _buildDragArea()),

              if (!isMac)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: Row(
                    spacing: 16,
                    children: [buildBrandedArea(context), navButtons],
                  ),
                ),

              if (canCenterGlobally)
                Center(child: centerCluster)
              else
                Positioned(
                  left: leadingReserved + 8.0,
                  right: trailingReserved + 8.0,
                  top: 0,
                  bottom: 0,
                  child: Center(child: centerCluster),
                ),

              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (supportsSocial) ...[
                      Tooltip(
                        message: context.l10n.socialWhatsNew,
                        child: _buildActionButton(
                          context,
                          Icons.new_releases_outlined,
                          () => WhatsNewSheet.show(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildFriendsActivityButton(context),
                      const SizedBox(width: 8),
                    ],

                    _buildNotificationButton(context),

                    if (debugModeEnabled) ...[
                      const SizedBox(width: 8),
                      _buildDebugButton(context),
                    ],

                    const SizedBox(width: 8),

                    _buildActionButton(
                      context,
                      context.tokens.settingsIcon,
                      () {
                        if (onSettingsTap != null) {
                          onSettingsTap!();
                        }
                      },
                      tooltip: context.l10n.settingsTitle,
                    ),

                    if (isMac) ...[
                      navButtons,
                        ],
                        if (!isMac) ...[
                          const SizedBox(width: 8),
                          const _TitleBarWindowControls(),
                        ] else
                          const SizedBox(width: 12),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
  }

  Widget _buildDragArea() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => windowManager.startDragging(),
      onDoubleTap: () async {
        final isMaximized = await windowManager.isMaximized();
        if (isMaximized) {
          await windowManager.unmaximize();
        } else {
          await windowManager.maximize();
        }
      },
      child: Container(),
    );
  }

  Widget _buildFriendsActivityButton(BuildContext context) {
    final isActive = context.select<NavigationState, bool>(
      (s) =>
          s.rightSidebarVisible &&
          s.rightSidebarContent == RightSidebarContent.friendsActivity,
    );
    return Tooltip(
      message: context.l10n.socialFriendsActivity,
      child: GenericIconButton(
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 24, height: 24),
        icon: Icon(
          Icons.group_outlined,
          color: isActive
              ? Theme.of(context).colorScheme.primary
              : context.colors.textSecondary,
          size: 16,
        ),
        onPressed: () {
          context.read<NavigationState>().toggleFriendsActivitySidebar();
        },
      ),
    );
  }

  Widget _buildHabitsButton(BuildContext context) {
    return Tooltip(
      message: context.l10n.titleBarListeningHabits,
      child: _buildActionButton(context, Icons.insights_rounded, () {
        AppNavigation.instance.openHabits(context);
      }),
    );
  }

  Widget _buildDJButton(BuildContext context) {
    final isDJMode = context.select<WispAudioHandler, bool>(
      (handler) => handler.isDJMode,
    );
    return ValueListenableBuilder<Route<dynamic>?>(
      valueListenable: NavigationHistory.instance.currentRoute,
      builder: (context, route, _) {
        final isOnDJRoute = route?.settings.name == AppRoutes.dj;
        final isActive = isOnDJRoute || isDJMode;
        return Tooltip(
          message: context.l10n.titleBarDj,
          child: GenericIconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            icon: Icon(
              Symbols.headphones,
              color: isActive
                  ? Theme.of(context).colorScheme.primary
                  : context.colors.textSecondary,
              size: 16,
            ),
            onPressed: () {
              AppNavigation.instance.navigateToDJView(context);
            },
          ),
        );
      },
    );
  }

  Widget _buildDebugButton(BuildContext context) {
    return _buildActionButton(
      context,
      Icons.bug_report_outlined,
      () {
        AppNavigation.instance.openDebug(context);
      },
      tooltip: context.l10n.settingsDebugGroup,
    );
  }

  Widget _buildNavButton(
    BuildContext context,
    IconData icon,
    VoidCallback? onPressed, {
    bool enabled = true,
    String? tooltip,
  }) {
    final isEnabled = enabled && onPressed != null;
    final colors = context.colors;

    return GenericIconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      tooltip: tooltip,
      icon: Icon(
        icon,
        color: isEnabled ? colors.textPrimary : colors.textMuted,
        size: 16,
      ),
      onPressed: isEnabled ? onPressed : null,
    );
  }

  Widget _buildActionButton(
    BuildContext context,
    IconData icon,
    VoidCallback onPressed, {
    String? tooltip,
  }) {
    return GenericIconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      tooltip: tooltip,
      icon: Icon(icon, color: context.colors.textSecondary, size: 16),
      onPressed: onPressed,
    );
  }

  Widget _buildNotificationButton(BuildContext context) {
    final colors = context.colors;
    return Builder(
      builder: (buttonContext) {
        return SizedBox(
          width: 24,
          height: 24,
          child: Stack(
            children: [
              GenericIconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 24, height: 24),
                tooltip: context.l10n.titleBarNotifications,
                icon: Icon(
                  Icons.notifications_none,
                  color: colors.textSecondary,
                  size: 16,
                ),
                onPressed: () => _showNotificationMenu(buttonContext),
              ),
              Positioned(
                right: 1,
                top: 1,
                child: Selector<DesktopNotificationCenter, int>(
                  selector: (context, center) => center.items.length,
                  builder: (context, itemCount, _) {
                    if (itemCount == 0) {
                      return const SizedBox.shrink();
                    }
                    return Container(
                      constraints: const BoxConstraints(
                        minWidth: 13,
                        minHeight: 13,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        itemCount > 99 ? '99+' : '$itemCount',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onPrimary,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showNotificationMenu(BuildContext context) async {
    // Show the notification dropdown menu below the notification button
    final RenderBox? button = context.findRenderObject() as RenderBox?;
    if (button == null) return;
    final RenderBox? overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    const offset = Offset(0.0, 4.0);
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(
          Offset(0.0, button.size.height) + offset,
          ancestor: overlay,
        ),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero) + offset,
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    showMenu(
      color: Colors.transparent,
      elevation: 0,
      menuPadding: EdgeInsets.zero,
      context: context,
      position: position,
      items: const [
        PopupMenuItem(
          enabled: false,
          padding: EdgeInsets.zero,
          child: _NotificationDropdown(),
        ),
      ],
    );
  }
}

class _TitleBarWindowControls extends StatefulWidget {
  const _TitleBarWindowControls();

  @override
  State<_TitleBarWindowControls> createState() =>
      _TitleBarWindowControlsState();
}

class _TitleBarWindowControlsState extends State<_TitleBarWindowControls>
    with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    unawaited(_syncMaximizedState());
  }

  Future<void> _syncMaximizedState() async {
    try {
      final maximized = await windowManager.isMaximized();
      if (mounted && maximized != _isMaximized) {
        setState(() => _isMaximized = maximized);
      }
    } catch (_) {
      // Ignore in test environments where window_manager isn't backed by a host window.
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    if (mounted && !_isMaximized) {
      setState(() => _isMaximized = true);
    }
  }

  @override
  void onWindowUnmaximize() {
    if (mounted && _isMaximized) {
      setState(() => _isMaximized = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TitleBarWindowButton(
          icon: Icons.minimize,
          tooltip: context.l10n.titleBarMinimize,
          onPressed: () => unawaited(windowManager.minimize()),
        ),
        _TitleBarWindowButton(
          icon: _isMaximized ? Icons.filter_none : Icons.crop_square,
          iconSize: _isMaximized ? 14 : 16,
          tooltip: _isMaximized
              ? context.l10n.titleBarRestore
              : context.l10n.titleBarMaximize,
          onPressed: () async {
            final isMaximized = await windowManager.isMaximized();
            if (isMaximized) {
              await windowManager.unmaximize();
            } else {
              await windowManager.maximize();
            }
          },
        ),
        _TitleBarWindowButton(
          icon: Icons.close,
          tooltip: context.l10n.commonClose,
          isClose: true,
          onPressed: () => unawaited(windowManager.close()),
        ),
      ],
    );
  }
}

class _TitleBarWindowButton extends StatefulWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isClose;

  const _TitleBarWindowButton({
    required this.icon,
    this.iconSize = 16,
    required this.tooltip,
    required this.onPressed,
    this.isClose = false,
  });

  @override
  State<_TitleBarWindowButton> createState() => _TitleBarWindowButtonState();
}

class _TitleBarWindowButtonState extends State<_TitleBarWindowButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final iconColor = widget.isClose && _hovering
        ? Colors.white
        : colors.textSecondary;

    return MouseRegion(
      onEnter: (_) {
        if (!_hovering) setState(() => _hovering = true);
      },
      onExit: (_) {
        if (_hovering) setState(() => _hovering = false);
      },
      child: GenericIconButton(
        tooltip: widget.tooltip,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 32),
        icon: Icon(widget.icon, color: iconColor, size: widget.iconSize),
        onPressed: widget.onPressed,
        borderRadius: BorderRadius.zero,
        hoverColor: widget.isClose
            ? Colors.red.withValues(alpha: 0.85)
            : colors.hoverOverlay,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Search pill + history dropdown
// ─────────────────────────────────────────────────────────────────────────────

/// Wraps the title-bar search pill and manages a history dropdown overlay that
/// appears when the field is focused and the query is empty.
class _TitleBarSearchHistory extends StatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onSearchSubmitted;
  final VoidCallback? onSearchCleared;
  final List<String> availableSources;
  final String selectedSource;
  final ValueChanged<String>? onSourceChanged;
  final double pillWidth;

  const _TitleBarSearchHistory({
    this.controller,
    this.focusNode,
    this.onSearchChanged,
    this.onSearchSubmitted,
    this.onSearchCleared,
    this.availableSources = const <String>[],
    this.selectedSource = '',
    this.onSourceChanged,
    this.pillWidth = 400,
  });

  @override
  State<_TitleBarSearchHistory> createState() => _TitleBarSearchHistoryState();
}

class _TitleBarSearchHistoryState extends State<_TitleBarSearchHistory> {
  // How many history entries the dropdown shows. The total stored cap is
  // SearchState.maxHistoryItems; this is just the desktop-visible slice.
  // Change this constant freely without touching anything else.
  static const int _dropdownLimit = 8;

  // Pill dimensions — must match the values used in _buildPill().
  static const double _pillHeight = 22;

  final LayerLink _layerLink = LayerLink();
  late final ValueNotifier<double> _pillWidthNotifier = ValueNotifier<double>(
    widget.pillWidth,
  );
  OverlayEntry? _overlayEntry;
  Timer? _hideOverlayTimer;

  FocusNode? get _focusNode => widget.focusNode;
  TextEditingController? get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _focusNode?.addListener(_onFocusChange);
    _controller?.addListener(_onControllerChange);
  }

  @override
  void didUpdateWidget(covariant _TitleBarSearchHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pillWidth != widget.pillWidth) {
      _pillWidthNotifier.value = widget.pillWidth;
    }
  }

  @override
  void dispose() {
    _hideOverlayTimer?.cancel();
    _pillWidthNotifier.dispose();
    _focusNode?.removeListener(_onFocusChange);
    _controller?.removeListener(_onControllerChange);
    _removeOverlay();
    super.dispose();
  }

  // ── Overlay management ────────────────────────────────────────────────────

  void _onFocusChange() {
    if (_focusNode?.hasFocus == true) {
      _hideOverlayTimer?.cancel();
      _showOverlayIfNeeded();
    } else {
      // Small delay so a tap on a dropdown item registers before we remove it.
      _hideOverlayTimer?.cancel();
      _hideOverlayTimer = Timer(
        const Duration(milliseconds: 150),
        _removeOverlay,
      );
    }
  }

  void _onControllerChange() {
    if (_controller?.text.isNotEmpty == true) {
      // User started typing — hide the history dropdown.
      _removeOverlay();
    } else if (_focusNode?.hasFocus == true) {
      // Field was cleared while focused — show history again.
      _showOverlayIfNeeded();
    }
  }

  void _showOverlayIfNeeded() {
    // We can only read SearchState here because _TitleBarSearchHistory is
    // inside the Provider tree (it's built by WispTitleBar.build).
    final searchState = context.read<SearchState>();
    if (searchState.history.isEmpty) return;

    if (_overlayEntry != null) {
      // Already visible — just refresh in case history changed.
      _overlayEntry!.markNeedsBuild();
      return;
    }

    _overlayEntry = _buildOverlayEntry(searchState);
    Overlay.of(context).insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  OverlayEntry _buildOverlayEntry(SearchState searchState) {
    return OverlayEntry(
      builder: (_) => CompositedTransformFollower(
        link: _layerLink,
        showWhenUnlinked: false,
        // Position directly below the pill (pill is _pillHeight tall).
        offset: const Offset(0, _pillHeight + 4),
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder<double>(
            valueListenable: _pillWidthNotifier,
            builder: (_, pillWidth, _) => _TitleBarHistoryDropdown(
              searchState: searchState,
              dropdownLimit: _dropdownLimit,
              pillWidth: pillWidth,
              onQuerySelected: _runHistoryQuery,
            ),
          ),
        ),
      ),
    );
  }

  void _runHistoryQuery(String query) {
    _controller?.text = query;
    _controller?.selection = TextSelection.collapsed(offset: query.length);
    widget.onSearchSubmitted?.call();
    _removeOverlay();
  }

  // ── Pill UI ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: _controller == null
          ? _buildPillNoController(context)
          : _buildPill(context),
    );
  }

  Widget _buildPillNoController(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: _pillHeight,
      width: widget.pillWidth,
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(500),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: 10),
          Icon(Icons.search, color: colors.textMuted, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.l10n.titleBarSearchPlaceholder,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPill(BuildContext context) {
    final controller = _controller!;
    final showSourcePicker = widget.availableSources.length > 1;
    final colors = context.colors;

    return Container(
      height: _pillHeight,
      width: widget.pillWidth,
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(500),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: 10),
          Icon(Icons.search, color: colors.textMuted, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: _focusNode,
              textAlignVertical: const TextAlignVertical(y: -0.4),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 12,
                height: 1.2,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                contentPadding: const EdgeInsets.only(bottom: 2),
                hintText: context.l10n.titleBarSearchPlaceholder,
                hintStyle: TextStyle(
                  color: colors.textMuted,
                  fontSize: 12,
                  height: 1.2,
                  letterSpacing: 0.1,
                ),
                border: InputBorder.none,
              ),
              onChanged: widget.onSearchChanged,
              onSubmitted: (_) => widget.onSearchSubmitted?.call(),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isNotEmpty
                ? _buildClearButton(context, controller)
                : const SizedBox.shrink(),
          ),
          if (showSourcePicker) _buildSourcePicker(context),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  Widget _buildClearButton(
    BuildContext context,
    TextEditingController controller,
  ) {
    return Tooltip(
      message: context.l10n.navClearSearch,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          controller.clear();
          widget.onSearchCleared?.call();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(Icons.close, color: context.colors.textMuted, size: 15),
        ),
      ),
    );
  }

  Widget _buildSourcePicker(BuildContext context) {
    final colors = context.colors;
    final sources = widget.availableSources;
    final selected = sources.contains(widget.selectedSource)
        ? widget.selectedSource
        : sources.first;
    return Tooltip(
      message: context.l10n.titleBarSearchSource,
      child: SizedBox(
        height: _pillHeight,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selected,
            dropdownColor: colors.surfaceElevated,
            iconEnabledColor: colors.textSecondary,
            iconSize: 16,
            isDense: true,
            alignment: AlignmentDirectional.center,
            selectedItemBuilder: (_) => sources
                .map(
                  (s) => Center(
                    child: CartridgeIcon(
                      cartridgeId: s,
                      type: 'metadata',
                      size: 15,
                      fallbackIcon: Icons.music_note,
                    ),
                  ),
                )
                .toList(),
            items: sources
                .map(
                  (s) => DropdownMenuItem<String>(
                    value: s,
                    child: CartridgeIcon(
                      cartridgeId: s,
                      type: 'metadata',
                      size: 15,
                      fallbackIcon: Icons.music_note,
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v == null) return;
              widget.onSourceChanged?.call(v);
            },
          ),
        ),
      ),
    );
  }
}

/// The dropdown content widget. Declared separately so [ListenableBuilder]
/// can rebuild just the list without touching the rest of the overlay.
class _TitleBarHistoryDropdown extends StatelessWidget {
  final SearchState searchState;
  final int dropdownLimit;
  final double pillWidth;
  final ValueChanged<String> onQuerySelected;

  const _TitleBarHistoryDropdown({
    required this.searchState,
    required this.dropdownLimit,
    required this.pillWidth,
    required this.onQuerySelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListenableBuilder(
      listenable: searchState,
      builder: (ctx, _) {
        final history = searchState.history.take(dropdownLimit).toList();
        if (history.isEmpty) return const SizedBox.shrink();

        return Material(
          color: Colors.transparent,
          child: Container(
            width: pillWidth,
            decoration: BoxDecoration(
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: colors.shadow,
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.titleBarRecentSearches,
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      GenericTextButton(
                        onPressed: searchState.clearHistory,
                        foregroundColor: colors.textMuted,
                        textStyle: const TextStyle(fontSize: 11),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(context.l10n.commonClearAll),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.borderSubtle),
                // History items
                ...history.map(
                  (query) => _HistoryDropdownItem(
                    query: query,
                    searchState: searchState,
                    onTap: () => onQuerySelected(query),
                  ),
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HistoryDropdownItem extends StatelessWidget {
  final String query;
  final SearchState searchState;
  final VoidCallback onTap;

  const _HistoryDropdownItem({
    required this.query,
    required this.searchState,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            Icon(Icons.history, size: 14, color: colors.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                query,
                style: TextStyle(color: colors.textPrimary, fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tooltip(
              message: context.l10n.commonClose,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => searchState.removeFromHistory(query),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Icon(Icons.close, size: 12, color: colors.textMuted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationDropdown extends StatelessWidget {
  const _NotificationDropdown();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Consumer<DesktopNotificationCenter>(
      builder: (context, center, _) {
        final textTheme = Theme.of(context).textTheme;
        final items = center.items;

        return Container(
          width: 320,
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.borderSubtle),
            boxShadow: [
              BoxShadow(
                color: colors.shadow,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.notifications,
                      color: colors.textPrimary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.l10n.titleBarNotifications,
                        style: (textTheme.titleSmall ?? const TextStyle())
                            .copyWith(
                              color: colors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    GenericTextButton(
                      onPressed: center.clearAll,
                      foregroundColor: colors.textSecondary,
                      textStyle: (textTheme.labelSmall ?? const TextStyle())
                          .copyWith(fontSize: 11),
                      child: Text(context.l10n.commonClear),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.borderSubtle),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          context.l10n.titleBarNoNotifications,
                          style: (textTheme.bodySmall ?? const TextStyle())
                              .copyWith(color: colors.textMuted),
                        ),
                      )
                    : WispListView.separated(
                        padding: const EdgeInsets.all(12),
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final hasProgress =
                              item.maxProgress > 1 && !item.isComplete;
                          final progress = hasProgress
                              ? (item.progress / item.maxProgress).clamp(
                                  0.0,
                                  1.0,
                                )
                              : 1.0;

                          return Container(
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.borderSubtle),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        style:
                                            (textTheme.labelMedium ??
                                                    const TextStyle())
                                                .copyWith(
                                                  color: colors.textPrimary,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.body,
                                        style:
                                            (textTheme.bodySmall ??
                                                    const TextStyle())
                                                .copyWith(
                                                  color: colors.textSecondary,
                                                  fontSize: 11,
                                                ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (hasProgress) ...[
                                        const SizedBox(height: 8),
                                        LinearProgressIndicator(
                                          value: progress,
                                          backgroundColor: colors.trackInactive,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                              ),
                                        ),
                                      ],
                                      if (item.isComplete) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          context.l10n.titleBarCompleted,
                                          style:
                                              (textTheme.labelSmall ??
                                                      const TextStyle())
                                                  .copyWith(
                                                    color: colors.textMuted,
                                                    fontSize: 10,
                                                  ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GenericIconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 24,
                                    height: 24,
                                  ),
                                  tooltip: context.l10n.commonClose,
                                  icon: Icon(
                                    Icons.close,
                                    size: 16,
                                    color: colors.textMuted,
                                  ),
                                  onPressed: () => center.dismiss(item.id),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

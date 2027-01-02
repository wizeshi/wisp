// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/state/shortcut_registry.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

import 'package:wisp/features/command_palette/command_palette_dialog.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/search/state/search_state.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart' as global_audio_player;
import 'package:wisp/features/navigation/shell/navigation_bar/widget.dart';
import 'package:wisp/features/navigation/shell/navigation_bar/expanded_library_view.dart';
import 'package:wisp/features/playback/widgets/full_player.dart';
import 'package:wisp/features/playback/widgets/player_bar.dart';
import 'package:wisp/features/navigation/shell/right_sidebar/widget.dart';
import 'package:wisp/features/navigation/shell/title_bar/widget.dart';
import 'package:wisp/shared/widgets/layout/pane_resize_handle.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/models/metadata_models.dart';

class AppShell extends StatefulWidget {
  final Widget child;

  const AppShell({super.key, required this.child});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  bool get _isDesktop => isDesktopPlatform;
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchAutoSwitchTimer;
  String _lastWindowTitle = 'wisp';

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    NavigationHistory.instance.currentRoute.addListener(_syncNavIndexFromRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncNavIndexFromRoute();
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    NavigationHistory.instance.currentRoute.removeListener(
      _syncNavIndexFromRoute,
    );
    _searchAutoSwitchTimer?.cancel();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _syncNavIndexFromRoute() {
    if (!mounted) return;
    final routeName = NavigationHistory.instance.currentRoute.value?.settings.name;
    if (routeName == null || routeName.isEmpty) return;
    context.read<NavigationState>().syncNavIndexFromLocation(
      routeName,
      isDesktop: _isDesktop,
    );
  }

  final _allowedDebugKeys = [
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  ];
  final _debugKeySequence = [
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  ];
  final List<LogicalKeyboardKey> _lastKeysPressed = [];

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent) return false;

    final logicalKey = event.logicalKey;
    final isEditingText = _isEditingText();

    if (_handleSearchAliasShortcut(logicalKey)) {
      return true;
    }

    final matchedAction = WispShortcutRegistry.instance.match(
      event,
      isEditingText: isEditingText,
    );
    if (matchedAction != null && _executeShortcutAction(matchedAction)) {
      return true;
    }

    if (logicalKey == LogicalKeyboardKey.escape) {
      if (CommandPaletteDialog.isOpen ||
          CommandPaletteDialog.consumeJustClosedOnEvent(event)) {
        CommandPaletteDialog.close(sourceEvent: event);
        return true;
      }
      if (_isDesktop && context.read<NavigationState>().leftSidebarExpanded) {
        context.read<NavigationState>().setLeftSidebarExpanded(false);
        return true;
      }
      unawaited(AppNavigation.instance.closeFullPlayer());
      return true;
    }

    if (!isEditingText && _allowedDebugKeys.contains(logicalKey)) {
      _lastKeysPressed.add(logicalKey);
      if (_lastKeysPressed.length > _debugKeySequence.length) {
        _lastKeysPressed.removeAt(0);
      }
      if (_lastKeysPressed.length == _debugKeySequence.length) {
        bool isMatch = true;
        for (int i = 0; i < _debugKeySequence.length; i++) {
          if (_lastKeysPressed[i] != _debugKeySequence[i]) {
            isMatch = false;
            break;
          }
        }
        if (isMatch) {
          final prefs = context.read<PreferencesProvider>();
          prefs.setDebugModeEnabled(true).then((newMode) {
            if (mounted) {
              context.showSuccessAlert(context.l10n.settingsDebugModeEnabled);
            }
          });
          _lastKeysPressed.clear();
        }
      }
    }

    return false;
  }

  bool _handleSearchAliasShortcut(LogicalKeyboardKey logicalKey) {
    final keyboard = HardwareKeyboard.instance;
    final hasPrimaryModifier = isApplePlatform
        ? keyboard.isMetaPressed &&
              !keyboard.isControlPressed &&
              !keyboard.isAltPressed
        : keyboard.isControlPressed &&
              !keyboard.isMetaPressed &&
              !keyboard.isAltPressed;
    if (hasPrimaryModifier && logicalKey == LogicalKeyboardKey.keyF) {
      unawaited(CommandPaletteDialog.toggle(context));
      return true;
    }
    return false;
  }

  bool _executeShortcutAction(WispShortcutAction action) {
    final coordinator = context.read<PlaybackCoordinator>();
    final handler = context.read<global_audio_player.WispAudioHandler>();
    switch (action) {
      case WispShortcutAction.playPause:
        unawaited(
          coordinator.effectiveIsPlaying
              ? coordinator.pause()
              : coordinator.play(),
        );
        return true;
      case WispShortcutAction.previousTrack:
        unawaited(coordinator.skipPrevious());
        return true;
      case WispShortcutAction.nextTrack:
        unawaited(coordinator.skipNext());
        return true;
      case WispShortcutAction.seekBack:
        final pos = handler.position - const Duration(seconds: 5);
        unawaited(handler.seek(pos.isNegative ? Duration.zero : pos));
        return true;
      case WispShortcutAction.seekAhead:
        final next = handler.position + const Duration(seconds: 5);
        final dur = handler.duration;
        unawaited(handler.seek(dur > Duration.zero && next > dur ? dur : next));
        return true;
      case WispShortcutAction.volumeUp:
        final connect = context.read<ConnectSessionProvider>();
        if (connect.isHost && connect.isLinked) {
          connect.adjustRemoteVolume(0.05);
        } else {
          unawaited(handler.setVolume((handler.volume + 0.05).clamp(0.0, 1.0)));
        }
        return true;
      case WispShortcutAction.volumeDown:
        final connect = context.read<ConnectSessionProvider>();
        if (connect.isHost && connect.isLinked) {
          connect.adjustRemoteVolume(-0.05);
        } else {
          unawaited(handler.setVolume((handler.volume - 0.05).clamp(0.0, 1.0)));
        }
        return true;
      case WispShortcutAction.mute:
        final connect = context.read<ConnectSessionProvider>();
        if (connect.isHost && connect.isLinked) {
          connect.toggleRemoteMute();
        } else {
          unawaited(handler.toggleMute());
        }
        return true;
      case WispShortcutAction.toggleShuffle:
        unawaited(coordinator.toggleShuffle());
        return true;
      case WispShortcutAction.cycleRepeat:
        unawaited(coordinator.toggleRepeat());
        return true;
      case WispShortcutAction.toggleLyrics:
        if (NavigationHistory.instance.currentRouteName == '/lyrics') {
          NavigationHistory.instance.goBack();
        } else if (AppNavigation.instance.fullPlayerDesktopMode.value ==
            FullPlayerDesktopMode.lyrics) {
          AppNavigation.instance.restorePreviousFullPlayerDesktopMode();
        } else {
          AppNavigation.instance.openLyrics();
        }
        return true;
      case WispShortcutAction.toggleQueue:
        final navState = context.read<NavigationState>();
        final currentRouteName = NavigationHistory.instance.currentRouteName;
        final isFullPlayerOpen =
            _isDesktop &&
            (currentRouteName == '/player' || navState.desktopImmersiveMode);
        if (isFullPlayerOpen) {
          if (AppNavigation.instance.fullPlayerDesktopMode.value ==
              FullPlayerDesktopMode.queue) {
            AppNavigation.instance.restorePreviousFullPlayerDesktopMode();
          } else {
            AppNavigation.instance.setFullPlayerDesktopMode(
              FullPlayerDesktopMode.queue,
            );
          }
        } else if (currentRouteName == '/queue') {
          NavigationHistory.instance.goBack();
        } else {
          AppNavigation.instance.openQueue(context);
        }
        return true;
      case WispShortcutAction.search:
        unawaited(CommandPaletteDialog.toggle(context));
        return true;
      case WispShortcutAction.navBack:
        if (NavigationHistory.instance.canGoBack) {
          NavigationHistory.instance.goBack();
        }
        return true;
      case WispShortcutAction.navForward:
        if (NavigationHistory.instance.canGoForward) {
          NavigationHistory.instance.goForward();
        }
        return true;
      case WispShortcutAction.zoomIn:
        if (!_isDesktop) return false;
        unawaited(context.read<PreferencesProvider>().stepUiScalePercent(1));
        return true;
      case WispShortcutAction.zoomOut:
        if (!_isDesktop) return false;
        unawaited(context.read<PreferencesProvider>().stepUiScalePercent(-1));
        return true;
      case WispShortcutAction.zoomReset:
        if (!_isDesktop) return false;
        unawaited(
          context.read<PreferencesProvider>().setUiScalePercent(
            kDefaultUiScalePercent,
          ),
        );
        return true;
    }
  }

  bool _isEditingText() {
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus == null) return false;
    final focusContext = primaryFocus.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    bool found = false;
    focusContext.visitAncestorElements((element) {
      if (element.widget is EditableText) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  void _pushTab(int index) {
    final navState = context.read<NavigationState>();
    navState.setLeftSidebarExpanded(false);
    if (_isDesktop || index != 3) {
      navState.setNavIndex(index);
    }
    AppNavigation.instance.pushTab(index);
  }

  void _scheduleSearchAutoSwitch(String value) {
    _searchAutoSwitchTimer?.cancel();
    if (value.trim().isEmpty) return;

    _searchAutoSwitchTimer = Timer(const Duration(milliseconds: 250), () {
      _pushTab(1);
      if (_searchFocusNode.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _searchFocusNode.requestFocus();
          }
        });
      }
    });
  }

  String _buildWindowTitle(GenericSong? track) {
    if (track == null || track.title.trim().isEmpty) {
      return 'wisp';
    }
    final artistName = track.artists.isNotEmpty
        ? track.artists.map((a) => a.name.trim()).join(', ')
        : '';
    if (artistName.isEmpty) {
      return track.title.trim();
    }
    return '$artistName - ${track.title.trim()}';
  }

  Widget _buildWindowTitleSync() {
    if (!_isDesktop) {
      return const SizedBox.shrink();
    }

    return Selector<global_audio_player.WispAudioHandler, GenericSong?>(
      selector: (context, player) => player.currentTrack,
      builder: (context, track, child) {
        final title = _buildWindowTitle(track);
        if (title != _lastWindowTitle) {
          _lastWindowTitle = title;
          unawaited(windowManager.setTitle(title));
        }
        return const SizedBox.shrink();
      },
    );
  }

  Future<void> _handlePop(BuildContext context, bool enableExitPrompt) async {
    if (AppNavigation.instance.canPop()) {
      AppNavigation.instance.pop();
      return;
    }
    if (NavigationHistory.instance.canGoBack) {
      NavigationHistory.instance.goBack();
      return;
    }
    if (!enableExitPrompt) return;

    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.shellExitAppTitle),
        content: Text(context.l10n.shellExitAppMessage),
        actions: [
          GenericTextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          GenericTextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.commonExit),
          ),
        ],
      ),
    );

    if (shouldExit == true && mounted) {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedNavIndex = context.select<NavigationState, int>(
      (s) => s.selectedNavIndex,
    );
    final selectedLibraryView = context.select<NavigationState, LibraryView>(
      (s) => s.selectedLibraryView,
    );
    final desktopImmersiveMode = context.select<NavigationState, bool>(
      (s) => s.desktopImmersiveMode,
    );
    final leftSidebarExpanded = context.select<NavigationState, bool>(
      (s) => s.leftSidebarExpanded,
    );
    final rightSidebarVisible = context.select<NavigationState, bool>(
      (s) => s.rightSidebarVisible,
    );
    final navState = context.read<NavigationState>();
    final selectedSource = context.select<SearchState, String>(
      (s) => s.selectedSource,
    );
    final searchController = context.read<SearchState>().controller;
    final availableSourcesKey = context.select<MetadataManager, String>(
      (m) => m
          .getCartridgesWithCapability(MetadataCapability.search)
          .map((p) => p.cartridgeId.toLowerCase())
          .join('\u0001'),
    );
    final availableSources = availableSourcesKey.isEmpty
        ? const <String>[]
        : availableSourcesKey.split('\u0001');
    final effectiveSource = availableSources.contains(selectedSource)
        ? selectedSource
        : (availableSources.isNotEmpty ? availableSources.first : '');
    final isDesktopImmersive = _isDesktop && desktopImmersiveMode;
    final enableExitPrompt = Platform.isAndroid;

    final keyboardVisible =
        !_isDesktop && MediaQuery.viewInsetsOf(context).bottom > 0;

    final contentWidget = Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: widget.child,
    );

    final Widget shellBody;
    if (_isDesktop) {
      final uiScale = WispUiScaleScope.scaleOf(context);
      final Widget titleBar = WispTitleBar(
        onHomeTap: () => _pushTab(0),
        onSettingsTap: () => _pushTab(3),
        searchController: searchController,
        searchFocusNode: _searchFocusNode,
        onSearchChanged: _scheduleSearchAutoSwitch,
        onSearchSubmitted: () {
          _pushTab(1);
          context.read<SearchState>().submit();
        },
        onSearchCleared: () => context.read<SearchState>().clear(),
        availableSources: availableSources,
        selectedSource: effectiveSource,
        onSourceChanged: (source) {
          final search = context.read<SearchState>();
          search.setSelectedSource(source);
          search.submit();
        },
      );

      shellBody = Column(
        children: [
          _buildWindowTitleSync(),
          if (!isDesktopImmersive)
            RepaintBoundary(
              child: (isWindowsPlatform || Platform.isMacOS) &&
                      (uiScale - 1.0).abs() > 1e-6
                  ? _UnscaledDesktopTitleBar(uiScale: uiScale, child: titleBar)
                  : titleBar,
            ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isDesktopImmersive)
                  Expanded(
                    child: RepaintBoundary(child: contentWidget),
                  )
                else
                  Expanded(
                    child: _DesktopLeftLibrarySlot(
                      isExpanded: leftSidebarExpanded,
                      selectedNavIndex: selectedNavIndex,
                      selectedLibraryView: selectedLibraryView,
                      onDestinationSelected: _pushTab,
                      navState: navState,
                      contentWidget: contentWidget,
                    ),
                  ),
                if (!isDesktopImmersive && rightSidebarVisible)
                  const RepaintBoundary(child: _DesktopRightSidebarSlot()),
              ],
            ),
          ),
          if (!isDesktopImmersive)
            const RepaintBoundary(
              child: WispPlayerBar(),
            ),
        ],
      );
    } else {
      shellBody = ValueListenableBuilder<FullPlayerCoverMode>(
        valueListenable: FullScreenPlayer.coverMode,
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(child: contentWidget),
            ),
            if (selectedNavIndex != 3 && !keyboardVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: RepaintBoundary(
                        child: WispPlayerBar(),
                      ),
                    ),
                    RepaintBoundary(
                      child: WispNavigation(
                        selectedIndex: selectedNavIndex,
                        onDestinationSelected: (index) {
                          _pushTab(index);
                        },
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        builder: (context, mode, child) => TickerMode(
          enabled: mode == FullPlayerCoverMode.none,
          child: Offstage(
            offstage: mode == FullPlayerCoverMode.opaqueSettled,
            child: child!,
          ),
        ),
      );
    }

    final shell = Material(
      color: context.colors.canvas,
      child: shellBody,
    );

    if (!enableExitPrompt) {
      return shell;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handlePop(context, enableExitPrompt);
      },
      child: shell,
    );
  }
}

class _UnscaledDesktopTitleBar extends StatelessWidget {
  final double uiScale;
  final Widget child;

  const _UnscaledDesktopTitleBar({
    required this.uiScale,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scaledHeight = kDesktopTitleBarHeight / uiScale;
    final unscaledMediaQuery = unscaleMediaQueryData(
      MediaQuery.of(context),
      uiScale,
    );
    return SizedBox(
      height: scaledHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unscaledWidth = constraints.maxWidth * uiScale;
          return OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: unscaledWidth,
            maxWidth: unscaledWidth,
            minHeight: kDesktopTitleBarHeight,
            maxHeight: kDesktopTitleBarHeight,
            child: Transform.scale(
              scale: 1.0 / uiScale,
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: unscaledMediaQuery,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DesktopLeftLibrarySlot extends StatelessWidget {
  final bool isExpanded;
  final int selectedNavIndex;
  final LibraryView selectedLibraryView;
  final ValueChanged<int> onDestinationSelected;
  final NavigationState navState;
  final Widget contentWidget;

  const _DesktopLeftLibrarySlot({
    required this.isExpanded,
    required this.selectedNavIndex,
    required this.selectedLibraryView,
    required this.onDestinationSelected,
    required this.navState,
    required this.contentWidget,
  });

  @override
  Widget build(BuildContext context) {
    final leftSidebarWidth = context.select<NavigationState, double>(
      (s) => s.leftSidebarWidth,
    );
    return DesktopLibraryExpandHost(
      isExpanded: isExpanded,
      leftSidebarWidth: leftSidebarWidth,
      normalChild: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RepaintBoundary(
            child: WispNavigation(
              selectedIndex: selectedNavIndex,
              onDestinationSelected: onDestinationSelected,
              expandedWidth: leftSidebarWidth,
              onToggleExpanded: navState.toggleLeftSidebarExpanded,
            ),
          ),
          PaneResizeHandle(
            onResize: navState.adjustLeftSidebarWidth,
          ),
          Expanded(
            child: RepaintBoundary(child: contentWidget),
          ),
        ],
      ),
      expandedBuilder: (_) => ExpandedLibraryView(
        selectedView: selectedLibraryView,
        onViewChanged: navState.setLibraryView,
        onCollapse: () => navState.setLeftSidebarExpanded(false),
      ),
    );
  }
}

class _DesktopRightSidebarSlot extends StatelessWidget {
  const _DesktopRightSidebarSlot();

  @override
  Widget build(BuildContext context) {
    final rightSidebarWidth = context.select<NavigationState, double>(
      (s) => s.rightSidebarWidth,
    );
    final navState = context.read<NavigationState>();
    return RightSidebar(
      width: rightSidebarWidth,
      onResize: navState.adjustRightSidebarWidth,
    );
  }
}

class DesktopLibraryExpandHost extends StatefulWidget {
  final bool isExpanded;
  final double leftSidebarWidth;
  final Widget normalChild;
  final WidgetBuilder expandedBuilder;

  const DesktopLibraryExpandHost({
    super.key,
    required this.isExpanded,
    required this.leftSidebarWidth,
    required this.normalChild,
    required this.expandedBuilder,
  });

  @override
  State<DesktopLibraryExpandHost> createState() =>
      _DesktopLibraryExpandHostState();
}

class _DesktopLibraryExpandHostState extends State<DesktopLibraryExpandHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;
  late final Animation<double> _fadeAnimation;
  Widget? _expandedChild;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 220),
      value: widget.isExpanded ? 1.0 : 0.0,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.12, 1.0, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.12, 1.0, curve: Curves.easeInCubic),
    );
    _controller.addStatusListener(_handleAnimationStatus);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _expandedChild != null) {
      _expandedChild = null;
      if (mounted) setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant DesktopLibraryExpandHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expandedChild != null) {
      _expandedChild = null;
    }
    if (widget.isExpanded != oldWidget.isExpanded) {
      if (widget.isExpanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final maxHeight = constraints.maxHeight;
        final startWidth = widget.leftSidebarWidth.clamp(0.0, maxWidth);

        return AnimatedBuilder(
          animation: _controller,
          child: widget.normalChild,
          builder: (context, child) {
            final t = _animation.value;
            final panelWidth = lerpDouble(startWidth, maxWidth, t)!;

            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Offstage(
                  offstage: _controller.isCompleted,
                  child: IgnorePointer(
                    ignoring: t > 0.01,
                    child: child,
                  ),
                ),
                if (t > 0.0 && !_controller.isCompleted)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: colors.isDark
                            ? Colors.black.withValues(alpha: 0.25 * t)
                            : colors.shadow.withValues(alpha: 0.16 * t),
                      ),
                    ),
                  ),
                if (_controller.value > 0.0)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: panelWidth,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color.lerp(colors.sidebar, colors.canvas, t),
                        boxShadow: t < 0.99
                            ? [
                                BoxShadow(
                                  color: colors.shadow.withValues(
                                    alpha: (colors.isDark ? 0.28 : 0.18) *
                                        (1 - t * 0.5),
                                  ),
                                  blurRadius: 18,
                                  offset: const Offset(4, 0),
                                ),
                              ]
                            : null,
                      ),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: maxWidth,
                          maxWidth: maxWidth,
                          minHeight: maxHeight,
                          maxHeight: maxHeight,
                          child: FadeTransition(
                            opacity: _fadeAnimation,
                            alwaysIncludeSemantics: true,
                            child: Transform.translate(
                              offset: Offset((1 - t) * -14, 0),
                              child: _expandedChild ??= RepaintBoundary(
                                child: widget.expandedBuilder(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}


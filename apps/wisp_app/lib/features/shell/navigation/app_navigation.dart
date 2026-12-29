// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/navigation/router/navigation_service.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/features/navigation/views/alternatives/audio_alternatives_view.dart'
    show AudioAlternativeSelection;

enum FullPlayerDesktopMode { artwork, canvas, lyrics, queue }

class AppNavigation {
  AppNavigation._();

  static final AppNavigation instance = AppNavigation._();

  final ValueNotifier<bool> fullPlayerLyricsMode = ValueNotifier<bool>(false);
  final ValueNotifier<FullPlayerDesktopMode> fullPlayerDesktopMode =
      ValueNotifier<FullPlayerDesktopMode>(FullPlayerDesktopMode.artwork);
  final ValueNotifier<FullPlayerDesktopMode?> fullPlayerDesktopPreviousMode =
      ValueNotifier<FullPlayerDesktopMode?>(null);

  void setFullPlayerDesktopMode(
    FullPlayerDesktopMode mode, {
    bool rememberPrevious = true,
  }) {
    final currentMode = fullPlayerDesktopMode.value;
    if (rememberPrevious && currentMode != mode) {
      fullPlayerDesktopPreviousMode.value = currentMode;
    }
    fullPlayerDesktopMode.value = mode;
  }

  void restorePreviousFullPlayerDesktopMode() {
    final previousMode = fullPlayerDesktopPreviousMode.value;
    fullPlayerDesktopMode.value = previousMode ?? FullPlayerDesktopMode.artwork;
  }

  NavigatorState? get _shellNavigator =>
      NavigationHistory.instance.navigatorKey.currentState;

  bool get _isDesktop => isDesktopPlatform;

  NavigationState? get _navState {
    final shellNavigator = _shellNavigator;
    if (shellNavigator == null) {
      return null;
    }
    try {
      return shellNavigator.context.read<NavigationState>();
    } catch (_) {
      return null;
    }
  }

  void _collapseExpandedLibrary([BuildContext? context]) {
    NavigationState? resolved;
    if (context != null) {
      try {
        resolved = context.read<NavigationState>();
      } catch (_) {}
    }
    (resolved ?? _navState)?.setLeftSidebarExpanded(false);
  }

  Future<void> _setWindowFullscreen(bool enabled) async {
    if (!_isDesktop) return;
    try {
      await windowManager.setFullScreen(enabled);
    } catch (_) {}
  }

  Future<void> _enterFullPlayerDesktopMode() async {
    _navState?.enterDesktopImmersiveMode();
    await _setWindowFullscreen(true);
  }

  Future<void> _exitFullPlayerDesktopMode() async {
    await _setWindowFullscreen(false);
    _navState?.exitDesktopImmersiveMode();
  }

  Future<bool> maybePopOverlay(BuildContext context) {
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    if (!rootNavigator.canPop()) {
      return Future.value(false);
    }
    return rootNavigator.maybePop();
  }

  bool get isInitialized => NavigationService.instance.isInitialized;

  bool canPop() => NavigationService.instance.canPop();

  void pop<T>([T? result]) => NavigationService.instance.pop<T>(result);

  void goHome() {
    _collapseExpandedLibrary();
    NavigationService.instance.goHome();
  }

  void goSearch({String? query, String? source}) {
    _collapseExpandedLibrary();
    NavigationService.instance.goSearch(query: query, source: source);
  }

  void goLibrary({String? filter, String? folderId}) {
    _collapseExpandedLibrary();
    NavigationService.instance.goLibrary(filter: filter, folderId: folderId);
  }

  Future<bool> maybePopShell() async {
    if (NavigationService.instance.canPop()) {
      NavigationService.instance.pop();
      return true;
    }
    if (NavigationHistory.instance.canGoBack) {
      NavigationHistory.instance.goBack();
      return true;
    }
    return false;
  }

  void pushTab(int index) {
    switch (index) {
      case 0:
        goHome();
        break;
      case 1:
        goSearch();
        break;
      case 2:
        goLibrary();
        break;
      case 3:
        openSettings();
        break;
    }
  }

  void openSettings({String? section}) {
    _collapseExpandedLibrary();
    NavigationService.instance.pushSettings(section: section);
  }

  Future<void> openSettingsSection(String section) {
    _collapseExpandedLibrary();
    return NavigationService.instance.pushSettingsSection<void>(section);
  }

  Future<void> openDownloads() {
    _collapseExpandedLibrary();
    return NavigationService.instance.pushSettingsDownloads<void>();
  }

  Future<void> openMarketplace() {
    _collapseExpandedLibrary();
    return NavigationService.instance.pushSettingsMarketplace<void>();
  }

  Future<void> openYouTubeEngines() {
    _collapseExpandedLibrary();
    return NavigationService.instance.pushSettingsYouTubeEngines<void>();
  }

  Future<void> openOnboarding({bool fromSettings = false}) {
    return NavigationService.instance.pushOnboarding<void>(
      fromSettings: fromSettings,
    );
  }

  void openLibraryItem(BuildContext context, dynamic item) {
    _collapseExpandedLibrary(context);
    if (item is GenericPlaylist) {
      NavigationService.instance.pushList(
        id: item.id,
        type: 'playlist',
        source: item.source,
      );
      return;
    }

    if (item is GenericAlbum) {
      NavigationService.instance.pushList(
        id: item.id,
        type: 'album',
        source: item.source,
      );
      return;
    }

    if (item is GenericSimpleArtist) {
      NavigationService.instance.pushArtist(id: item.id, source: item.source);
      return;
    }

    if (item is GenericShow) {
      NavigationService.instance.pushShow(id: item.id, source: item.source);
      return;
    }

    if (item is GenericSimpleShow) {
      NavigationService.instance.pushShow(id: item.id, source: item.source);
      return;
    }

    if (item is GenericEpisode) {
      NavigationService.instance.pushEpisode(id: item.id, source: item.source);
      return;
    }

    if (item is GenericSimpleUser) {
      NavigationService.instance.pushUser(id: item.id, source: item.source);
    }
  }

  void navigateToDJView(BuildContext context) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushDJ();
  }

  void openHabits([BuildContext? context]) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushHabits();
  }

  void openSharedList(
    BuildContext context, {
    required String id,
    required SharedListType type,
    String? initialTitle,
    String? initialThumbnailUrl,
    String? source,
  }) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushList(
      id: id,
      type: type == SharedListType.album ? 'album' : 'playlist',
      source: source,
    );
  }

  void openDebug(BuildContext context) {
    NavigationService.instance.pushDebug();
  }

  void openArtist(
    BuildContext context, {
    required String artistId,
    GenericSimpleArtist? initialArtist,
    String? fallbackName,
    String? source,
  }) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushArtist(
      id: artistId,
      source: source,
    );
  }

  void openShow(
    BuildContext context, {
    required String showId,
    String? source,
  }) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushShow(
      id: showId,
      source: source,
    );
  }

  void openEpisode(
    BuildContext context, {
    required String episodeId,
    String? source,
  }) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushEpisode(
      id: episodeId,
      source: source,
    );
  }

  void openUser(
    BuildContext context, {
    required String userId,
    GenericUser? initialUser,
    AppStyle? style,
    String? source,
  }) {
    _collapseExpandedLibrary(context);
    NavigationService.instance.pushUser(
      id: userId,
      source: source ?? initialUser?.source,
    );
  }

  void openPlaybackContext(
    BuildContext context, {
    required PlaybackContextType contextType,
    required String contextId,
    String? contextName,
    String? source,
  }) {
    if (contextType == PlaybackContextType.artist) {
      openArtist(
        context,
        artistId: contextId,
        fallbackName: contextName,
        source: source,
      );
      return;
    }

    if (contextType == PlaybackContextType.show) {
      openShow(
        context,
        showId: contextId,
        source: source,
      );
      return;
    }

    final type = contextType == PlaybackContextType.album
        ? SharedListType.album
        : SharedListType.playlist;

    openSharedList(
      context,
      id: contextId,
      type: type,
      initialTitle: contextName,
      source: source,
    );
  }

  Future<AudioAlternativeSelection?> openAudioAlternatives(GenericSong track) {
    return NavigationService.instance.pushAudioAlternatives<AudioAlternativeSelection>(track.id);
  }

  Future<void> openFullPlayer() async {
    fullPlayerLyricsMode.value = false;
    fullPlayerDesktopMode.value = FullPlayerDesktopMode.artwork;
    fullPlayerDesktopPreviousMode.value = null;
    if (_isDesktop) {
      await _enterFullPlayerDesktopMode();
    }
    await NavigationService.instance.openPlayer();
  }

  Future<void> closeFullPlayer() async {
    fullPlayerLyricsMode.value = false;
    fullPlayerDesktopMode.value = FullPlayerDesktopMode.artwork;
    fullPlayerDesktopPreviousMode.value = null;
    NavigationService.instance.closePlayer();
    if (_isDesktop) {
      await _exitFullPlayerDesktopMode();
    }
  }

  Future<void> disableFullPlayerDesktopMode() async {
    if (_isDesktop) {
      await _exitFullPlayerDesktopMode();
    }
  }

  Future<void> minimizeWindow() async {
    if (!_isDesktop) return;
    try {
      await windowManager.minimize();

      final minimized = await windowManager.isMinimized();
      if (minimized) {
        return;
      }

      final isFullScreen = await windowManager.isFullScreen();
      if (isFullScreen) {
        await windowManager.setFullScreen(false);
        await windowManager.minimize();
      }
    } catch (_) {}
  }

  Future<void> onFullPlayerPopped() async {
    if (_isDesktop) {
      await _exitFullPlayerDesktopMode();
    }
  }

  void openLyrics() {
    if (NavigationHistory.instance.currentRouteName == '/lyrics') {
      return;
    }
    fullPlayerLyricsMode.value = false;
    fullPlayerDesktopMode.value = FullPlayerDesktopMode.artwork;
    fullPlayerDesktopPreviousMode.value = null;
    NavigationService.instance.pushLyrics();
  }

  void openQueue([BuildContext? context]) {
    final isMobile = isMobilePlatform;
    if (isMobile) {
      final ctx = context ??
          NavigationHistory.instance.navigatorKey.currentContext ??
          NavigationHistory.instance.rootNavigatorKey.currentContext;
      if (ctx != null) {
        showMobileQueueSheet(ctx);
      }
      return;
    }

    if (NavigationHistory.instance.currentRouteName == '/queue') {
      return;
    }
    fullPlayerLyricsMode.value = false;
    fullPlayerDesktopMode.value = FullPlayerDesktopMode.artwork;
    fullPlayerDesktopPreviousMode.value = null;
    NavigationService.instance.pushQueue();
  }
}

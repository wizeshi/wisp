// Copyright © 2026 wizeshi

import 'dart:io';
import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:app_links/app_links.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_service_mpris/audio_service_mpris.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/features/connect/widgets/remote_volume_hud.dart';
import 'package:wisp/services/system/protocol_registrar.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_innertubex_manager/wisp_innertubex_manager.dart';
import 'package:wisp_jvm/wisp_jvm.dart' show JvmDaemonProcess;
import 'package:wisp_newpipe_manager/services/newpipe_daemon_manager.dart';
import 'package:wisp_ytdlp_manager/wisp_ytdlp_manager.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/sidebar_hidden_store.dart';
import 'package:wisp/features/settings/state/shortcut_registry.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/search/state/search_state.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/legal/wisp_licenses.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/cache/playlist_cover_store.dart';
import 'package:wisp/services/audio/blocked_artists_store.dart';
import 'package:wisp/services/audio/sleep_timer_service.dart';
import 'package:wisp/services/notifications/desktop_notification_center.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/services/audio/streaming_server.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';
import 'package:wisp/services/audio/playback_session_store.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/alert/wisp_toast_host.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/core/utils/wisp_scaled_binding.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:go_router/go_router.dart';
import 'package:wisp/features/navigation/router/app_router.dart';
import 'package:wisp/features/navigation/router/navigation_service.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/windows_smtc_artwork_cache_manager.dart';
import 'package:wisp/services/system/windows_taskbar_service.dart';

void main() async {
  debugRepaintRainbowEnabled = false;

  final binding = WispScaledWidgetsBinding.ensureInitialized();
  registerWispThirdPartyLicenses();

  // Initialize resolved UI locale, content region/market, and IANA timezone
  // before cartridges or views begin issuing localized requests.
  await AppLocaleService.instance.initialize();
  final coldBootLocaleChanged =
      await AppLocaleService.instance.consumeContentLocaleChangeFlag();
  if (coldBootLocaleChanged) {
    unawaited(MetadataCacheStore.instance.invalidateLocalizedEntries());
  }

  // Clamp image cache size to prevent unbounded memory growth on desktop
  PaintingBinding.instance.imageCache.maximumSizeBytes = 18 * 1024 * 1024; // 18 MB
  PaintingBinding.instance.imageCache.maximumSize = 80;

  bool isDesktop = isDesktopPlatform;

  final appLinks = AppLinks();

  initializeWindowsCertificates();

  // Initialize Flutter Video Player (FVP) for Linux platform only (Windows uses video_player_win, macOS uses AVFoundation)
  if (Platform.isLinux) {
    fvp.registerWith();
  }

  // Initialize audio_service for system media controls (MPRIS on Linux)
  if (Platform.isLinux) {
    AudioServiceMpris.registerWith();
  }

  // Initialize audio_service for background audio playback
  unawaited(EpisodeProgressStore.instance.initialize());
  unawaited(PlaylistCoverStore.instance.initialize());
  unawaited(BlockedArtistsStore.instance.initialize());
  unawaited(SidebarHiddenStore.instance.initialize());
  unawaited(WispShortcutRegistry.instance.initialize());
  final handler = await AudioService.init(
    builder: () => WispAudioHandler(),
    cacheManager: Platform.isWindows
        ? WindowsSmtcArtworkCacheManager.instance
        : null,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'dev.wizeshi.wisp.channel.audio',
      androidNotificationChannelName: 'wisp',
      androidNotificationChannelDescription: 'Media playback controls',
      androidNotificationIcon: 'drawable/ic_stat_wisp',
      androidNotificationOngoing: false,
      // Keep the service in foreground while paused/loading so Android
      // doesn't block restarting it during delayed stream URL resolution.
      androidStopForegroundOnPause: false,
    ),
  );
  AudioService.asyncError.listen((error) {
    logger.e('[AudioService] Async platform error', error: error);
  });
  final playbackCoordinator = PlaybackCoordinator();
  playbackCoordinator.bindAudioHandler(handler);
  SleepTimerService.instance.bindCoordinator(playbackCoordinator);

  // Initialize window manager with custom titlebar (desktop only)
  if (isDesktopPlatform) {
    final savedScalePercent = await PreferencesProvider.getUiScalePercentStatic();
    binding.setUserScalePercent(savedScalePercent);

    final display =
        binding.platformDispatcher.implicitView?.display ??
        binding.platformDispatcher.displays.firstOrNull;
    final logicalDisplaySize = display != null
        ? logicalDisplaySizeForDisplay(display)
        : Size.zero;
    final autoScale = computeAutoScaleForLogicalDisplaySize(logicalDisplaySize);
    final windowSizes = computeDesktopWindowSizes(logicalDisplaySize, autoScale);

    try {
      await windowManager.ensureInitialized();

      WindowOptions windowOptions = WindowOptions(
        size: windowSizes.initialSize,
        minimumSize: windowSizes.minimumSize,
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.hidden,
      );

      windowManager.waitUntilReadyToShow(windowOptions, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (e) {
      logger.d('[Main] window_manager init failed: $e');
    }
  }

  // Parallelize independent network, cache, and loopback proxy initialization.
  await Future.wait([
    ConnectivityService.instance.initialize().then(
      (_) => AudioCacheManager.instance.initialize(),
    ),
    AudioStreamingProxy.instance.start(),
  ]);

  // Initialize Discord Social SDK service (non-blocking across all platforms)
  unawaited(DiscordService.instance.initialize());

  // Initialize auth source manager first, then metadata, lyrics & scrobbling in parallel.
  await AuthSourceManager.instance.initialize();
  await Future.wait([
    MetadataSourceManager.instance.initialize(),
    LyricsSourceManager.instance.initialize(),
    ScrobbleSourceManager.instance.initialize(),
    HandoffSourceManager.instance.initialize(),
  ]);
  await ScrobbleTrackerService.instance.initialize();

  // Defer non-critical startup work until after the first frame.
  binding.addPostFrameCallback((_) {
    if (isDesktop) {
      unawaited(() async {
        try {
          final isRegistered = await ProtocolRegistrar.isRegistered('wisp');
          if (!isRegistered) {
            await ProtocolRegistrar.register(scheme: 'wisp');
          }
        } catch (e) {
          logger.d('[Main] ProtocolRegistrar deferred init failed: $e');
        }
      }());
    }
    unawaited(ListeningHabitsService.instance.initialize());
  });

  // Install a Flutter framework error handler so we can log full stacks.
  FlutterError.onError = (FlutterErrorDetails details) {
    // Don't know why this happens, but regardless, the app functions normally even
    // with this error being spammed in the console, so let's ignore it for now.
    if (details.exception.toString().contains("RawTooltipState")) {
      return;
    }

    FlutterError.dumpErrorToConsole(details);
    logger.e(
      '[Main] Flutter framework error',
      error: details.exception,
      stackTrace: details.stack,
    );
  };

  // Run the app inside a guarded zone to catch uncaught async errors.
  runZonedGuarded(
    () {
      runApp(
        WispApp(
          audioHandler: handler,
          playbackCoordinator: playbackCoordinator,
          appLinks: appLinks,
        ),
      );
    },
    (error, stack) {
      logger.e('[Main] Uncaught async error', error: error, stackTrace: stack);
      // Also print to stdout to ensure it appears in simple adb/logcat streams
      // ignore: avoid_print
      print('[Main] Uncaught async error: $error');
      // ignore: avoid_print
      print(stack);
    },
  );
}

class WispApp extends StatefulWidget {
  final WispAudioHandler audioHandler;
  final PlaybackCoordinator playbackCoordinator;
  final AppLinks appLinks;

  const WispApp({
    super.key,
    required this.audioHandler,
    required this.playbackCoordinator,
    required this.appLinks,
  });

  @override
  State<WispApp> createState() => _WispAppState();
}

class _WispAppState extends State<WispApp>
    with WindowListener, WidgetsBindingObserver {
  bool _isClosing = false;
  late final PreferencesProvider _preferences;
  late final GoRouter _router;
  late final ValueNotifier<(bool, bool)> _onboardingRefreshNotifier;
  late final VoidCallback _onboardingPrefListener;
  late final VoidCallback _localeListener;
  String _lastContentLocaleSignature =
      AppLocaleService.instance.current.contentLocaleSignature;
  Timer? _metadataPruneTimer;
  StreamSubscription<Uri>? _appLinksSub;
  ConnectSessionProvider? _connectSession;
  Future<void>? _shutdownFuture;
  AppLifecycleListener? _lifecycleListener;

  bool get _isDesktop => isDesktopPlatform;

  @override
  void initState() {
    super.initState();
    _preferences = PreferencesProvider();
    _preferences.addListener(_syncUiScaleToBinding);
    _onboardingRefreshNotifier = ValueNotifier<(bool, bool)>((
      _preferences.isLoaded,
      _preferences.isFirstBootCompleted,
    ));
    _onboardingPrefListener = () {
      final next = (
        _preferences.isLoaded,
        _preferences.isFirstBootCompleted,
      );
      if (_onboardingRefreshNotifier.value != next) {
        _onboardingRefreshNotifier.value = next;
      }
    };
    _preferences.addListener(_onboardingPrefListener);
    WidgetsBinding.instance.addObserver(this);
    _localeListener = () {
      final info = AppLocaleService.instance.current;
      SharedJsRuntime.instance.updateLocale(info);
      final sig = info.contentLocaleSignature;
      if (sig != _lastContentLocaleSignature) {
        _lastContentLocaleSignature = sig;
        // Purge L1 immediately before notifying downstream listeners so views
        // refreshing on the same tick never read stale entries from another locale.
        unawaited(MetadataCacheStore.instance.invalidateLocalizedEntries());
        unawaited(
          AppLocaleService.instance.consumeContentLocaleChangeFlag(
            currentSignature: sig,
          ),
        );
      }
    };
    AppLocaleService.instance.listenable.addListener(_localeListener);
    DiscordService.instance.bindPreferences(_preferences);
    ScrobbleTrackerService.instance.bind(
      audioHandler: widget.audioHandler,
      playbackCoordinator: widget.playbackCoordinator,
      preferences: _preferences,
    );
    WindowsTaskbarService.instance.bindPlayback(
      audioHandler: widget.audioHandler,
      playbackCoordinator: widget.playbackCoordinator,
    );
    _router = AppRouter.createRouter(
      appLinks: widget.appLinks,
      preferences: _preferences,
      refreshListenable: _onboardingRefreshNotifier,
    );
    _initDeepLinkListener();
    _metadataPruneTimer = Timer(const Duration(seconds: 15), () {
      unawaited(MetadataCacheStore.instance.pruneExpired());
    });
    if (_isDesktop) {
      windowManager.addListener(this);
      unawaited(_enablePreventClose());
    }
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _isDesktop ? _handleExitRequested : null,
      onResume: () {
        unawaited(AudioStreamingProxy.instance.ensureRunning());
      },
      onPause: () {
        unawaited(PlaybackSessionStore.instance.flush(syncToDisk: true));
        unawaited(EpisodeProgressStore.instance.flush());
        unawaited(ScrobbleTrackerService.instance.flushOnLifecycle());
        unawaited(AudioStorageService.instance.flush());
      },
      onHide: () {
        unawaited(PlaybackSessionStore.instance.flush(syncToDisk: true));
        unawaited(EpisodeProgressStore.instance.flush());
        unawaited(ScrobbleTrackerService.instance.flushOnLifecycle());
        unawaited(AudioStorageService.instance.flush());
      },
    );
  }

  void _initDeepLinkListener() {
    unawaited(() async {
      try {
        final initialUri = await widget.appLinks.getInitialLink();
        if (initialUri != null && mounted) {
          _handleIncomingDeepLink(initialUri);
        }
      } catch (e) {
        logger.d('[Main] Initial deep link lookup failed: $e');
      }
    }());

    _appLinksSub = widget.appLinks.uriLinkStream.listen(
      _handleIncomingDeepLink,
      onError: (Object error) {
        logger.d('[Main] Deep link stream error: $error');
      },
    );
  }

  void _handleIncomingDeepLink(Uri uri) {
    final location = AppRouter.resolveDeepLinkLocation(uri);
    if (location == null || !mounted) return;
    logger.i('[Main] Handling deep link "$uri" -> "$location"');
    _router.go(location);
  }

  Future<void> _enablePreventClose() async {
    try {
      await windowManager.setPreventClose(true);
    } catch (e) {
      logger.d('[Main] windowManager.setPreventClose(true) failed: $e');
    }
  }

  (ColorScheme?, AppStyle)? _lastLightThemeKey;
  ThemeData? _cachedLightTheme;
  (ColorScheme?, AppStyle)? _lastDarkThemeKey;
  ThemeData? _cachedDarkTheme;
  ThemeData? _lastM3eSourceTheme;
  M3EThemeData? _cachedM3eTheme;

  void _syncUiScaleToBinding() {
    WispScaledWidgetsBinding.maybeInstance?.setUserScalePercent(
      _preferences.uiScalePercent,
    );
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    AppLocaleService.instance.handleSystemLocalesChanged(locales);
  }

  @override
  void dispose() {
    _appLinksSub?.cancel();
    _appLinksSub = null;
    _metadataPruneTimer?.cancel();
    _lifecycleListener?.dispose();
    AppLocaleService.instance.listenable.removeListener(_localeListener);
    WidgetsBinding.instance.removeObserver(this);
    _preferences.removeListener(_syncUiScaleToBinding);
    _preferences.removeListener(_onboardingPrefListener);
    _onboardingRefreshNotifier.dispose();
    NavigationService.instance.dispose();
    _router.dispose();
    _preferences.dispose();
    if (_isDesktop) {
      windowManager.removeListener(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      unawaited(
        CartridgesRepositoryService.instance.checkForUpdates(
          preferences: _preferences,
        ),
      );
    }
  }

  @override
  void onWindowClose() {
    if (_isClosing) return;
    _isClosing = true;
    unawaited(_shutdownAndDestroy());
  }

  Future<AppExitResponse> _handleExitRequested() async {
    _isClosing = true;
    await _runShutdownOnce().timeout(
      const Duration(seconds: 3),
      onTimeout: () {},
    );
    return AppExitResponse.exit;
  }

  Future<void> _shutdownAndDestroy() async {
    try {
      await windowManager.hide();
    } catch (_) {}
    try {
      await _runShutdownOnce().timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    } finally {
      try {
        await windowManager.setPreventClose(false);
      } catch (_) {}
      try {
        await windowManager.destroy();
      } catch (_) {
        exit(0);
      }
    }
  }

  Future<void> _runShutdownOnce() {
    return _shutdownFuture ??= _shutdown();
  }

  Future<void> _safeStep(
    String name,
    FutureOr<void> Function() step, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final watch = Stopwatch()..start();
    try {
      await Future<void>.sync(step).timeout(timeout);
      if (name != 'logger' && watch.elapsedMilliseconds > 300) {
        logger.w(
          '[Main] Shutdown step "$name" took ${watch.elapsedMilliseconds}ms',
        );
      }
    } catch (error, stackTrace) {
      logger.e(
        '[Main] Shutdown step "$name" failed after ${watch.elapsedMilliseconds}ms',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _shutdown() async {
    final totalWatch = Stopwatch()..start();

    await Future.wait([
      _safeStep(
        'scrobbleFlush',
        () => ScrobbleTrackerService.instance.flushOnLifecycle(),
        timeout: const Duration(milliseconds: 1200),
      ),
      _safeStep(
        'audioHandler',
        () => widget.audioHandler.shutdown(),
        timeout: const Duration(milliseconds: 1500),
      ),
      if (_connectSession != null)
        _safeStep(
          'connectSession',
          () => _connectSession!.shutdown(),
          timeout: const Duration(milliseconds: 1000),
        ),
      _safeStep(
        'streamingProxy',
        () => AudioStreamingProxy.instance.stop(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'innerTubeX',
        () => InnerTubeXBackend.instance.shutdown(),
        timeout: const Duration(milliseconds: 1500),
      ),
      _safeStep(
        'newPipe',
        () => NewPipeDaemonManager.instance.shutdown(),
        timeout: const Duration(milliseconds: 1500),
      ),
      _safeStep(
        'ytDlp',
        () => WispYtdlpManager.instance.dispose(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'discord',
        () => DiscordService.instance.dispose(),
        timeout: const Duration(milliseconds: 500),
      ),
    ]);

    await Future.wait([
      _safeStep(
        'playbackSessionStore',
        () => PlaybackSessionStore.instance.flush(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'episodeProgressStore',
        () => EpisodeProgressStore.instance.flush(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'audioMappingStore',
        () => AudioMappingStore.instance.flush(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'audioStorageFlush',
        () => AudioCacheManager.instance.storage.flush(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'listeningHabitsFlush',
        () => ListeningHabitsService.instance.flush(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'metadataCacheIndexFlush',
        () => MetadataCacheStore.instance.flushIndex(),
        timeout: const Duration(milliseconds: 500),
      ),
      _safeStep(
        'jvmDaemons',
        () => JvmDaemonProcess.shutdownAll(
          timeout: const Duration(milliseconds: 500),
        ),
        timeout: const Duration(milliseconds: 800),
      ),
    ]);

    await Future.wait([
      _safeStep('audioCache', () => AudioCacheManager.instance.dispose()),
      _safeStep('connectivity', () => ConnectivityService.instance.dispose()),
      _safeStep('appFocus', () => AppFocusService.instance.dispose()),
      _safeStep(
        'windowsTaskbar',
        () => WindowsTaskbarService.instance.dispose(),
      ),
      _safeStep(
        'authSourceManager',
        () => AuthSourceManager.instance.dispose(),
      ),
      _safeStep(
        'audioSourceManager',
        () => AudioSourceManager.instance.dispose(),
      ),
      _safeStep(
        'metadataSourceManager',
        () => MetadataSourceManager.instance.dispose(),
      ),
      _safeStep(
        'lyricsSourceManager',
        () => LyricsSourceManager.instance.dispose(),
      ),
      _safeStep(
        'scrobbleTracker',
        () => ScrobbleTrackerService.instance.dispose(),
      ),
      _safeStep(
        'scrobbleSourceManager',
        () => ScrobbleSourceManager.instance.dispose(),
      ),
      _safeStep(
        'handoffSourceManager',
        () => HandoffSourceManager.instance.dispose(),
      ),
    ]);

    await Future.wait([
      _safeStep('sharedJsRuntime', () => SharedJsRuntime.instance.dispose()),
      _safeStep(
        'wasmCipherWorkers',
        () => AudioStreamingProxy.instance.disposeWasmWorkers(),
      ),
      _safeStep(
        'appHttpClient',
        () => AppHttpClient.instance.close(force: true),
      ),
    ]);

    logger.i('[Main] Shutdown completed in ${totalWatch.elapsedMilliseconds}ms');
    await _safeStep(
      'logger',
      () => logger.close(),
      timeout: const Duration(milliseconds: 500),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // Providers for various services and state management
        ChangeNotifierProvider(create: (_) => YouTubeMetadataCartridge()),

        ChangeNotifierProvider(create: (_) => LyricsCartridge()),

        ChangeNotifierProvider.value(value: AuthSourceManager.instance),
        ChangeNotifierProvider.value(value: AudioSourceManager.instance),
        ChangeNotifierProvider.value(value: ScrobbleSourceManager.instance),
        ChangeNotifierProvider.value(value: ScrobbleTrackerService.instance),
        ChangeNotifierProvider.value(value: HandoffSourceManager.instance),

        ChangeNotifierProvider(create: (_) => LocalPlaylistState()),

        ChangeNotifierProvider.value(value: _preferences),
        ChangeNotifierProxyProvider2<
          YouTubeMetadataCartridge,
          PreferencesProvider,
          MetadataManager
        >(
          create: (ctx) {
            final m = MetadataManager(
              youtubeCartridge: Platform.isIOS
                  ? null
                  : ctx.read<YouTubeMetadataCartridge>(),
              preferences: ctx.read<PreferencesProvider>(),
            );
            ListeningHabitsService.instance.bindMetadataManager(m);
            widget.audioHandler.bindMetadataManager(m);
            WindowsTaskbarService.instance.bindMetadataManager(m);
            return m;
          },
          update: (_, youtube, preferences, manager) {
            final m =
                manager ??
                MetadataManager(
                  youtubeCartridge: Platform.isIOS ? null : youtube,
                  preferences: preferences,
                );
            m.bindPreferences(preferences);
            ListeningHabitsService.instance.bindMetadataManager(m);
            widget.audioHandler.bindMetadataManager(m);
            WindowsTaskbarService.instance.bindMetadataManager(m);
            return m;
          },
        ),

        ChangeNotifierProvider(create: (_) => LibraryFolderState()),

        ChangeNotifierProxyProvider3<
          MetadataManager,
          LocalPlaylistState,
          LibraryFolderState,
          LibraryState
        >(
          create: (_) => LibraryState(),
          update: (_, metadata, local, folderState, library) {
            final state = library ?? LibraryState();
            state.bind(
              metadataManager: metadata,
              localPlaylistState: local,
              folderState: folderState,
            );
            return state;
          },
        ),

        ChangeNotifierProxyProvider4<
          MetadataManager,
          LibraryState,
          LibraryFolderState,
          LocalPlaylistState,
          LibraryWriteCoordinator
        >(
          create: (_) => LibraryWriteCoordinator(),
          update: (_, metadata, library, folderState, local, coordinator) {
            final c = coordinator ?? LibraryWriteCoordinator();
            c.bind(
              metadataManager: metadata,
              libraryState: library,
              folderState: folderState,
              localPlaylistState: local,
            );
            return c;
          },
        ),

        ChangeNotifierProvider.value(value: PlaylistCoverStore.instance),
        ChangeNotifierProvider.value(value: BlockedArtistsStore.instance),
        ChangeNotifierProvider.value(value: SleepTimerService.instance),
        ChangeNotifierProvider.value(value: SidebarHiddenStore.instance),
        ChangeNotifierProvider.value(value: WispShortcutRegistry.instance),

        ChangeNotifierProvider.value(value: widget.audioHandler),
        ChangeNotifierProvider.value(value: widget.playbackCoordinator),
        ChangeNotifierProvider.value(value: ListeningHabitsService.instance),

        ChangeNotifierProxyProvider<WispAudioHandler, CoverArtPaletteProvider>(
          create: (_) => CoverArtPaletteProvider(),
          update: (_, player, palette) {
            final provider = palette ?? CoverArtPaletteProvider();
            provider.updateForTrack(player.currentTrack);
            return provider;
          },
        ),

        ChangeNotifierProxyProvider4<
          WispAudioHandler,
          PlaybackCoordinator,
          PreferencesProvider,
          MetadataManager,
          ConnectSessionProvider
        >(
          create: (_) {
            final provider = ConnectSessionProvider();
            _connectSession = provider;
            return provider;
          },
          update: (_, audio, playback, preferences, metadata, connect) {
            final provider = connect ?? ConnectSessionProvider();
            _connectSession = provider;
            provider.bindPreferencesProvider(preferences);
            provider.bindAudioHandler(audio);
            provider.bindPlaybackCoordinator(playback);
            provider.bindMetadataManager(metadata);
            provider.bindHandoffSourceManager(HandoffSourceManager.instance);
            return provider;
          },
        ),
        ChangeNotifierProxyProvider5<
          MetadataManager,
          PreferencesProvider,
          WispAudioHandler,
          PlaybackCoordinator,
          ConnectSessionProvider,
          DJSessionController
        >(
          create: (_) => DJSessionController(),
          update: (_, metadata, preferences, audio, coordinator, connect, dj) {
            final controller = dj ?? DJSessionController();
            controller.bind(
              metadataManager: metadata,
              preferences: preferences,
              audioHandler: audio,
              coordinator: coordinator,
            );
            connect.bindOnTransferredDJContext(
              controller.attachTransferredDJContext,
            );
            return controller;
          },
        ),
        ChangeNotifierProvider(create: (_) => SearchState()),
        ChangeNotifierProvider(create: (_) => NavigationState()),
        ChangeNotifierProvider.value(value: DesktopNotificationCenter.instance),
        ChangeNotifierProvider.value(value: DiscordService.instance),
      ],
      child: Selector2<
        CoverArtPaletteProvider,
        PreferencesProvider,
        ({
          ColorScheme? lightPalette,
          ColorScheme? darkPalette,
          AppStyle style,
          ThemeMode themeMode,
        })
      >(
        selector: (_, palette, preferences) {
          final mode = preferences.themeMode;
          return (
            lightPalette: mode == ThemeMode.dark ? null : palette.lightPalette,
            darkPalette: mode == ThemeMode.light ? null : palette.darkPalette,
            style: preferences.style,
            themeMode: mode,
          );
        },
        builder: (context, themeSlice, child) {
          final lightKey = (themeSlice.lightPalette, themeSlice.style);
          if (_lastLightThemeKey != lightKey || _cachedLightTheme == null) {
            _lastLightThemeKey = lightKey;
            _cachedLightTheme = AppTheme.light(
              paletteOverride: themeSlice.lightPalette,
              appStyle: themeSlice.style,
            );
          }
          final darkKey = (themeSlice.darkPalette, themeSlice.style);
          if (_lastDarkThemeKey != darkKey || _cachedDarkTheme == null) {
            _lastDarkThemeKey = darkKey;
            _cachedDarkTheme = AppTheme.dark(
              paletteOverride: themeSlice.darkPalette,
              appStyle: themeSlice.style,
            );
          }

          return ValueListenableBuilder<WispLocaleInfo>(
            valueListenable: AppLocaleService.instance.listenable,
            builder: (context, localeInfo, _) {
              return MaterialApp.router(
                routerConfig: _router,
                title: 'wisp',
                locale: localeInfo.uiLocale,
                supportedLocales: AppLocaleService.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                scrollBehavior: const DesktopSmoothScrollBehavior(),
            builder: (context, child) {
              final currentTheme = Theme.of(context);
              final isDark = currentTheme.brightness == Brightness.dark;
              final overlayStyle = SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness:
                    isDark ? Brightness.light : Brightness.dark,
                statusBarBrightness:
                    isDark ? Brightness.dark : Brightness.light,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarIconBrightness:
                    isDark ? Brightness.light : Brightness.dark,
              );
              final uiScalePercent = context.select<PreferencesProvider, int>(
                (prefs) => prefs.uiScalePercent,
              );
              final view = View.maybeOf(context);
              final autoScale = (isDesktopPlatform && view != null)
                  ? computeAutoScaleForDisplay(view.display)
                  : 1.0;
              final effectiveScale = computeEffectiveUiScale(
                autoScale: autoScale,
                userScalePercent: uiScalePercent,
                enabled: isDesktopPlatform,
              );
              final rawMediaQuery = MediaQuery.of(context);
              final effectiveMediaQuery = isDesktopPlatform
                  ? scaleMediaQueryData(rawMediaQuery, effectiveScale)
                  : rawMediaQuery;

              final toastHost = WispToastHost(
                child: isDesktopPlatform
                    ? (child ?? const SizedBox.shrink())
                    : Stack(
                        children: [
                          child ?? const SizedBox.shrink(),
                          const RemoteVolumeHudOverlay(),
                        ],
                      ),
              );
              Widget themedChild = toastHost;
              if (themeSlice.style == AppStyle.Original) {
                if (!identical(_lastM3eSourceTheme, currentTheme) ||
                    _cachedM3eTheme == null) {
                  _lastM3eSourceTheme = currentTheme;
                  _cachedM3eTheme = M3EThemeData.fromMaterial(currentTheme);
                }
                themedChild = M3EInheritedTheme(
                  data: _cachedM3eTheme!,
                  child: toastHost,
                );
              }

              return WispUiScaleScope(
                effectiveScale: effectiveScale,
                autoScale: autoScale,
                userScalePercent: uiScalePercent,
                child: MediaQuery(
                  data: effectiveMediaQuery,
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: overlayStyle,
                    child: themedChild,
                  ),
                ),
              );
            },
                theme: _cachedLightTheme!,
                darkTheme: _cachedDarkTheme!,
                themeMode: themeSlice.themeMode,
              );
            },
          );
        },
      ),
    );
  }
}

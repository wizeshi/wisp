// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

import 'home_view_data.dart';
import '../list/view.dart' show SharedListType;
import 'desktop/spotify.dart';
import 'desktop/apple_music.dart';
import 'desktop/original.dart';
import 'mobile/spotify.dart';
import 'mobile/apple_music.dart';
import 'mobile/original.dart';

class HomePage extends StatefulWidget {
  final ValueListenable<int>? refreshSignal;

  const HomePage({super.key, this.refreshSignal});

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isFetchingData = false;
  final ScrollController _scrollController = ScrollController();
  Map<String, List<dynamic>> _homeSections = {};

  late final MetadataManager _metadataManager;
  bool _wasAuthenticated = false;
  VoidCallback? _refreshListener;
  int _lastRefreshTick = 0;
  bool _restoredScrollOffset = false;

  @override
  void initState() {
    super.initState();
    _metadataManager = context.read<MetadataManager>();
    _wasAuthenticated = _metadataManager.isAuthenticated;
    _metadataManager.addListener(_handleAuthChange);

    final refreshSignal = widget.refreshSignal;
    if (refreshSignal != null) {
      _lastRefreshTick = refreshSignal.value;
      _refreshListener = () {
        if (!mounted) return;
        if (refreshSignal.value == _lastRefreshTick) return;
        _lastRefreshTick = refreshSignal.value;
        refresh();
      };
      refreshSignal.addListener(_refreshListener!);
    }

    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        _loadData();
      }
    });
  }

  @override
  void dispose() {
    _metadataManager.removeListener(_handleAuthChange);
    if (_refreshListener != null) {
      widget.refreshSignal?.removeListener(_refreshListener!);
    }
    if (_scrollController.hasClients) {
      NavigationHistory.instance.saveScrollOffset('home', _scrollController.offset);
    }
    _scrollController.dispose();
    super.dispose();
  }

  void _handleAuthChange() {
    final isAuthenticated = _metadataManager.isAuthenticated;
    if (isAuthenticated && !_wasAuthenticated) {
      _wasAuthenticated = true;
      _loadData();
    } else if (!isAuthenticated && _wasAuthenticated) {
      _wasAuthenticated = false;
      if (mounted) {
        setState(() {
          _homeSections = {};
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadData({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (_isFetchingData) return;
    _isFetchingData = true;

    try {
      final metadataManager = context.read<MetadataManager>();
      if (!metadataManager.hasEnabledCartridges ||
          !metadataManager.hasCapability(MetadataCapability.home)) {
        if (mounted) {
          setState(() => _isLoading = false);
        }
        return;
      }
      final hasData = _homeSections.isNotEmpty;

      if (mounted) {
        if (!hasData) {
          setState(() => _isLoading = true);
        } else {
          setState(() => _isRefreshing = true);
        }
      }

      if (!metadataManager.isAuthenticated) {
        await metadataManager.checkAuthState();
      }

      if (!metadataManager.isAuthenticated) {
        if (mounted) {
          setState(() {
            _homeSections = {};
            _isLoading = false;
          });
        }
        return;
      }

      if (_homeSections.isEmpty) {
        try {
          final cachedHome = await metadataManager.getUserHome(
            policy: MetadataFetchPolicy.cacheFirst,
          );
          if (cachedHome != null && mounted) {
            setState(() {
              _homeSections = _sanitizeHomeSections(cachedHome.sections);
              _isLoading = false;
            });
            _restoreScrollOffsetIfNeeded();
          }
        } catch (_) {}
      }

      final isOnline = await ConnectivityService.instance.checkOnline();
      if (!isOnline) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _isRefreshing = false;
          });
        }
        return;
      }

      final userHome = await metadataManager.getUserHome(
            policy: policy,
          ) ??
          const GenericHome(sections: {});

      if (mounted) {
        setState(() {
          _homeSections = _sanitizeHomeSections(userHome.sections);
          _isLoading = false;
          _isRefreshing = false;
        });
        _restoreScrollOffsetIfNeeded();
      }
    } catch (e) {
      logger.e('[Views/Home] Failed to load data', error: e);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
        context.showErrorAlert('Failed to load data: $e');
      }
    } finally {
      _isFetchingData = false;
    }
  }

  Future<void> refresh({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) {
    return _loadData(policy: policy);
  }

  void _restoreScrollOffsetIfNeeded() {
    if (_restoredScrollOffset) return;
    final saved = NavigationHistory.instance.getScrollOffset('home');
    if (saved != null && saved > 0) {
      _restoredScrollOffset = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(
          saved.clamp(0.0, _scrollController.position.maxScrollExtent),
        );
      });
    }
  }

  static const Set<String> _unknownHomeTitles = {
    'unknown playlist',
    'unknown artist',
    'unknown album',
  };

  Map<String, List<dynamic>> _sanitizeHomeSections(
    Map<String, List<dynamic>> sections,
  ) {
    final sanitized = <String, List<dynamic>>{};
    sections.forEach((key, items) {
      final filtered = <dynamic>[];
      for (final item in items) {
        if (_isUnknownHomeItem(item)) continue;
        filtered.add(item);
      }
      if (filtered.isNotEmpty) {
        sanitized[key] = filtered;
      }
    });
    return sanitized;
  }

  bool _isUnknownHomeItem(dynamic item) {
    final title = switch (item) {
      GenericPlaylist(:final title) => title,
      GenericAlbum(:final title) => title,
      GenericSimpleArtist(:final name) => name,
      _ => null,
    };
    return title != null &&
        _unknownHomeTitles.contains(title.trim().toLowerCase());
  }

  String _getRandomGreeting() {
    final userName = _metadataManager.userDisplayName ?? 'user';
    final hour = DateTime.now().hour;
    String timeOfDay;
    if (hour >= 5 && hour < 12) {
      timeOfDay = 'morning';
    } else if (hour >= 12 && hour < 18) {
      timeOfDay = 'afternoon';
    } else if (hour >= 18 && hour < 22) {
      timeOfDay = 'evening';
    } else {
      timeOfDay = 'night';
    }

    final greetings = [
      'Good $timeOfDay, $userName',
      'Heya, $userName!',
      'Great to see you again!',
      'Welcome back!',
      'Missed you!',
    ];

    final now = DateTime.now();
    final seed = now.year * 10000 + now.month * 100 + now.day;
    final random = Random(seed);
    return greetings[random.nextInt(greetings.length)];
  }

  @override
  Widget build(BuildContext context) {
    final hasEnabledCartridges = context.select<MetadataManager, bool>(
      (m) => m.hasEnabledCartridges,
    );
    if (!hasEnabledCartridges) {
      return const CartridgeDisabledState(
        message: 'No metadata cartridge is enabled.',
      );
    }

    final supportsHome = context.select<MetadataManager, bool>(
      (m) => m.hasCapability(MetadataCapability.home),
    );
    if (!supportsHome) {
      return _buildUnsupportedHomeView();
    }

    final bool isDesktop = isDesktopPlatform;
    final isAuthenticated = context.select<MetadataManager, bool>(
      (metadata) => metadata.isAuthenticated,
    );
    if (!isAuthenticated) {
      return _buildUnauthenticatedView();
    }

    context.select<LibraryState, String>(
      (s) =>
          '${s.playlists.map((p) => '${p.id}:${p.title}').join(',')}|${s.albums.length}|${s.artists.length}',
    );
    final libraryState = context.read<LibraryState>();
    final savedAlbums = libraryState.albums;
    final savedPlaylists = libraryState.playlists;
    final followedArtists = libraryState.artists;

    final hasData = savedAlbums.isNotEmpty ||
        savedPlaylists.isNotEmpty ||
        _homeSections.isNotEmpty;

    if (_isLoading && !hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final data = HomeViewData(
      isLoading: _isLoading,
      isRefreshing: _isRefreshing,
      savedAlbums: savedAlbums,
      savedPlaylists: savedPlaylists,
      followedArtists: followedArtists,
      homeSections: _homeSections,
      greeting: _getRandomGreeting(),
      scrollController: _scrollController,
      hasEnabledCartridges: hasEnabledCartridges,
      supportsHome: supportsHome,
      isAuthenticated: isAuthenticated,
      activeCartridgeName:
          context.read<MetadataManager>().activeCatalogCartridge?.displayName ??
              'music service',
    );

    final actions = HomeViewActions(
      onRefresh: () => refresh(),
      onPlaylistTap: (p) => AppNavigation.instance.openSharedList(
        context,
        id: p.id,
        type: SharedListType.playlist,
        initialTitle: p.title,
        initialThumbnailUrl: p.thumbnailUrl,
        source: p.source,
      ),
      onAlbumTap: (a) => AppNavigation.instance.openSharedList(
        context,
        id: a.id,
        type: SharedListType.album,
        initialTitle: a.title,
        initialThumbnailUrl: a.thumbnailUrl,
        source: a.source,
      ),
      onArtistTap: (a) => AppNavigation.instance.openArtist(
        context,
        artistId: a.id,
        initialArtist: a,
        source: a.source,
      ),
      onItemTap: (item) => AppNavigation.instance.openLibraryItem(context, item),
      onPlaySong: (song) async {
        final coordinator = context.read<PlaybackCoordinator>();
        await coordinator.setQueue([song], startIndex: 0, play: true);
      },
      onShowTrackMenu: (song) {
        EntityContextMenus.showTrackMenu(context, track: song);
      },
      onOpenSearch: () => AppNavigation.instance.goSearch(),
      onOpenSettings: () => AppNavigation.instance.openSettings(),
      onOpenDJ: () => AppNavigation.instance.navigateToDJView(context),
      onOpenDebug: () => AppNavigation.instance.openDebug(context),
    );

    final style = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );

    final styleView = isDesktop
        ? switch (style) {
            AppStyle.AppleMusic =>
              DesktopAppleMusicHome(data: data, actions: actions),
            AppStyle.Original =>
              DesktopOriginalHome(data: data, actions: actions),
            AppStyle.Spotify =>
              DesktopSpotifyHome(data: data, actions: actions),
          }
        : switch (style) {
            AppStyle.AppleMusic =>
              MobileAppleMusicHome(data: data, actions: actions),
            AppStyle.Original =>
              MobileOriginalHome(data: data, actions: actions),
            AppStyle.Spotify =>
              MobileSpotifyHome(data: data, actions: actions),
          };
    final content = isDesktop
        ? styleView
        : RefreshIndicator(onRefresh: () => refresh(), child: styleView);

    return Stack(
      children: [
        content,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _isRefreshing ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 200),
              child: SizedBox(
                height: 2,
                child: LinearProgressIndicator(
                  backgroundColor: Colors.transparent,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUnsupportedHomeView() {
    final activeCartridge =
        context.read<MetadataManager>().activeCatalogCartridge;
    final cartridgeName = activeCartridge?.displayName ?? 'The active cartridge';
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Symbols.music_note_rounded,
              size: 64,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              'Home feed not supported',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '$cartridgeName does not support a personalized home feed. You can still search for and play tracks, or switch your primary metadata cartridge in Settings.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                GenericFilledButton.icon(
                  onPressed: () => AppNavigation.instance.goSearch(),
                  icon: const Icon(Symbols.search_rounded),
                  label: const Text('Go to Search'),
                ),
                GenericOutlinedButton.icon(
                  onPressed: () => AppNavigation.instance.openSettings(),
                  icon: const Icon(Symbols.settings_rounded),
                  label: const Text('Open Settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnauthenticatedView() {
    final theme = Theme.of(context);
    final cartridgeName =
        context.read<MetadataManager>().activeCatalogCartridge?.displayName ??
            'music service';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Symbols.music_note_rounded,
              size: 64,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              'Not connected to $cartridgeName',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Sign in to $cartridgeName in Settings to view your personalized home feed.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            GenericFilledButton.icon(
              onPressed: () => AppNavigation.instance.openSettings(),
              icon: const Icon(Symbols.settings_rounded),
              label: const Text('Open Settings'),
            ),
          ],
        ),
      ),
    );
  }
}


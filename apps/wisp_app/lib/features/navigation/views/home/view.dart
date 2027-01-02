// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:wisp/shared/widgets/cartridges/cartridge_selector.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

import 'home_view_data.dart';
import 'home_widgets.dart';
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
  final ScrollController _scrollController = ScrollController();
  Map<String, List<dynamic>> _homeSections = {};

  late final MetadataManager _metadataManager;
  bool _wasAuthenticated = false;
  VoidCallback? _refreshListener;
  VoidCallback? _localeListener;
  static const String _prefsKeySelectedCartridge = 'selected_cartridge_home';

  String _lastContentLocaleSignature =
      AppLocaleService.instance.current.contentLocaleSignature;
  int _lastRefreshTick = 0;
  bool _restoredScrollOffset = false;
  String? _selectedCartridgeId;
  int _loadSequence = 0;

  List<MetadataCartridge> _homeCartridges(MetadataManager manager) =>
      manager.getCartridgesWithCapability(MetadataCapability.home);

  String _resolveHomeCartridgeId(MetadataManager manager) {
    final cartridges = _homeCartridges(manager);
    final saved = _selectedCartridgeId;
    if (saved != null &&
        cartridges.any((c) => c.cartridgeId.toLowerCase() == saved)) {
      return saved;
    }
    if (cartridges.isNotEmpty) {
      return cartridges.first.cartridgeId.toLowerCase();
    }
    return manager.activeCatalogCartridge?.cartridgeId.toLowerCase() ?? '';
  }

  void _selectHomeCartridge(String cartridgeId) {
    final clean = cartridgeId.trim().toLowerCase();
    if (_selectedCartridgeId == clean) return;
    setState(() {
      _selectedCartridgeId = clean;
      _homeSections = {};
      _isLoading = true;
      _isRefreshing = false;
    });
    _wasAuthenticated = _metadataManager.isAuthenticatedFor(cartridgeId: clean);
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_prefsKeySelectedCartridge, clean))
        .catchError((_) => false);
    unawaited(_loadData(policy: MetadataFetchPolicy.refreshIfExpired));
  }

  Widget? _buildCartridgeSelector(MetadataManager manager) {
    final cartridges = _homeCartridges(manager);
    if (cartridges.length <= 1) return null;
    final selectedId = _resolveHomeCartridgeId(manager);
    return CartridgeSelector(
      cartridges: cartridges,
      selectedId: selectedId,
      compact: true,
      onChanged: _selectHomeCartridge,
    );
  }

  @override
  void initState() {
    super.initState();
    _metadataManager = context.read<MetadataManager>();
    final initialId = _resolveHomeCartridgeId(_metadataManager);
    _wasAuthenticated = initialId.isNotEmpty
        ? _metadataManager.isAuthenticatedFor(cartridgeId: initialId)
        : _metadataManager.isAuthenticated;
    _metadataManager.addListener(_handleAuthChange);
    _localeListener = () {
      if (!mounted) return;
      final nextSig = AppLocaleService.instance.current.contentLocaleSignature;
      if (nextSig == _lastContentLocaleSignature) return;
      _lastContentLocaleSignature = nextSig;
      refresh();
    };
    AppLocaleService.instance.listenable.addListener(_localeListener!);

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

    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final saved = prefs.getString(_prefsKeySelectedCartridge);
        if (mounted && saved != null && saved.trim().isNotEmpty) {
          _selectedCartridgeId = saved.trim().toLowerCase();
          final targetId = _resolveHomeCartridgeId(_metadataManager);
          _wasAuthenticated = targetId.isNotEmpty
              ? _metadataManager.isAuthenticatedFor(cartridgeId: targetId)
              : _metadataManager.isAuthenticated;
        }
      } catch (_) {}
      if (mounted) {
        await _loadData();
      }
    }());
  }

  @override
  void dispose() {
    _metadataManager.removeListener(_handleAuthChange);
    if (_localeListener != null) {
      AppLocaleService.instance.listenable.removeListener(_localeListener!);
    }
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
    final targetId = _resolveHomeCartridgeId(_metadataManager);
    final isAuthenticated = targetId.isNotEmpty
        ? _metadataManager.isAuthenticatedFor(cartridgeId: targetId)
        : _metadataManager.isAuthenticated;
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
    final requestSeq = ++_loadSequence;

    try {
      final metadataManager = context.read<MetadataManager>();
      if (!metadataManager.hasEnabledCartridges ||
          !metadataManager.hasAnyCapability(MetadataCapability.home)) {
        if (mounted && requestSeq == _loadSequence) {
          setState(() => _isLoading = false);
        }
        return;
      }
      final targetCartridgeId = _resolveHomeCartridgeId(metadataManager);
      if (targetCartridgeId.isEmpty) {
        if (mounted && requestSeq == _loadSequence) {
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

      if (!metadataManager.isAuthenticatedFor(cartridgeId: targetCartridgeId)) {
        await metadataManager.checkAuthState(cartridgeId: targetCartridgeId);
      }
      if (requestSeq != _loadSequence) return;

      if (!metadataManager.isAuthenticatedFor(cartridgeId: targetCartridgeId)) {
        if (mounted) {
          setState(() {
            _homeSections = {};
            _isLoading = false;
            _isRefreshing = false;
          });
        }
        return;
      }

      if (_homeSections.isEmpty) {
        try {
          final cachedHome = await metadataManager.getUserHome(
            cartridgeId: targetCartridgeId,
            policy: MetadataFetchPolicy.cacheFirst,
          );
          if (requestSeq != _loadSequence) return;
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
      if (requestSeq != _loadSequence) return;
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
            cartridgeId: targetCartridgeId,
            policy: policy,
          ) ??
          const GenericHome(sections: {});
      if (requestSeq != _loadSequence) return;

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
        context.showErrorAlert(context.l10n.homeFailedToLoad('$e'));
      }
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
        if (!isRenderableHomeItem(item)) continue;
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

  String _getRandomGreeting(BuildContext context, {String? cartridgeId}) {
    final l10n = context.l10n;
    final userName =
        _metadataManager.userDisplayNameFor(cartridgeId) ??
        l10n.homeGreetingUserFallback;
    final hour = DateTime.now().hour;
    final String timeGreeting;
    if (hour >= 5 && hour < 12) {
      timeGreeting = l10n.homeGreetingMorning(userName);
    } else if (hour >= 12 && hour < 18) {
      timeGreeting = l10n.homeGreetingAfternoon(userName);
    } else if (hour >= 18 && hour < 22) {
      timeGreeting = l10n.homeGreetingEvening(userName);
    } else {
      timeGreeting = l10n.homeGreetingNight(userName);
    }

    final greetings = [
      timeGreeting,
      l10n.homeGreetingHeya(userName),
      l10n.homeGreetingGreatToSeeYou,
      l10n.homeGreetingWelcomeBack,
      l10n.homeGreetingMissedYou,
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
      return CartridgeDisabledState(
        message: context.l10n.homeNoMetadataCartridge,
      );
    }

    final supportsHome = context.select<MetadataManager, bool>(
      (m) => m.hasAnyCapability(MetadataCapability.home),
    );
    if (!supportsHome) {
      return _buildUnsupportedHomeView();
    }

    context.select<MetadataManager, String>(
      (m) => _homeCartridges(m).map((c) => c.cartridgeId.toLowerCase()).join(','),
    );
    final metadataManager = context.read<MetadataManager>();
    final targetCartridgeId = _resolveHomeCartridgeId(metadataManager);

    final bool isDesktop = isDesktopPlatform;
    final isAuthenticated = context.select<MetadataManager, bool>(
      (metadata) => targetCartridgeId.isNotEmpty
          ? metadata.isAuthenticatedFor(cartridgeId: targetCartridgeId)
          : metadata.isAuthenticated,
    );
    if (!isAuthenticated) {
      return _buildUnauthenticatedView();
    }

    context.select<LibraryState, String>(
      (s) =>
          '${s.playlists.map((p) => '${p.id}:${p.title}').join(',')}|${s.albums.length}|${s.artists.length}',
    );
    final libraryState = context.read<LibraryState>();
    // Scope quick tiles to Home's selected cartridge so sources never mix.
    final savedAlbums = libraryState.albums
        .where(
          (a) =>
              targetCartridgeId.isEmpty ||
              a.source.toLowerCase() == targetCartridgeId,
        )
        .toList(growable: false);
    final savedPlaylists = libraryState.playlists
        .where(
          (p) =>
              targetCartridgeId.isEmpty ||
              p.source.toLowerCase() == targetCartridgeId,
        )
        .toList(growable: false);

    final hasData = savedAlbums.isNotEmpty ||
        savedPlaylists.isNotEmpty ||
        _homeSections.isNotEmpty;

    if (_isLoading && !hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final data = HomeViewData(
      savedAlbums: savedAlbums,
      savedPlaylists: savedPlaylists,
      homeSections: _homeSections,
      greeting: _getRandomGreeting(context, cartridgeId: targetCartridgeId),
      scrollController: _scrollController,
      cartridgeSelector: _buildCartridgeSelector(metadataManager),
    );

    final actions = HomeViewActions(
      onPlaySong: (song) async {
        final coordinator = context.read<PlaybackCoordinator>();
        await coordinator.setQueue([song], startIndex: 0, play: true);
      },
      onShowTrackMenu: (song) {
        EntityContextMenus.showTrackMenu(context, track: song);
      },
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
        if (_isRefreshing)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: RepaintBoundary(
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
    final cartridgeName =
        activeCartridge?.displayName ?? context.l10n.homeActiveCartridgeFallback;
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
              context.l10n.homeUnsupportedTitle,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.homeUnsupportedBody(cartridgeName),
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
                  label: Text(context.l10n.homeGoToSearch),
                ),
                GenericOutlinedButton.icon(
                  onPressed: () => AppNavigation.instance.openSettings(),
                  icon: const Icon(Symbols.settings_rounded),
                  label: Text(context.l10n.homeOpenSettings),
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
    final metadataManager = context.read<MetadataManager>();
    final targetId = _resolveHomeCartridgeId(metadataManager);
    final cartridgeName =
        metadataManager.getCartridge(targetId)?.displayName ??
        metadataManager.activeCatalogCartridge?.displayName ??
        context.l10n.homeMusicServiceFallback;
    final cartridgeSelector = _buildCartridgeSelector(metadataManager);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (cartridgeSelector != null) ...[
              cartridgeSelector,
              const SizedBox(height: 20),
            ],
            Icon(
              Symbols.music_note_rounded,
              size: 64,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.homeNotConnectedTitle(cartridgeName),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.homeNotConnectedBody(cartridgeName),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            GenericFilledButton.icon(
              onPressed: () => AppNavigation.instance.openSettings(),
              icon: const Icon(Symbols.settings_rounded),
              label: Text(context.l10n.homeOpenSettings),
            ),
          ],
        ),
      ),
    );
  }
}


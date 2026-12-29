// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:app_links/app_links.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/views/marketplace_view.dart';
import 'package:wisp/features/settings/views/youtube_engines_view.dart';

import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'app_routes.dart';
import 'navigation_service.dart';
import '../shell/app_shell.dart';

import '../views/home/view.dart';
import '../views/search/view.dart';
import '../views/library/view.dart';
import '../views/list/view.dart';
import '../views/artist/view.dart';
import '../views/show/view.dart';
import '../views/episode/view.dart';
import '../views/user/view.dart';
import '../views/settings/view.dart';
import '../views/settings/settings_downloads_view.dart';
import '../views/settings/mobile/mobile_settings_category.dart';
import '../views/settings/mobile/mobile_settings_category_page.dart';
import '../views/dj/view.dart';
import '../views/habits/view.dart';
import '../views/debug/view.dart';
import '../views/player/full_player_view.dart';
import '../views/alternatives/audio_alternatives_view.dart';
import 'package:wisp/features/playback/views/lyrics_view.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/features/onboarding/views/mobile_welcome_view.dart';

class AppRouter {
  AppRouter._();

  static final GlobalKey<NavigatorState> rootNavigatorKey =
      NavigationHistory.instance.rootNavigatorKey;
  static final GlobalKey<NavigatorState> shellNavigatorKey =
      NavigationHistory.instance.navigatorKey;

  static Page<dynamic> _buildAdaptivePage({
    required GoRouterState state,
    required Widget child,
    bool isTab = false,
  }) {
    final wrappedChild = Builder(
      builder: (context) => Material(
        color: context.colors.canvas,
        child: child,
      ),
    );
    final isDesktop = isDesktopPlatform;
    final pageKey = ValueKey(state.uri.toString());
    if (isDesktop || isTab) {
      return NoTransitionPage(
        key: pageKey,
        name: state.name ?? state.uri.toString(),
        child: wrappedChild,
      );
    }
    if (isApplePlatform) {
      return CupertinoPage(
        key: pageKey,
        name: state.name ?? state.uri.toString(),
        child: wrappedChild,
      );
    }
    return MaterialPage(
      key: pageKey,
      name: state.name ?? state.uri.toString(),
      child: wrappedChild,
    );
  }

  static Page<dynamic> _buildMobilePlayerPage(GoRouterState state) {
    return CustomTransitionPage<void>(
      key: ValueKey(state.uri.toString()),
      name: state.name ?? state.uri.toString(),
      opaque: false,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: FullScreenPlayer.mobileTransitionDuration,
      reverseTransitionDuration:
          FullScreenPlayer.mobileReverseTransitionDuration,
      child: const FullScreenPlayer(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FullScreenPlayer.buildMobileTransition(
            context,
            animation,
            secondaryAnimation,
            child,
          ),
    );
  }

  /// Resolves an incoming deep link [Uri] into an in-app GoRouter location,
  /// returning `null` for native OAuth callback schemes (Discord, wisp-login)
  /// or unrecognized links so callers never hijack SDK auth handoffs.
  static String? resolveDeepLinkLocation(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'wisp-login' || scheme.startsWith('discord-')) {
      return null;
    }
    if (scheme != 'wisp') {
      return null;
    }
    if (uri.host.toLowerCase() != 'play') {
      return null;
    }

    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (segments.length < 2) {
      return null;
    }

    final type = segments[0].toLowerCase();
    final id = Uri.decodeComponent(segments[1]);
    if (id.isEmpty) {
      return null;
    }

    final rawSource = uri.queryParameters[AppRoutes.paramSource]?.trim();
    final source =
        (rawSource != null && rawSource.isNotEmpty) ? rawSource : null;

    switch (type) {
      case 'album':
      case 'playlist':
        return Uri(
          path: AppRoutes.list,
          queryParameters: {
            AppRoutes.paramId: id,
            AppRoutes.paramType: type,
            AppRoutes.paramSource: ?source,
          },
        ).toString();
      case 'artist':
        return Uri(
          path: AppRoutes.artist,
          queryParameters: {
            AppRoutes.paramId: id,
            AppRoutes.paramSource: ?source,
          },
        ).toString();
      case 'show':
        return Uri(
          path: AppRoutes.show,
          queryParameters: {
            AppRoutes.paramId: id,
            AppRoutes.paramSource: ?source,
          },
        ).toString();
      case 'episode':
        return Uri(
          path: AppRoutes.episode,
          queryParameters: {
            AppRoutes.paramId: id,
            AppRoutes.paramSource: ?source,
          },
        ).toString();
      case 'user':
        return Uri(
          path: AppRoutes.user,
          queryParameters: {
            AppRoutes.paramId: id,
            AppRoutes.paramSource: ?source,
          },
        ).toString();
      case 'track':
        // No standalone /track route exists yet; fall back cleanly to home.
        return AppRoutes.home;
      default:
        return null;
    }
  }

  static GoRouter createRouter({
    required AppLinks appLinks,
    PreferencesProvider? preferences,
    Listenable? refreshListenable,
  }) {
    ValueNotifier<(bool, bool)>? internalRefreshNotifier;
    if (refreshListenable == null && preferences != null) {
      internalRefreshNotifier = ValueNotifier<(bool, bool)>((
        preferences.isLoaded,
        preferences.isFirstBootCompleted,
      ));
      preferences.addListener(() {
        final next = (preferences.isLoaded, preferences.isFirstBootCompleted);
        if (internalRefreshNotifier!.value != next) {
          internalRefreshNotifier.value = next;
        }
      });
    }

    final router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: AppRoutes.home,
      refreshListenable: refreshListenable ?? internalRefreshNotifier,
      onException: (context, state, router) {
        logger.w(
          '[AppRouter] Unhandled route "${state.uri}", redirecting to home',
        );
        router.go(AppRoutes.home);
      },
      redirect: (context, state) {
        if (preferences == null) return null;
        final isMobile = isMobilePlatform;
        if (!isMobile) return null;

        // If preferences haven't finished loading from storage yet, do not redirect
        if (!preferences.isLoaded) return null;

        if (!preferences.isFirstBootCompleted && state.matchedLocation != AppRoutes.onboarding) {
          return AppRoutes.onboarding;
        }
        if (preferences.isFirstBootCompleted && state.matchedLocation == AppRoutes.onboarding) {
          return AppRoutes.home;
        }
        return null;
      },
      routes: [
        ShellRoute(
          navigatorKey: shellNavigatorKey,
          builder: (context, state, child) => AppShell(child: child),
          routes: [
            GoRoute(
              path: AppRoutes.home,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: true,
                child: const HomePage(),
              ),
            ),
            GoRoute(
              path: AppRoutes.search,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: true,
                child: SearchPageView(
                  query: state.uri.queryParameters[AppRoutes.paramQuery],
                  source: state.uri.queryParameters[AppRoutes.paramSource],
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.library,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: true,
                child: LibraryPageView(
                  filter: state.uri.queryParameters[AppRoutes.paramFilter],
                  folderId: state.uri.queryParameters[AppRoutes.paramFolderId],
                ),
              ),
            ),
            // Detail routes inside the shell (keeping navbar & playerbar docked)
            GoRoute(
              path: AppRoutes.list,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: ListDetailView(
                  id: state.uri.queryParameters[AppRoutes.paramId] ?? '',
                  type: state.uri.queryParameters[AppRoutes.paramType] ?? 'playlist',
                  source: state.uri.queryParameters[AppRoutes.paramSource],
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.artist,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: ArtistView(
                  id: state.uri.queryParameters[AppRoutes.paramId] ?? '',
                  source: state.uri.queryParameters[AppRoutes.paramSource],
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.show,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: ShowView(
                  id: state.uri.queryParameters[AppRoutes.paramId] ?? '',
                  source: state.uri.queryParameters[AppRoutes.paramSource],
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.episode,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: EpisodeView(
                  id: state.uri.queryParameters[AppRoutes.paramId] ?? '',
                  source: state.uri.queryParameters[AppRoutes.paramSource],
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.user,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: UserView(
                  id: state.uri.queryParameters[AppRoutes.paramId] ?? '',
                  source: state.uri.queryParameters[AppRoutes.paramSource],
                ),
              ),
            ),
            GoRoute(
              path: AppRoutes.dj,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: const DJView(),
              ),
            ),
            GoRoute(
              path: AppRoutes.habits,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: const HabitsView(),
              ),
            ),
            GoRoute(
              path: AppRoutes.debug,
              pageBuilder: (context, state) => _buildAdaptivePage(
                state: state,
                isTab: false,
                child: const DebugView(),
              ),
            ),
            if (!isMobilePlatform) ...[
              GoRoute(
                path: AppRoutes.settings,
                pageBuilder: (context, state) => _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: SettingsView(
                    initialSection:
                        state.uri.queryParameters[AppRoutes.paramSection],
                  ),
                ),
              ),
              GoRoute(
                path: AppRoutes.settingsDownloads,
                pageBuilder: (context, state) => _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: const DownloadsSettingsPage(),
                ),
              ),
              GoRoute(
                path: AppRoutes.settingsMarketplace,
                pageBuilder: (context, state) => _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: const MarketplaceView(),
                ),
              ),
              GoRoute(
                path: AppRoutes.settingsYouTubeEngines,
                pageBuilder: (context, state) => _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: const YouTubeEnginesView(),
                ),
              ),
              GoRoute(
                path: AppRoutes.lyrics,
                pageBuilder: (context, state) => _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: const LyricsView(),
                ),
              ),
              GoRoute(
                path: AppRoutes.queue,
                pageBuilder: (context, state) => _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: const QueueView(),
                ),
              ),
            ],
          ],
        ),

        // Routes that cover the entire shell
        if (isMobilePlatform) ...[
          GoRoute(
            parentNavigatorKey: rootNavigatorKey,
            path: AppRoutes.settings,
            pageBuilder: (context, state) => _buildAdaptivePage(
              state: state,
              isTab: false,
              child: SettingsView(
                initialSection:
                    state.uri.queryParameters[AppRoutes.paramSection],
              ),
            ),
          ),
          GoRoute(
            parentNavigatorKey: rootNavigatorKey,
            path: '${AppRoutes.settingsSection}/:section',
            pageBuilder: (context, state) => _buildAdaptivePage(
              state: state,
              isTab: false,
              child: MobileSettingsCategoryPage(
                category:
                    MobileSettingsCategory.fromSection(
                      state.pathParameters['section'],
                    ) ??
                    MobileSettingsCategory.accounts,
              ),
            ),
          ),
          GoRoute(
            parentNavigatorKey: rootNavigatorKey,
            path: AppRoutes.settingsDownloads,
            pageBuilder: (context, state) => _buildAdaptivePage(
              state: state,
              isTab: false,
              child: const DownloadsSettingsPage(),
            ),
          ),
          GoRoute(
            parentNavigatorKey: rootNavigatorKey,
            path: AppRoutes.settingsMarketplace,
            pageBuilder: (context, state) => _buildAdaptivePage(
              state: state,
              isTab: false,
              child: const MarketplaceView(),
            ),
          ),
          GoRoute(
            parentNavigatorKey: rootNavigatorKey,
            path: AppRoutes.settingsYouTubeEngines,
            pageBuilder: (context, state) => _buildAdaptivePage(
              state: state,
              isTab: false,
              child: const YouTubeEnginesView(),
            ),
          ),
          GoRoute(
            parentNavigatorKey: rootNavigatorKey,
            path: AppRoutes.lyrics,
            pageBuilder: (context, state) => _buildAdaptivePage(
              state: state,
              isTab: false,
              child: const LyricsView(),
            ),
          ),
        ],
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: AppRoutes.audioAlternatives,
          pageBuilder: (context, state) => _buildAdaptivePage(
            state: state,
            isTab: false,
            child: AudioAlternativesPageView(
              trackId: state.uri.queryParameters[AppRoutes.paramId] ?? '',
            ),
          ),
        ),
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: AppRoutes.player,
          pageBuilder: (context, state) => isMobilePlatform
              ? _buildMobilePlayerPage(state)
              : _buildAdaptivePage(
                  state: state,
                  isTab: false,
                  child: const FullScreenPlayer(),
                ),
        ),
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: AppRoutes.onboarding,
          pageBuilder: (context, state) => _buildAdaptivePage(
            state: state,
            isTab: true,
            child: MobileWelcomeView(
              isFromSettings:
                  state.uri.queryParameters[AppRoutes.paramFromSettings] ==
                  'true',
            ),
          ),
        ),
      ],
    );

    NavigationService.instance.initialize(router);
    return router;
  }
}

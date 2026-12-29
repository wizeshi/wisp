// Copyright © 2026 wizeshi

import 'dart:async' show unawaited;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/playback/widgets/full_player/styles/desktop/original_full_player.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'full_player/styles/mobile/apple_music_full_player.dart';
import 'full_player/styles/mobile/original_full_player.dart';
import 'full_player/styles/desktop/spotify_full_player.dart';
import 'full_player/styles/mobile/spotify_full_player.dart';

// Re-export styles and components for external callers
export 'full_player/styles/mobile/apple_music_full_player.dart';
export 'full_player/styles/mobile/original_full_player.dart';
export 'full_player/styles/desktop/spotify_full_player.dart';
export 'full_player/styles/mobile/spotify_full_player.dart';
export 'full_player/components/canvas_video.dart';
export 'full_player/components/clickable_artist_names.dart';
export 'full_player/components/cover_gradient_container.dart';
export 'full_player/components/desktop_lyrics_preview.dart';
export 'full_player/components/full_player_lyrics_view.dart';
export 'full_player/components/inline_delay_editor.dart';
export 'full_player/components/mobile_artist_info_card.dart';
export 'full_player/components/player_hero.dart';
export 'full_player/components/rotating_blurred_cover_background.dart';

enum FullPlayerCoverMode { none, translucentSettled, opaqueSettled }

class FullScreenPlayer extends StatelessWidget {
  const FullScreenPlayer({super.key});

  /// Tracks whether the mobile full-screen player is currently settled over
  /// the entire viewport so [AppShell] can pause background tickers (and skip
  /// painting completely when covered by an opaque style or active CanvasVideo).
  static final ValueNotifier<FullPlayerCoverMode> coverMode =
      ValueNotifier<FullPlayerCoverMode>(FullPlayerCoverMode.none);

  bool get _isDesktop => isDesktopPlatform;

  static const Duration mobileTransitionDuration = Duration(milliseconds: 360);
  static const Duration mobileReverseTransitionDuration =
      Duration(milliseconds: 300);

  static Widget buildMobileTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child, {
    AppStyle? style,
  }) {
    AppStyle resolvedStyle = style ?? AppStyle.Original;
    if (style == null) {
      try {
        resolvedStyle = context.read<PreferencesProvider>().style;
      } catch (_) {}
    }

    final curvedAnimation = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    if (resolvedStyle == AppStyle.AppleMusic) {
      return FadeTransition(
        opacity: curvedAnimation,
        child: child,
      );
    }

    final slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.14),
      end: Offset.zero,
    ).animate(curvedAnimation);

    return FadeTransition(
      opacity: curvedAnimation,
      child: SlideTransition(
        position: slideAnimation,
        child: child,
      ),
    );
  }

  static Route<void> buildMobileRoute({AppStyle? style}) {
    return PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: mobileTransitionDuration,
      reverseTransitionDuration: mobileReverseTransitionDuration,
      pageBuilder: (context, animation, secondaryAnimation) =>
          const FullScreenPlayer(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          buildMobileTransition(
            context,
            animation,
            secondaryAnimation,
            child,
            style: style,
          ),
    );
  }

  static void show(BuildContext context) {
    if (AppNavigation.instance.isInitialized) {
      unawaited(AppNavigation.instance.openFullPlayer());
      return;
    }
    Navigator.of(context, rootNavigator: true).push(buildMobileRoute());
  }

  @override
  Widget build(BuildContext context) {
    final style = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );
    final darkPalette = context.select<CoverArtPaletteProvider, ColorScheme?>(
      (p) => p.darkPalette,
    );
    final darkTheme = AppTheme.dark(
      paletteOverride: darkPalette,
      appStyle: style,
    );

    final Widget body;
    // Use new desktop fullscreen for Spotify and Original on desktop
    if (_isDesktop && style == AppStyle.Spotify) {
      body = Material(
        type: MaterialType.transparency,
        child: PopScope(
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) return;
            unawaited(AppNavigation.instance.disableFullPlayerDesktopMode());
          },
          child: const SpotifyDesktopFullScreenPlayer(),
        ),
      );
    } else if (_isDesktop && style == AppStyle.Original) {
      body = Material(
        type: MaterialType.transparency,
        child: PopScope(
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) return;
            unawaited(AppNavigation.instance.disableFullPlayerDesktopMode());
          },
          child: const OriginalDesktopFullScreenPlayer(),
        ),
      );
    } else if (_isDesktop && style == AppStyle.AppleMusic) {
      body = Material(
        type: MaterialType.transparency,
        child: PopScope(
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) return;
            unawaited(AppNavigation.instance.disableFullPlayerDesktopMode());
          },
          child: const AppleMusicDesktopFullScreenPlayer(),
        ),
      );
    } else {
      body = Material(
        color: Colors.transparent,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: _DismissibleFullPlayerSheet(
            style: style,
            builder: (context, scrollController, onCanvasActiveChanged) =>
                _buildSheet(
                  context,
                  scrollController,
                  style,
                  onCanvasActiveChanged: onCanvasActiveChanged,
                ),
          ),
        ),
      );
    }

    return Theme(
      data: darkTheme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: _isDesktop
            ? Focus(
                autofocus: true,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.escape) {
                    if (FocusManager.instance.primaryFocus?.context?.widget
                        is EditableText) {
                      return KeyEventResult.ignored;
                    }
                    if (AppNavigation.instance.isInitialized) {
                      unawaited(AppNavigation.instance.closeFullPlayer());
                    } else {
                      unawaited(Navigator.of(context).maybePop());
                    }
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: body,
              )
            : body,
      ),
    );
  }

  Widget _buildSheet(
    BuildContext context,
    ScrollController scrollController,
    AppStyle style, {
    required ValueChanged<bool> onCanvasActiveChanged,
  }) {
    switch (style) {
      case AppStyle.AppleMusic:
        return AppleMusicFullScreenPlayer(scrollController: scrollController);
      case AppStyle.Original:
        return OriginalMobileFullScreenPlayer(
          scrollController: scrollController,
        );
      case AppStyle.Spotify:
        return SpotifyMobileFullScreenPlayer(
          scrollController: scrollController,
          onCanvasActiveChanged: onCanvasActiveChanged,
        );
    }
  }
}

class _DismissibleFullPlayerSheet extends StatefulWidget {
  final AppStyle style;
  final Widget Function(
    BuildContext context,
    ScrollController scrollController,
    ValueChanged<bool> onCanvasActiveChanged,
  ) builder;

  const _DismissibleFullPlayerSheet({
    required this.style,
    required this.builder,
  });

  @override
  State<_DismissibleFullPlayerSheet> createState() =>
      _DismissibleFullPlayerSheetState();
}

class _DismissibleFullPlayerSheetState
    extends State<_DismissibleFullPlayerSheet> {
  final ValueNotifier<double> _topRadiusNotifier = ValueNotifier<double>(0.0);
  bool _isDismissing = false;
  double _extent = 1.0;
  bool _hasOpaqueCanvas = false;
  Animation<double>? _routeAnimation;
  bool _routeSettled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anim = ModalRoute.of(context)?.animation;
    if (!identical(anim, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
      _routeAnimation = anim;
      _routeSettled = anim == null || anim.status == AnimationStatus.completed;
      anim?.addStatusListener(_handleRouteAnimationStatus);
      _updateCoverMode();
    }
  }

  @override
  void didUpdateWidget(covariant _DismissibleFullPlayerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style) {
      _updateCoverMode();
    }
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    final settled = status == AnimationStatus.completed;
    if (settled != _routeSettled) {
      _routeSettled = settled;
      _updateCoverMode();
    }
  }

  void _onCanvasActiveChanged(bool active) {
    if (_hasOpaqueCanvas == active) return;
    _hasOpaqueCanvas = active;
    _updateCoverMode();
  }

  void _updateCoverMode() {
    final nextMode =
        (_routeSettled && !_isDismissing && _extent >= 0.999)
            ? ((widget.style != AppStyle.Spotify || _hasOpaqueCanvas)
                ? FullPlayerCoverMode.opaqueSettled
                : FullPlayerCoverMode.translucentSettled)
            : FullPlayerCoverMode.none;
    if (FullScreenPlayer.coverMode.value == nextMode) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _updateCoverMode();
      });
      return;
    }
    FullScreenPlayer.coverMode.value = nextMode;
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _routeAnimation = null;
    if (FullScreenPlayer.coverMode.value != FullPlayerCoverMode.none) {
      FullScreenPlayer.coverMode.value = FullPlayerCoverMode.none;
    }
    _topRadiusNotifier.dispose();
    super.dispose();
  }

  void _triggerDismiss() {
    if (_isDismissing || !mounted) return;
    _isDismissing = true;
    _updateCoverMode();
    unawaited(Navigator.of(context).maybePop());
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (notification) {
        _extent = notification.extent;
        _updateCoverMode();
        final nextRadius = ((1.0 - notification.extent) * 60.0).clamp(0.0, 24.0);
        if ((nextRadius - _topRadiusNotifier.value).abs() > 0.25 ||
            (nextRadius == 0.0 && _topRadiusNotifier.value != 0.0)) {
          _topRadiusNotifier.value = nextRadius;
        }
        if (notification.extent <= 0.52) {
          _triggerDismiss();
        }
        return false;
      },
      child: DraggableScrollableSheet(
        initialChildSize: 1.0,
        minChildSize: 0.45,
        maxChildSize: 1.0,
        snap: true,
        snapSizes: const [0.45, 1.0],
        builder: (context, scrollController) => ValueListenableBuilder<double>(
          valueListenable: _topRadiusNotifier,
          child: widget.builder(
            context,
            scrollController,
            _onCanvasActiveChanged,
          ),
          builder: (context, topRadius, child) => ClipRRect(
            clipBehavior: topRadius <= 0.0 ? Clip.none : Clip.antiAlias,
            borderRadius: topRadius <= 0.0
                ? BorderRadius.zero
                : BorderRadius.vertical(top: Radius.circular(topRadius)),
            child: child,
          ),
        ),
      ),
    );
  }
}

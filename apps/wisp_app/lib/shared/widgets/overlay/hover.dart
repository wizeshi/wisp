// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

export 'package:wisp/core/utils/platform_utils.dart'
    show isApplePlatform, isDesktopPlatform, isMobilePlatform;

/// Tracks hover state for a region of the UI and makes it available to
/// descendants (e.g. a [HoverPlayOverlay] nested a few levels below it)
/// via [HoverRegion.of].
///
/// This is the generic building block behind "hovering anywhere on a card
/// reveals the play button on its artwork, not just hovering the artwork
/// itself." It has no opinion about playback, cards, or artwork — it's
/// just a hover + tap wrapper, reusable anywhere that pattern is useful.
///
/// Hover/cursor behavior is a no-op on non-desktop platforms; taps still
/// work everywhere.
class HoverRegion extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;
  final BorderRadius? borderRadius;
  final MouseCursor? cursor;

  const HoverRegion({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.borderRadius,
    this.cursor,
  });

  /// Returns whether the nearest enclosing [HoverRegion] is currently
  /// hovered, or `null` if there isn't one. Widgets that care about this
  /// (like [HoverPlayOverlay]) should treat `null` the same as `false`.
  static bool? of(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_HoverRegionScope>()
        ?.isHovering;
  }

  @override
  State<HoverRegion> createState() => _HoverRegionState();
}

class _HoverRegionState extends State<HoverRegion> {
  bool _isHovering = false;
  DateTime? _lastTapTime;

  void _setHovering(bool value) {
    if (isDesktopPlatform && _isHovering != value) {
      setState(() => _isHovering = value);
    }
  }

  void _handleTap() {
    final now = DateTime.now();
    if (widget.onDoubleTap != null &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) < const Duration(milliseconds: 350)) {
      _lastTapTime = null;
      widget.onDoubleTap!();
    } else {
      _lastTapTime = now;
      widget.onTap?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasTapAction = widget.onTap != null || widget.onDoubleTap != null;
    final hasInteractiveAction = hasTapAction ||
        widget.onLongPress != null ||
        widget.onSecondaryTapDown != null;

    final effectiveCursor = widget.cursor ??
        ((isDesktopPlatform && hasTapAction)
            ? SystemMouseCursors.click
            : MouseCursor.defer);

    final content = _HoverRegionScope(isHovering: _isHovering, child: widget.child);

    return MouseRegion(
      cursor: effectiveCursor,
      onEnter: (_) => _setHovering(true),
      onExit: (_) => _setHovering(false),
      child: hasInteractiveAction
          ? Material(
              color: Colors.transparent,
              borderRadius: widget.borderRadius,
              child: InkWell(
                mouseCursor: effectiveCursor,
                onTap: hasTapAction ? _handleTap : null,
                onLongPress: widget.onLongPress,
                onSecondaryTapDown: widget.onSecondaryTapDown,
                borderRadius: widget.borderRadius,
                child: content,
              ),
            )
          : content,
    );
  }
}

class _HoverRegionScope extends InheritedWidget {
  final bool isHovering;

  const _HoverRegionScope({required this.isHovering, required super.child});

  @override
  bool updateShouldNotify(_HoverRegionScope oldWidget) =>
      isHovering != oldWidget.isHovering;
}

/// A play/pause button that fades in over [child] (typically an
/// [ArtworkThumbnail]) on hover.
///
/// Deliberately knows nothing about `WispAudioHandler`, `PlaybackCoordinator`,
/// or any specific playback stack — it only takes [isPlaying] and
/// [onPressed]. The caller (e.g. a `TrackRow`, which already resolved
/// "is *this* track the one playing" via its own narrow provider select)
/// decides what pressing the button actually does. This keeps the overlay
/// reusable and testable without a provider tree, and keeps play/pause
/// *semantics* where the identity of "which track" already lives.
///
/// Shows when either this widget itself is hovered, or an ancestor
/// [HoverRegion] reports hovering — so wrapping a whole card in a
/// [HoverRegion] reveals the button even when the cursor is over the
/// title text, not just the artwork.
class CardHoverPlayOverlay extends StatefulWidget {
  final Widget child;
  final bool isPlaying;
  final VoidCallback onPressed;

  /// Where the button sits over [child]. Defaults to bottom-right, which
  /// suits square card artwork; pass [Alignment.center] for row-style
  /// contexts where the button should replace a track-number indicator.
  final Alignment alignment;

  final double buttonSize;
  final double iconSize;
  final EdgeInsets padding;

  /// If true, the button is always visible instead of only on hover —
  /// useful on touch devices where hover can't reveal it. Defaults to
  /// false, matching the app's existing behavior of relying on tap/menu
  /// actions for playback on mobile instead of a persistent overlay button.
  final bool showOnMobile;

  const CardHoverPlayOverlay({
    super.key,
    required this.child,
    required this.isPlaying,
    required this.onPressed,
    this.alignment = Alignment.bottomRight,
    this.buttonSize = 44,
    this.iconSize = 22,
    this.padding = const EdgeInsets.all(8),
    this.showOnMobile = false,
  });

  @override
  State<CardHoverPlayOverlay> createState() => _HoverPlayOverlayState();
}

class _HoverPlayOverlayState extends State<CardHoverPlayOverlay> {
  bool _isHovering = false;

  void _setHovering(bool value) {
    if (_isHovering != value) setState(() => _isHovering = value);
  }

  @override
  Widget build(BuildContext context) {
    final parentHovering = HoverRegion.of(context);
    final hasParentRegion = parentHovering != null;
    final visible =
        widget.showOnMobile ||
        (isDesktopPlatform && (hasParentRegion ? parentHovering : _isHovering));

    final stack = Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      alignment: widget.alignment,
      children: [
        widget.child,
        Align(
          alignment: widget.alignment,
          child: Padding(
            padding: widget.padding,
            child: RepaintBoundary(
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: IgnorePointer(
                  ignoring: !visible,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) {},
                    child: _PlayPauseButton(
                      isPlaying: widget.isPlaying,
                      onPressed: widget.onPressed,
                      size: widget.buttonSize,
                      iconSize: widget.iconSize,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (hasParentRegion) {
      return stack;
    }

    return MouseRegion(
      opaque: false,
      onEnter: (_) => _setHovering(true),
      onExit: (_) => _setHovering(false),
      child: stack,
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  final bool isPlaying;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;

  const _PlayPauseButton({
    required this.isPlaying,
    required this.onPressed,
    required this.size,
    required this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: colorScheme.primary,
        shape: const CircleBorder(),
        child: GenericIconButton(
          constraints: BoxConstraints.tightFor(width: size, height: size),
          minimumSize: Size(size, size),
          padding: EdgeInsets.zero,
          iconSize: iconSize,
          icon: Icon(
            isPlaying ? tokens.pauseIcon : tokens.playIcon,
            color: colorScheme.onPrimary,
          ),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

class HoverVisible extends StatelessWidget {
  final Widget? child;
  final WidgetBuilder? builder;
  final Widget? placeholder;
  final bool alwaysVisible;

  const HoverVisible({
    super.key,
    required Widget this.child,
    this.alwaysVisible = false,
  }) : builder = null,
       placeholder = null;

  const HoverVisible.builder({
    super.key,
    required WidgetBuilder this.builder,
    this.alwaysVisible = false,
    this.placeholder,
  }) : child = null;

  @override
  Widget build(BuildContext context) {
    final visible = alwaysVisible || (HoverRegion.of(context) ?? false);
    if (builder != null) {
      if (!visible) {
        return placeholder ?? const SizedBox.shrink();
      }
      return builder!(context);
    }
    return RepaintBoundary(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 120),
        alwaysIncludeSemantics: true,
        child: IgnorePointer(ignoring: !visible, child: child),
      ),
    );
  }
}

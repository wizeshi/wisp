// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';

import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';
import 'package:wisp/shared/widgets/overlay/waveform.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class PlaybackAffordance extends StatelessWidget {
  final bool visible;
  final bool isPlaying;
  final VoidCallback? onPressed;
  final double buttonSize;
  final double iconSize;
  final double waveformSize;

  const PlaybackAffordance({
    super.key,
    required this.visible,
    required this.isPlaying,
    this.onPressed,
    this.buttonSize = 44,
    this.iconSize = 20,
    this.waveformSize = 16,
  });

  @override
  Widget build(BuildContext context) {
    final showButton = visible && onPressed != null;
    final showWaveform = isPlaying && !showButton;

    return RepaintBoundary(
      child: SizedBox(
        width: buttonSize,
        height: buttonSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (isPlaying)
              AnimatedOpacity(
                opacity: showWaveform ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: PlayingWaveform(
                  active: showWaveform,
                  color: Theme.of(context).colorScheme.primary,
                  size: waveformSize,
                ),
              ),
            if (onPressed != null)
              AnimatedOpacity(
                opacity: showButton ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: IgnorePointer(
                  ignoring: !showButton,
                  child: Material(
                    color: Theme.of(context).colorScheme.primary,
                    shape: const CircleBorder(),
                    child: GenericIconButton(
                      constraints: BoxConstraints.tightFor(
                        width: buttonSize,
                        height: buttonSize,
                      ),
                      minimumSize: Size(buttonSize, buttonSize),
                      padding: EdgeInsets.zero,
                      iconSize: iconSize,
                      icon: Icon(
                        isPlaying
                            ? context.tokens.pauseIcon
                            : context.tokens.playIcon,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                      onPressed: onPressed,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class CoverPlayOverlay extends StatefulWidget {
  final Widget child;
  final bool isPlaying;
  final VoidCallback? onPressed;
  final double iconSize;
  final double waveformSize;
  final Color scrimColor;

  const CoverPlayOverlay({
    super.key,
    required this.child,
    required this.isPlaying,
    this.onPressed,
    this.iconSize = 20,
    this.waveformSize = 16,
    this.scrimColor = const Color(0x73000000), // Colors.black @ 45% alpha
  });

  @override
  State<CoverPlayOverlay> createState() => _CoverPlayOverlayState();
}

class _CoverPlayOverlayState extends State<CoverPlayOverlay> {
  bool _isHovering = false;

  void _setHovering(bool value) {
    if (isDesktopPlatform && _isHovering != value) {
      setState(() => _isHovering = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parentHovering = HoverRegion.of(context);
    final hasParentRegion = parentHovering != null;
    final hovering =
        isDesktopPlatform && (hasParentRegion ? parentHovering : _isHovering);
    final showButton = hovering && widget.onPressed != null;
    final showWaveform = widget.isPlaying && !showButton;
    final showScrim = showButton || showWaveform;

    final stack = Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedOpacity(
                  opacity: showScrim ? 1 : 0,
                  duration: const Duration(milliseconds: 130),
                  child: ColoredBox(color: widget.scrimColor),
                ),
                if (showButton)
                  Positioned.fill(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: widget.onPressed,
                        child: Icon(
                          widget.isPlaying
                              ? context.tokens.pauseIcon
                              : context.tokens.playIcon,
                          color: Colors.white,
                          size: widget.iconSize,
                        ),
                      ),
                    ),
                  )
                else if (showWaveform)
                  Center(
                    child: PlayingWaveform(
                      color: Theme.of(context).colorScheme.primary,
                      size: widget.waveformSize,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    if (hasParentRegion) {
      return stack;
    }

    return MouseRegion(
      onEnter: (_) => _setHovering(true),
      onExit: (_) => _setHovering(false),
      child: stack,
    );
  }
}

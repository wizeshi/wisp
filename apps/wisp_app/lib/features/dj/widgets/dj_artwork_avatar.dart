// Copyright © 2026 wizeshi

library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

/// Circular DJ artwork badge displaying a headphones icon over the app's
/// primary color. When [isSpeaking] is true, renders a subtle pulsing ring and
/// breathing icon to indicate active DJ commentary / ducking.
class DJArtworkAvatar extends StatefulWidget {
  final double? size;
  final double iconScale;
  final bool isSpeaking;

  const DJArtworkAvatar({
    super.key,
    this.size,
    this.iconScale = 0.54,
    this.isSpeaking = false,
  });

  @override
  State<DJArtworkAvatar> createState() => _DJArtworkAvatarState();
}

class _DJArtworkAvatarState extends State<DJArtworkAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (widget.isSpeaking) {
      _pulseController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant DJArtworkAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSpeaking != oldWidget.isSpeaking) {
      if (widget.isSpeaking) {
        _pulseController.repeat();
      } else {
        _pulseController
          ..stop()
          ..reset();
      }
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Widget _buildStatic(ColorScheme colorScheme, double resolvedSize) {
    return Container(
      width: resolvedSize,
      height: resolvedSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colorScheme.primary,
      ),
      alignment: Alignment.center,
      child: Icon(
        Symbols.headphones,
        size: (resolvedSize * widget.iconScale).clamp(16.0, 140.0),
        color: colorScheme.onPrimary,
      ),
    );
  }

  Widget _buildAnimated(ColorScheme colorScheme, double resolvedSize) {
    final innerSize = resolvedSize * 0.86;
    final baseIconSize = (innerSize * widget.iconScale).clamp(16.0, 140.0);
    return RepaintBoundary(
      child: SizedBox(
        width: resolvedSize,
        height: resolvedSize,
        child: AnimatedBuilder(
          animation: _pulseController,
          builder: (context, child) {
            final t = _pulseController.value;
            final ringSize = resolvedSize * (0.82 + 0.18 * t);
            final ringAlpha = (1.0 - t) * 0.45;
            final iconScale = 1.0 + 0.06 * math.sin(t * math.pi);
            return Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: ringSize,
                  height: ringSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary.withValues(alpha: ringAlpha),
                  ),
                ),
                Container(
                  width: innerSize,
                  height: innerSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primary,
                  ),
                  alignment: Alignment.center,
                  child: Transform.scale(
                    scale: iconScale,
                    child: child,
                  ),
                ),
              ],
            );
          },
          child: Icon(
            Symbols.headphones,
            size: baseIconSize,
            color: colorScheme.onPrimary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget buildAvatar(double resolvedSize) => widget.isSpeaking
        ? _buildAnimated(colorScheme, resolvedSize)
        : _buildStatic(colorScheme, resolvedSize);

    if (widget.size != null) {
      return buildAvatar(widget.size!);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        final resolved = side.isFinite && side > 0 ? side : 56.0;
        return Center(child: buildAvatar(resolved));
      },
    );
  }
}

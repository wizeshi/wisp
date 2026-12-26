// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/overlay/cover_play_button.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';

enum GenericRowPlayPosition { cover, end, none }

class GenericRow extends StatelessWidget {
  final String title;
  final String? subtitle;

  final Widget artwork;

  final bool isPlaying;

  final bool Function(BuildContext)? isPlayingSelector;

  final VoidCallback onTap;

  final VoidCallback? onPlay;
  final VoidCallback? onDoubleTap;

  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;

  final GenericRowPlayPosition playPosition;

  final double height;
  final double width;

  final EdgeInsetsGeometry padding;

  final Color? backgroundColor;
  final bool showSubtitle;
  final bool isCollapsed;
  final bool isPinned;
  final Widget? trailing;

  const GenericRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.artwork,
    this.isPlaying = false,
    this.isPlayingSelector,
    required this.onTap,
    this.onPlay,
    this.onDoubleTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.height = 48,
    this.width = double.infinity,
    this.playPosition = GenericRowPlayPosition.end,
    this.padding = EdgeInsets.zero,
    this.backgroundColor,
    this.showSubtitle = true,
    this.isCollapsed = false,
    this.isPinned = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final artworkWidget = SizedBox(
      height: height,
      width: height,
      child: AspectRatio(
        aspectRatio: 1,
        child: playPosition == GenericRowPlayPosition.cover
            ? Builder(
                builder: (context) => CoverPlayOverlay(
                  isPlaying: isPlayingSelector?.call(context) ?? isPlaying,
                  onPressed: onPlay,
                  iconSize: height * 0.42,
                  waveformSize: height * 0.32,
                  child: artwork,
                ),
              )
            : artwork,
      ),
    );

    return Material(
      color: backgroundColor ?? Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: HoverRegion(
        onTap: onTap,
        onDoubleTap: onDoubleTap ?? onPlay,
        onLongPress: isDesktopPlatform ? null : onLongPress,
        onSecondaryTapDown: onSecondaryTapDown,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: padding,
          child: isCollapsed
              ? Center(
                  child: Semantics(
                    container: true,
                    child: Tooltip(
                      message: isPinned ? '📌 $title' : title,
                      waitDuration: const Duration(milliseconds: 500),
                      child: artworkWidget,
                    ),
                  ),
                )
              : Row(
                  children: [
                    artworkWidget,

                    const SizedBox(width: 8),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: context.colors.textPrimary,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (showSubtitle && subtitle != null) ...[
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                if (isPinned) ...[
                                  Transform.rotate(
                                    angle: 0.5,
                                    child: Icon(
                                      Icons.push_pin,
                                      size: 11,
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    subtitle!,
                                    style: TextStyle(
                                      color: context.colors.textSecondary,
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (playPosition == GenericRowPlayPosition.end)
                      Builder(
                        builder: (context) {
                          final visible = HoverRegion.of(context) ?? false;
                          final effectiveIsPlaying =
                              isPlayingSelector?.call(context) ?? isPlaying;
                          return PlaybackAffordance(
                            visible: visible,
                            isPlaying: effectiveIsPlaying,
                            onPressed: onPlay,
                          );
                        },
                      ),

                    if (trailing != null) ...[
                      const SizedBox(width: 8),
                      trailing!,
                    ],

                    const SizedBox(width: 4),
                  ],
                ),
        ),
      ),
    );
  }
}

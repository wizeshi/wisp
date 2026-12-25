// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';
import 'package:wisp/core/utils/text_parser.dart';

const double _kSubtitleLineHeight = 18;

class GenericCard extends StatelessWidget {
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

  final double? width;
  final bool isPinned;

  const GenericCard({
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
    this.width,
    this.isPinned = false,
  });

  @override
  Widget build(BuildContext context) {
    final cardRadius = context.tokens.cardRadius;

    Widget visualContent = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: artwork,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: context.colors.textPrimary,
              fontSize: 15,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: _kSubtitleLineHeight,
            child: subtitle == null
                ? null
                : _buildSubtitle(context),
          ),
        ],
      ),
    );

    Widget content = HoverRegion(
      borderRadius: cardRadius,
      cursor: isDesktopPlatform ? SystemMouseCursors.click : MouseCursor.defer,
      child: Stack(
        children: [
          // Layer 0: Visual card content
          visualContent,

          // Layer 1: InkWell overlay on top of artwork and text for visible ripples
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                mouseCursor: isDesktopPlatform ? SystemMouseCursors.click : MouseCursor.defer,
                borderRadius: cardRadius,
                onTap: onTap,
                onDoubleTap: onDoubleTap ?? onPlay,
                onLongPress: isDesktopPlatform ? null : onLongPress,
                onSecondaryTapDown: onSecondaryTapDown,
              ),
            ),
          ),

          // Layer 2: Play button on top of InkWell overlay
          if (onPlay != null)
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: AspectRatio(
                aspectRatio: 1,
                child: Builder(
                  builder: (context) => CardHoverPlayOverlay(
                    isPlaying: isPlayingSelector?.call(context) ?? isPlaying,
                    onPressed: onPlay!,
                    child: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (width != null) {
      return SizedBox(width: width, child: content);
    }
    return content;
  }

  Widget _buildSubtitle(BuildContext context) {
    final text = subtitle!;
    final textWidget = TextParser.needsParsing(text)
        ? buildParsedText(
            context,
            text,
            style: TextStyle(
              color: context.colors.textSecondary,
              fontSize: 13,
            ),
            linkStyle: TextStyle(
              color: context.colors.textSecondary,
              fontSize: 13,
              decoration: TextDecoration.underline,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : Text(
            text,
            style: TextStyle(
              color: context.colors.textSecondary,
              fontSize: 13,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );

    if (!isPinned) {
      return textWidget;
    }

    return Row(
      children: [
        Transform.rotate(
          angle: 0.5,
          child: Icon(
            Icons.push_pin,
            size: 11,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(child: textWidget),
      ],
    );
  }
}

// Copyright © 2026 wizeshi

/// Shared Like button widget
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';

import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';

class LikeButton extends StatefulWidget {
  final GenericSong? track;
  final double iconSize;
  final EdgeInsets padding;
  final BoxConstraints constraints;
  final bool showTooltip;
  final bool showIfUnliked;
  final Color? color;
  final IconData? likedIcon;
  final IconData? notLikedIcon;
  final AppStyle? style;

  /// When true, the button stays hidden until the row it's in is hovered,
  /// *except* while the track is liked, in which case it's always visible
  /// — the like-button behavior most music apps use in dense track lists
  /// (see [TrackRow]). Requires an ambient [HoverRegion] (i.e. this button
  /// needs to sit somewhere inside one) to know when that is; with none,
  /// it behaves as if never hovered.
  final bool hoverOnlyWhenUnliked;

  /// Whether to render a lightweight Material [IconButton] in [AppStyle.Original].
  final bool lightweight;

  const LikeButton({
    super.key,
    required this.track,
    this.iconSize = 18,
    this.padding = const EdgeInsets.all(4),
    this.constraints = const BoxConstraints(minWidth: 28, minHeight: 28),
    this.showTooltip = true,
    this.showIfUnliked = true,
    this.color,
    this.likedIcon,
    this.notLikedIcon,
    this.style,
    this.hoverOnlyWhenUnliked = false,
    this.lightweight = true,
  });

  @override
  State<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<LikeButton> {
  void _ensureLikedTracksLoaded() {
    final track = widget.track;
    if (track == null) return;
    final manager = context.read<MetadataManager>();
    if (!manager.hasLoadedLikedTracksFor(source: track.source)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<MetadataManager>().ensureLikedTracksLoaded(
          source: track.source,
        );
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _ensureLikedTracksLoaded();
  }

  @override
  void didUpdateWidget(covariant LikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track?.source != widget.track?.source ||
        (oldWidget.track == null && widget.track != null)) {
      _ensureLikedTracksLoaded();
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    if (track == null) {
      return const SizedBox.shrink();
    }

    final effectiveStyle = widget.style ?? context.tokens.style;
    final isApple = effectiveStyle == AppStyle.AppleMusic;

    final defaultLikedIcon =
        isApple ? CupertinoIcons.heart_fill : Icons.favorite;
    final defaultNotLikedIcon =
        isApple ? CupertinoIcons.heart : Icons.favorite_border;

    final likedIcon = widget.likedIcon ?? defaultLikedIcon;
    final notLikedIcon = widget.notLikedIcon ?? defaultNotLikedIcon;

    if (track.isNarration) {
      return const SizedBox.shrink();
    }

    return Selector<MetadataManager, bool>(
      selector: (context, manager) =>
          manager.isTrackLiked(track.id, source: track.source),
      builder: (context, isLiked, child) {
        if (!widget.showIfUnliked && !isLiked) {
          return const SizedBox.shrink();
        }

        Widget buildButton() {
          final icon = isLiked ? likedIcon : notLikedIcon;
          final color = isLiked
              ? (widget.color ?? Theme.of(context).colorScheme.primary)
              : context.colors.textPrimary;

          return GenericIconButton(
            style: effectiveStyle,
            lightweight: widget.lightweight,
            padding: widget.padding,
            constraints: widget.constraints,
            icon: Icon(
              icon,
              size: widget.iconSize,
              color: color,
              fontWeight: FontWeight.bold,
            ),
            tooltip: widget.showTooltip
                ? (isLiked
                      ? context.l10n.menuRemoveFromLikes
                      : context.l10n.menuAddToLikes)
                : null,
            onPressed: () async {
              await context.read<MetadataManager>().toggleTrackLike(track);
            },
          );
        }

        if (widget.hoverOnlyWhenUnliked) {
          return HoverVisible.builder(
            alwaysVisible: isLiked,
            placeholder: SizedBox(
              width: widget.constraints.minWidth,
              height: widget.constraints.minHeight,
            ),
            builder: (_) => buildButton(),
          );
        }

        return buildButton();
      },
    );
  }
}

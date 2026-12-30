// Copyright © 2026 wizeshi

import 'dart:collection';

import 'package:material_ui/material_ui.dart';

import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/core/l10n/formatters.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/overlay/cover_play_button.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';
import 'package:wisp/shared/widgets/overlay/waveform.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import 'package:wisp/core/utils/song_source_icon.dart';
import 'package:wisp/shared/widgets/display/hover_underline.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Where a [TrackRow]'s play/pause affordance lives. Having both the index
/// column *and* the cover art independently offer a play button is
/// redundant and visually noisy, so a row picks exactly one.
enum PlayIconLocation {
  /// The leading index/track-number column (see [TrackRow.index]) swaps to
  /// a play/pause button on hover. The cover art stays a plain,
  /// non-interactive thumbnail. This is the "Spotify style" desktop list.
  number,

  /// The cover art itself swaps to a play/pause button on hover, via the
  /// same [CoverPlayOverlay] every other row in the app uses. The index
  /// column, if present, stays a plain, static number. This is the "Apple
  /// style" list, and the right choice for any row with no index column
  /// at all (search results, artist top tracks).
  art,
}

/// A row representing a single track, used in the list-detail (playlist /
/// album) view, search results, and artist pages.
///
/// This is deliberately **not** built on top of [GenericRow]. `GenericRow`
/// is a `title` + optional `subtitle` + artwork + single play affordance —
/// exactly what an album/playlist/artist/folder row needs. A track row
/// needs a lot more than that (an artist line *and* an optional album
/// column, an optional date-added column, a duration column, a source
/// badge, an optional track-number column, download/cache state, and
/// playback state that's aware of *which view* is asking about it) and
/// none of those are things the other rows want. Bolting all of that onto
/// `GenericRow` behind a pile of nullable params would make every other
/// row's constructor harder to read for a shape only this one uses.
/// Instead, `TrackRow` reuses the same lower-level building blocks
/// `GenericRow` uses ([ArtworkThumbnail], [CoverPlayOverlay],
/// [HoverRegion]) so the two stay visually and behaviorally consistent
/// without sharing a base class.
///
/// ### "Playing" is scoped to a view, not just a track
///
/// The same song can sit in two playlists at once. If you're playing it
/// from playlist A, playlist B's row for that song must **not** show a
/// "playing" state — otherwise every list containing a song the user has
/// ever played anywhere would light up. To get this right, pass
/// [viewContext]: the [PlaybackContext] this row's *parent view* represents
/// (e.g. `PlaybackContext(type: PlaybackContextType.playlist, id:
/// playlist.id, name: playlist.title, source: playlist.source)` for a
/// playlist page, or the equivalent for an album/artist/search-results
/// view). `TrackRow` then only reports itself as current/playing when the
/// player's *actual, currently-loaded* context matches — see
/// `watchIsCurrentTrackHere` / `watchIsPlayingTrackHere` in
/// `playback_selectors.dart`, which this row calls internally. Pass `null`
/// for a view that has no stable queue identity of its own; the row will
/// then simply never highlight itself as current.
///
/// ### Extra per-track fields
///
/// Rather than a separate `PlaylistItemRow`, "date added" is just an
/// optional field here ([dateAdded] + [showDateAdded]): every other
/// difference between a plain track and a playlist entry (artists, album,
/// duration, source) is already identical, so a second widget would mostly
/// duplicate this one's layout and hover/playing logic. A caller rendering
/// playlist entries passes `dateAdded: item.addedAt, showDateAdded: true`;
/// everyone else just leaves both at their defaults.
///
/// ### Aligning with a column header
///
/// A caller that draws its own header row above a list of `TrackRow`s (see
/// list_detail.dart's `_buildListHeaderContent`) needs its header's column
/// widths, and its show/hide breakpoints, to exactly match this widget's.
/// [indexColumnWidth], [durationColumnWidth] and [dateColumnWidth] exist for
/// the widths — keep them in sync with the header rather than letting each
/// side pick its own numbers. For show/hide, a hidden column collapses to
/// nothing here (its space goes to the title, the only flexible column) —
/// it is not reserved as blank space — so the header must collapse the same
/// column the same way at the same breakpoint, or the two drift apart.
class TrackRow extends StatelessWidget {
  final GenericSong track;

  /// The playback context this row's parent view represents. Used purely
  /// to decide whether *this* row should show as current/playing — see the
  /// class doc. Not used for navigation or queueing; the caller still owns
  /// [onTap] / [onPlayPause].
  final PlaybackContext? viewContext;

  /// 0-based position of this track within its parent view's queue. When
  /// non-null, a leading number column is shown (1-based). When null, no
  /// leading column is shown at all (e.g. a compact search-result row).
  final int? index;

  /// Optional style override. When null, the row queries [PreferencesProvider.style]
  /// via context so each track row element knows which style the app uses.
  final AppStyle? style;

  /// Where the play/pause affordance appears. When null, defaults based on the active
  /// app style: [PlayIconLocation.art] for Apple Music style, or [PlayIconLocation.number]
  /// (if [index] is non-null) for Spotify style.
  final PlayIconLocation? playIconLocation;

  /// Called when the row itself (title/subtitle area or row background) is
  /// tapped. What "tap" should do — start this track fresh, or toggle
  /// playback if it's already current — is a per-view decision, so it's
  /// left entirely to the caller.
  final VoidCallback? onTap;

  /// Called from whichever element [playIconLocation] designates as the
  /// play button. When null, that element still shows hover feedback (for
  /// [PlayIconLocation.art], the cover's scrim/waveform) but isn't
  /// interactive, mirroring `GenericRow(onPlay: null)`.
  final VoidCallback? onPlayPause;

  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;

  /// Called when the album name is tapped, if [showAlbumName] is set and
  /// the track has an album. When null, the album name is plain text.
  final VoidCallback? onAlbumTap;

  /// Called on right-click / secondary tap of the album name.
  final void Function(TapDownDetails details)? onAlbumSecondaryTapDown;

  /// Called when one of the artist names in the subtitle is tapped. When
  /// null, artist names are plain (non-underlined, non-interactive) text.
  final void Function(GenericSimpleArtist artist)? onArtistTap;

  /// Called on right-click / secondary tap of one artist name. Ignored if
  /// [onArtistTap] is null.
  final void Function(GenericSimpleArtist artist, TapDownDetails details)?
  onArtistSecondaryTapDown;

  /// Called when the three-dots (more options) button is tapped.
  /// When provided in Apple Music style, renders an ellipsis button at the end of the row.
  final void Function(BuildContext buttonContext)? onMoreTap;

  final bool showArtistColumn;
  final bool showArtistInline;
  final bool showAlbumName;
  final bool showDuration;
  final bool showSource;

  /// When [showAlbumName] is true but this is also true, the album name is
  /// folded into the subtitle line next to the artist names (split evenly,
  /// see [_buildSubtitle]) instead of getting its own column. Leave false
  /// for a row that sits under a column header — a header's columns don't
  /// move, so this row's shouldn't either; the caller should instead just
  /// stop passing `showAlbumName: true` once its own layout gets tight, the
  /// same breakpoint its header already uses. Set true for a compact row
  /// with no header of its own (e.g. search results) that still wants the
  /// album name visible somewhere.
  final bool foldAlbumIntoSubtitle;

  /// Only shown when both this and [dateAdded] are set.
  final bool showDateAdded;
  final DateTime? dateAdded;

  final ArtworkSize artworkSize;
  final double height;
  final EdgeInsetsGeometry padding;

  /// Width of the leading index/play-button column. Only relevant when
  /// [index] is non-null.
  final double indexColumnWidth;

  /// Width of the duration column. Only relevant when [showDuration].
  /// When null on desktop, defaults to 70 for Apple Music style and 80 for Spotify style.
  /// When null on mobile, shrink-wraps the duration text to conserve horizontal space.
  final double? durationColumnWidth;

  /// Width of the date-added column. Only relevant when [showDateAdded] and
  /// [dateAdded] are both set — there's no reserved space for this column
  /// when it's hidden, so its width doesn't matter otherwise.
  final double dateColumnWidth;

  /// Optional trailing widget — e.g. a like button — placed after the
  /// album/date columns and before the duration/source columns, matching
  /// where a "favorite" affordance sits in most music-app track lists.
  final Widget? trailing;

  final bool isCollapsed;

  /// Whether this row is currently part of an inline multi-selection (Ctrl/Shift+Click).
  final bool isSelected;

  /// When non-null, overrides [context.watchIsCurrentTrackHere]. Useful for views
  /// like the playback queue where "current" is determined by queue position
  /// rather than parent view context.
  final bool? isCurrentOverride;

  /// When non-null, overrides [context.watchIsPlayingTrackHere].
  final bool? isPlayingOverride;

  const TrackRow({
    super.key,
    required this.track,
    this.viewContext,
    this.index,
    this.style,
    this.playIconLocation,
    this.onTap,
    this.onPlayPause,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.onAlbumTap,
    this.onAlbumSecondaryTapDown,
    this.onArtistTap,
    this.onArtistSecondaryTapDown,
    this.onMoreTap,
    this.showArtistColumn = false,
    this.showArtistInline = true,
    this.showAlbumName = false,
    this.showDuration = false,
    this.showSource = false,
    this.foldAlbumIntoSubtitle = false,
    this.showDateAdded = false,
    this.dateAdded,
    this.artworkSize = ArtworkSize.small,
    this.height = 48,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.indexColumnWidth = 32,
    this.durationColumnWidth,
    this.dateColumnWidth = 120,
    this.trailing,
    this.isCollapsed = false,
    this.isSelected = false,
    this.isCurrentOverride,
    this.isPlayingOverride,
  }) : assert(
         playIconLocation == null ||
             playIconLocation != PlayIconLocation.number ||
             index != null,
         'playIconLocation: PlayIconLocation.number needs a non-null index '
         '— otherwise there is nowhere for the play button to appear.',
       );

  static String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }

  static String _formatDateAdded(DateTime date) =>
      formatLocalizedShortDateTime(date);

  String get _artistNames => track.artists.map((a) => a.name).join(', ');

  Widget get _artwork => track.isNarration
      ? DJArtworkAvatar(size: height)
      : ArtworkThumbnail(
          source: ArtworkSource.fromUrl(track.thumbnailUrl),
          size: artworkSize,
          sizeOverride: height,
          semanticLabel: 'Artwork for ${track.title}',
        );

  double get _fontScaling => height / 48.0;

  bool _resolveIsCurrent(BuildContext context) =>
      isCurrentOverride ??
      context.watchIsCurrentTrackHere(
        trackId: track.id,
        viewContext: viewContext,
      );

  bool _resolveIsPlaying(BuildContext context) =>
      isPlayingOverride ??
      context.watchIsPlayingTrackHere(
        trackId: track.id,
        viewContext: viewContext,
      );

  /// Explicit badge + cache/download indicator + artist names (individually
  /// tappable via [onArtistTap]), in that order — matching how the old
  /// per-screen "Spotify style" row built its subtitle line.
  Widget _buildTitle(
    BuildContext context, {
    required bool isApple,
  }) {
    final titleWidget = Builder(
      builder: (context) {
        final isCurrentHere = _resolveIsCurrent(context);
        return Text(
          track.title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14 * _fontScaling,
            color: isCurrentHere
                ? Theme.of(context).colorScheme.primary
                : context.colors.textPrimary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );

    if (!isApple) {
      return titleWidget;
    }

    return Row(
      children: [
        TrackBadges(track: track, fontScaling: _fontScaling),
        Expanded(child: titleWidget),
      ],
    );
  }

  /// In Spotify style: Explicit badge + cache/download indicator + artist names (individually
  /// tappable via [onArtistTap]), in that order — matching the desktop Spotify row.
  /// In Apple Music style: Artist names only (explicit & cache indicator are placed with the title).
  Widget _buildSubtitle(
    BuildContext context, {
    required bool foldAlbum,
    required bool isApple,
  }) {
    final colors = context.colors;
    final artistWidget = _buildArtistWrap(colors);
    final Widget artistArea = foldAlbum && track.album?.title.isNotEmpty == true
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: artistWidget),
              Text(
                ' \u2022 ',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12 * _fontScaling,
                ),
              ),
              Flexible(child: _buildAlbumText(colors)),
            ],
          )
        : artistWidget;

    if (isApple) {
      return artistArea;
    }

    return Row(
      children: [
        TrackBadges(track: track, fontScaling: _fontScaling),
        Expanded(child: artistArea),
      ],
    );
  }

  Widget _buildArtistWrap(WispColors colors) {
    if (track.artists.isEmpty) {
      return const SizedBox.shrink();
    }
    final textStyle = TextStyle(
      color: colors.textSecondary,
      fontSize: 12 * _fontScaling,
    );
    if (onArtistTap == null) {
      return Text(
        _artistNames,
        style: textStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    if (track.artists.length == 1) {
      final artist = track.artists.first;
      return HoverUnderline(
        onTap: () => onArtistTap!(artist),
        onSecondaryTapDown: onArtistSecondaryTapDown == null
            ? null
            : (details) => onArtistSecondaryTapDown!(artist, details),
        builder: (hovering) => Text(
          artist.name,
          style: hovering
              ? textStyle.copyWith(decoration: TextDecoration.underline)
              : textStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || maxWidth <= 0) {
          return Text(
            _artistNames,
            style: textStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }

        final textDirection = Directionality.of(context);
        final textScaler = MediaQuery.textScalerOf(context);
        final sepWidth = _measureSingleLineWidth(
          ', ',
          textStyle,
          textDirection,
          textScaler,
        );

        final fittedChildren = <Widget>[];
        var usedWidth = 0.0;
        for (var i = 0; i < track.artists.length; i++) {
          final artist = track.artists[i];
          final needsLeadingSep = i > 0;
          final leadingWidth = needsLeadingSep ? sepWidth : 0.0;
          final artistWidth = _measureSingleLineWidth(
            artist.name,
            textStyle,
            textDirection,
            textScaler,
          );

          Widget buildArtistItem({required bool flex}) {
            final item = HoverUnderline(
              onTap: () => onArtistTap!(artist),
              onSecondaryTapDown: onArtistSecondaryTapDown == null
                  ? null
                  : (details) => onArtistSecondaryTapDown!(artist, details),
              builder: (hovering) => Text(
                artist.name,
                style: textStyle.copyWith(
                  decoration: hovering
                      ? TextDecoration.underline
                      : TextDecoration.none,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
            return flex ? Flexible(child: item) : item;
          }

          if (usedWidth + leadingWidth + artistWidth <= maxWidth) {
            if (needsLeadingSep) {
              fittedChildren.add(Text(', ', style: textStyle));
              usedWidth += sepWidth;
            }
            fittedChildren.add(buildArtistItem(flex: false));
            usedWidth += artistWidth;
          } else {
            if (needsLeadingSep && usedWidth + sepWidth < maxWidth) {
              fittedChildren.add(Text(', ', style: textStyle));
            }
            if (!needsLeadingSep || usedWidth + sepWidth < maxWidth) {
              fittedChildren.add(buildArtistItem(flex: true));
            }
            break;
          }
        }

        return Row(mainAxisSize: MainAxisSize.min, children: fittedChildren);
      },
    );
  }

  static final LinkedHashMap<String, double> _widthCache =
      LinkedHashMap<String, double>();
  static const int _maxWidthCacheEntries = 1000;

  static double _measureSingleLineWidth(
    String text,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final key =
        '$text|${style.fontSize}|${style.fontWeight?.value}|${style.fontFamily}|${textScaler.scale(1.0)}|${textDirection.index}';
    final cached = _widthCache.remove(key);
    if (cached != null) {
      _widthCache[key] = cached;
      return cached;
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    );
    try {
      painter.layout();
      final width = painter.width;
      if (_widthCache.length >= _maxWidthCacheEntries) {
        _widthCache.remove(_widthCache.keys.first);
      }
      _widthCache[key] = width;
      return width;
    } finally {
      painter.dispose();
    }
  }

  Widget _buildAlbumText(WispColors colors) {
    final album = track.album;
    if (album == null || album.title.isEmpty) {
      return const SizedBox.shrink();
    }
    final title = album.title;
    final style = TextStyle(
      color: colors.textSecondary,
      fontSize: 12 * _fontScaling,
    );
    if (onAlbumTap == null && onAlbumSecondaryTapDown == null) {
      return Text(
        title,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return HoverUnderline(
      onTap: onAlbumTap,
      onSecondaryTapDown: onAlbumSecondaryTapDown,
      builder: (hovering) => Text(
        title,
        style: style.copyWith(
          decoration: (hovering && onAlbumTap != null)
              ? TextDecoration.underline
              : TextDecoration.none,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = style != null
        ? WispStyleTokens.fromStyle(style!)
        : context.tokens;
    final isApple = tokens.isApple;
    final colors = context.colors;

    final effectivePlayIconLocation =
        playIconLocation ??
        (isApple
            ? PlayIconLocation.art
            : (index != null ? PlayIconLocation.number : PlayIconLocation.art));

    final effectiveDurationColumnWidth = durationColumnWidth ??
        (isDesktopPlatform ? tokens.trackRowDurationWidth : null);

    final artwork = _artwork;

    final accent = Theme.of(context).colorScheme.primary;
    final rowWidget = HoverRegion(
      onTap: onTap,
      onLongPress: isDesktopPlatform ? null : onLongPress,
      onSecondaryTapDown: onSecondaryTapDown,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
          padding: padding,
          child: SizedBox(
            height: height,
            child: Builder(
              builder: (context) {
                if (isCollapsed) {
                  return Center(
                    child: Semantics(
                      container: true,
                      child: Tooltip(
                        message: track.title,
                        waitDuration: const Duration(milliseconds: 500),
                        child: SizedBox(
                          height: height,
                          child: AspectRatio(
                            aspectRatio: 1,
                            child:
                                effectivePlayIconLocation == PlayIconLocation.art
                                ? Builder(
                                    builder: (context) => CoverPlayOverlay(
                                      isPlaying: _resolveIsPlaying(context),
                                      onPressed: onPlayPause,
                                      iconSize: height * 0.42,
                                      waveformSize: height * 0.32,
                                      child: artwork,
                                    ),
                                  )
                                : artwork,
                          ),
                        ),
                      ),
                    ),
                  );
                }

                final showAlbumColumn = showAlbumName && !foldAlbumIntoSubtitle;
                final showDateColumn = showDateAdded && !isApple;
                final showSubtitle =
                    !isApple ||
                    showArtistInline ||
                    (foldAlbumIntoSubtitle && showAlbumName);

                return Row(
                  children: [
                    if (index != null) ...[
                      SizedBox(
                        width: indexColumnWidth,
                        child:
                            effectivePlayIconLocation == PlayIconLocation.number
                            ? RepaintBoundary(
                                child: Builder(
                                  builder: (context) => _IndexOrPlayButton(
                                    index: index!,
                                    isPlaying: _resolveIsPlaying(context),
                                    onPressed: onPlayPause,
                                    canTogglePlay: true,
                                    fontScaling: _fontScaling,
                                    tokens: tokens,
                                  ),
                                ),
                              )
                            : _IndexOrPlayButton(
                                index: index!,
                                isPlaying: false,
                                onPressed: onPlayPause,
                                canTogglePlay: false,
                                fontScaling: _fontScaling,
                                tokens: tokens,
                              ),
                      ),
                      const SizedBox(width: 8),
                    ],

                    SizedBox(
                      height: height,
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: effectivePlayIconLocation == PlayIconLocation.art
                            ? Builder(
                                builder: (context) => CoverPlayOverlay(
                                  isPlaying: _resolveIsPlaying(context),
                                  onPressed: onPlayPause,
                                  iconSize: height * 0.42,
                                  waveformSize: height * 0.32,
                                  child: artwork,
                                ),
                              )
                            : artwork,
                      ),
                    ),

                    SizedBox(width: (height * 0.25)),

                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildTitle(
                            context,
                            isApple: isApple,
                          ),
                          if (showSubtitle) ...[
                            const SizedBox(height: 2),
                            _buildSubtitle(
                              context,
                              foldAlbum: foldAlbumIntoSubtitle && showAlbumName,
                              isApple: isApple,
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (isApple && showArtistColumn)
                      Expanded(flex: 2, child: _buildArtistWrap(colors)),

                    if (showAlbumColumn)
                      Expanded(flex: 2, child: _buildAlbumText(colors)),

                    if (showDateColumn)
                      SizedBox(
                        width: dateColumnWidth,
                        child: dateAdded != null
                            ? Text(
                                _formatDateAdded(dateAdded!),
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12 * _fontScaling,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : const SizedBox.shrink(),
                      ),

                    ?trailing,

                    if (showDuration) ...[
                      const SizedBox(width: 8),
                      if (effectiveDurationColumnWidth != null)
                        SizedBox(
                          width: effectiveDurationColumnWidth,
                          child: Text(
                            _formatDuration(track.durationSecs),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12 * _fontScaling,
                            ),
                            textAlign: TextAlign.right,
                          ),
                        )
                      else
                        Text(
                          _formatDuration(track.durationSecs),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12 * _fontScaling,
                          ),
                        ),
                    ],

                    if (showSource && !isApple) ...[
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 32,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Icon(
                            songSourceIcon(track.source),
                            size: 16,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],

                    if (onMoreTap != null)
                      SizedBox(
                        width: 48,
                        height: height,
                        child: Center(
                          child: Builder(
                            builder: (buttonContext) => GenericIconButton(
                              lightweight: true,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              minimumSize: const Size(32, 32),
                              iconSize: 18,
                              splashRadius: 16,
                              color: isApple
                                  ? Theme.of(context).colorScheme.primary
                                  : colors.textSecondary,
                              icon: Icon(tokens.moreIcon, size: 18),
                              onPressed: () => onMoreTap!(buttonContext),
                            ),
                          ),
                        ),
                      )
                  ],
                );
              },
            ),
          ),
        ),
    );
    if (!isSelected) return rowWidget;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: colors.isDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: accent.withValues(alpha: 0.45),
          width: 1,
        ),
      ),
      child: rowWidget,
    );
  }
}

/// The leading `1`, `2`, `3`... column. When [canTogglePlay] is set (i.e.
/// [TrackRow.playIconLocation] is [PlayIconLocation.number]), it swaps to a
/// play/pause button on hover on desktop, and to the same [PlayingWaveform]
/// the cover uses elsewhere when the track is playing *and* not hovered —
/// mirroring [CoverPlayOverlay]'s own button-vs-waveform logic, just with a
/// flat icon instead of a filled circular button, matching this column's
/// plain numeric style. Otherwise — including whenever the play affordance
/// lives on the cover instead — it's always a plain, static number.
class _IndexOrPlayButton extends StatelessWidget {
  final int index;
  final bool isPlaying;
  final VoidCallback? onPressed;
  final bool canTogglePlay;
  final double fontScaling;
  final WispStyleTokens tokens;

  const _IndexOrPlayButton({
    required this.index,
    required this.isPlaying,
    required this.onPressed,
    required this.canTogglePlay,
    required this.fontScaling,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final number = Text(
      '${index + 1}',
      textAlign: TextAlign.center,
      style: TextStyle(color: colors.textSecondary, fontSize: 12 * fontScaling),
    );

    if (!canTogglePlay) {
      return number;
    }

    final hovering = isDesktopPlatform && (HoverRegion.of(context) ?? false);
    final showButton = hovering && onPressed != null;
    final showWaveform = isPlaying && !showButton;

    if (showButton) {
      return Center(
        child: GenericIconButton(
          lightweight: true,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          minimumSize: const Size(32, 32),
          iconSize: 18,
          icon: Icon(isPlaying ? tokens.pauseIcon : tokens.playIcon),
          color: colors.textPrimary,
          onPressed: onPressed,
        ),
      );
    }

    if (showWaveform) {
      return Center(
        child: PlayingWaveform(
          active: true,
          color: Theme.of(context).colorScheme.primary,
          size: 14,
        ),
      );
    }

    return number;
  }
}

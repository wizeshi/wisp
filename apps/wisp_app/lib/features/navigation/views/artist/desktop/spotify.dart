// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../view.dart';

extension DesktopSpotifyArtistStyle on ArtistDetailViewState {
  Widget buildDesktopArtistContentSpotify({
    required String imageUrl,
    required String name,
    required int followers,
    required String description,
    required Color headerColor,
    required Color actionsRowColor,
  }) {
    final colors = context.colors;
    final contentSurfaceColor = colors.canvas;
    final headerInk = colors.onColor(headerColor);
    final headerSubtleInk = headerInk.withValues(alpha: 0.82);
    final monthlyListeners = artist?.monthlyListeners;

    final displayDescription = description.isEmpty
        ? 'No description available for this artist yet.'
        : removeUselessSingleNewlines(description);
    final hasAlbums = (artist?.albums ?? []).isNotEmpty;

    return Stack(
      children: [
        Positioned.fill(child: Container(color: contentSurfaceColor)),
        SafeArea(
          bottom: false,
          child: WispListView(
            key: PageStorageKey('artist_desktop_spotify_${widget.artistId}'),
            controller: scrollController,
            padding: EdgeInsets.zero,
            children: [
              Container(
                width: double.infinity,
                decoration: BoxDecoration(color: headerColor),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      ArtworkThumbnail(
                        source: ArtworkSource.fromUrl(imageUrl),
                        size: ArtworkSize.large,
                        sizeOverride: 180,
                        shape: ArtworkShape.circle,
                        fallbackIcon: CupertinoIcons.person_fill,
                        semanticLabel: 'Photo of $name',
                      ),
                      const SizedBox(width: 28),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                color: headerInk,
                                fontSize: 58,
                                height: 0.95,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              monthlyListeners != null && monthlyListeners > 0
                                  ? '${formatNumber(monthlyListeners)} monthly listeners'
                                  : '${formatNumber(followers)} followers',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: headerSubtleInk,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              buildActionsRow(
                useAppleIcons: false,
                backgroundGradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 1],
                  colors: [actionsRowColor, contentSurfaceColor],
                ),
              ),
              Container(
                width: double.infinity,
                color: contentSurfaceColor,
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    buildTopTracksSection(
                      title: 'Popular',
                      spotifyStyle: true,
                    ),
                    const SizedBox(height: 28),
                    if (hasAlbums) ...[
                      buildSpotifyAlbumsSection(isDesktop: true),
                      const SizedBox(height: 28),
                    ],
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: colors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'About $name',
                            style: TextStyle(
                              fontSize: 31,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: buildParsedText(
                                   context,
                                  displayDescription,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 15,
                                    height: 1.45,
                                  ),
                                  softWrap: true,
                                ),
                              ),
                              const SizedBox(width: 24),
                              Expanded(
                                flex: 2,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (monthlyListeners != null &&
                                        monthlyListeners > 0)
                                      buildAboutStat(
                                        'MONTHLY LISTENERS',
                                        formatNumber(monthlyListeners),
                                      ),
                                    buildAboutStat(
                                      'FOLLOWERS',
                                      formatNumber(followers),
                                    ),
                                    buildAboutStat(
                                      'ALBUMS',
                                      '${artist?.albums.length ?? 0}',
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

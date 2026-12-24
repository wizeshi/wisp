// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../view.dart';

extension DesktopOriginalArtistStyle on ArtistDetailViewState {
  Widget buildDesktopArtistContentOriginal({
    required String imageUrl,
    required String name,
    required int followers,
    required String description,
    required Color headerColor,
    required Color actionsRowColor,
  }) {
    final currentArtist = artist;
    final monthlyListeners = currentArtist?.monthlyListeners;
    final colors = context.colors;
    final contentSurfaceColor = colors.canvas;
    final topColor = Color.alphaBlend(
      headerColor.withValues(alpha: colors.isDark ? 0.35 : 0.65),
      contentSurfaceColor,
    );

    final statsParts = <String>[
      if (monthlyListeners != null && monthlyListeners > 0)
        '${formatNumber(monthlyListeners)} monthly listeners',
      if (followers > 0) '${formatNumber(followers)} followers',
    ];
    final metadataLine = statsParts.join(' • ');

    final displayDescription = description.trim().isEmpty
        ? 'No description available for this artist yet.'
        : removeUselessSingleNewlines(description.trim());
    final hasAbout =
        description.trim().isNotEmpty ||
        followers > 0 ||
        (monthlyListeners ?? 0) > 0;

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.35, 1],
                colors: [
                  topColor,
                  contentSurfaceColor,
                  contentSurfaceColor,
                ],
              ),
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: WispListView(
            key: PageStorageKey(
              'artist_desktop_original_${currentArtist?.id ?? widget.artistId}',
            ),
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 36),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: colors.isDark ? 0.35 : 0.14,
                          ),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ArtworkThumbnail(
                      source: ArtworkSource.fromUrl(imageUrl),
                      size: ArtworkSize.large,
                      sizeOverride: 200,
                      shape: ArtworkShape.circle,
                      fallbackIcon: Icons.person_rounded,
                      semanticLabel: 'Photo of $name',
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'ARTIST',
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.w800,
                            height: 1.02,
                            letterSpacing: -0.5,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (metadataLine.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            metadataLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        buildActionsRow(
                          useAppleIcons: false,
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              if (currentArtist != null && currentArtist.topSongs.isNotEmpty) ...[
                buildTopTracksSection(
                  title: 'Popular',
                  spotifyStyle: false,
                ),
                const SizedBox(height: 28),
              ],
              if (currentArtist != null && currentArtist.albums.isNotEmpty) ...[
                buildSpotifyAlbumsSection(isDesktop: true),
                const SizedBox(height: 28),
              ],
              if (hasAbout)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'About $name',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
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
                                  '${currentArtist?.albums.length ?? 0}',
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
    );
  }
}

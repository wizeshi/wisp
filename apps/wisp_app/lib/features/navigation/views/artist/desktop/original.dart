// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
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

    final hasDiscography =
        (currentArtist?.albums ?? []).isNotEmpty ||
        (currentArtist?.singles ?? []).isNotEmpty ||
        (currentArtist?.compilations ?? []).isNotEmpty;
    final hasFeaturing = (currentArtist?.featuring ?? []).isNotEmpty;
    final hasAppearsOn = (currentArtist?.appearsOn ?? []).isNotEmpty;
    final hasGallery = (currentArtist?.galleryImages ?? []).isNotEmpty;
    final hasAbout =
        description.trim().isNotEmpty ||
        followers > 0 ||
        (monthlyListeners ?? 0) > 0 ||
        hasGallery;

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
                      semanticLabel: context.l10n.artistPhotoLabel(name),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.l10n.commonArtist.toUpperCase(),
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
                  title: context.l10n.artistPopular,
                  spotifyStyle: false,
                ),
                const SizedBox(height: 28),
              ],
              if (hasDiscography) ...[
                buildDiscographySection(isDesktop: true, useGrid: false),
                const SizedBox(height: 28),
              ],
              if (hasFeaturing) ...[
                buildFeaturingSection(isDesktop: true),
                const SizedBox(height: 28),
              ],
              if (hasAppearsOn) ...[
                buildAppearsOnSection(isDesktop: true),
                const SizedBox(height: 28),
              ],
              if (hasAbout) buildAboutSection(),
            ],
          ),
        ),
      ],
    );
  }
}

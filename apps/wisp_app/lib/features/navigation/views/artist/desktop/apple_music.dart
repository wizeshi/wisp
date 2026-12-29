// Copyright © 2026 wizeshi

import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../view.dart';

extension DesktopAppleMusicArtistStyle on ArtistDetailViewState {
  Widget buildDesktopArtistContentApple({
    required String imageUrl,
    required String name,
    required int followers,
  }) {
    final colors = context.colors;
    final resolvedHeroUrl = heroImageUrl.isNotEmpty ? heroImageUrl : imageUrl;
    final hasTopSongs = (artist?.topSongs ?? []).isNotEmpty;
    final hasDiscography =
        (artist?.albums ?? []).isNotEmpty ||
        (artist?.singles ?? []).isNotEmpty ||
        (artist?.compilations ?? []).isNotEmpty;
    final hasFeaturing = (artist?.featuring ?? []).isNotEmpty;
    final hasAppearsOn = (artist?.appearsOn ?? []).isNotEmpty;

    return Stack(
      children: [
        if (resolvedHeroUrl.isNotEmpty)
          Positioned.fill(
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Opacity(
                  opacity: colors.isDark ? 0.35 : 0.25,
                  child: ArtworkThumbnail(
                    source: ArtworkSource.fromUrl(resolvedHeroUrl),
                    size: ArtworkSize.large,
                    sizeOverride: 200,
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: BorderRadius.zero,
                    errorWidget: Container(
                      color: colors.isDark
                          ? colors.artworkPlaceholder
                          : colors.canvas,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: colors.isDark
                    ? [
                        Colors.black.withValues(alpha: 0.5),
                        Colors.black.withValues(alpha: 0.9),
                      ]
                    : [
                        colors.canvas.withValues(alpha: 0.68),
                        colors.canvas.withValues(alpha: 0.96),
                      ],
              ),
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: WispCustomScrollView(
            key: PageStorageKey('artist_desktop_apple_${widget.artistId}'),
            controller: scrollController,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                  child: _buildDesktopHero(
                    name,
                    resolvedHeroUrl,
                    followers,
                    artist?.monthlyListeners,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasTopSongs) ...[
                        buildDesktopTopSongsSection(),
                        const SizedBox(height: 36),
                      ],
                      if (hasDiscography) ...[
                        buildDiscographySection(isDesktop: true, useGrid: true),
                        const SizedBox(height: 36),
                      ],
                      if (hasFeaturing) ...[
                        buildFeaturingSection(isDesktop: true),
                        const SizedBox(height: 36),
                      ],
                      if (hasAppearsOn) ...[
                        buildAppearsOnSection(isDesktop: true),
                        const SizedBox(height: 36),
                      ],
                      buildAboutSection(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopHero(
    String name,
    String imageUrl,
    int followers,
    int? monthlyListeners,
  ) {
    final subtitle = (monthlyListeners != null && monthlyListeners > 0)
        ? '${formatNumber(monthlyListeners)} monthly listeners'
        : '${formatNumber(followers)} followers';

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 360,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageUrl.isNotEmpty)
              ArtworkThumbnail(
                source: ArtworkSource.fromUrl(imageUrl),
                size: ArtworkSize.full,
                height: 360,
                width: double.infinity,
                borderRadius: BorderRadius.zero,
                errorWidget: Container(color: context.colors.artworkPlaceholder),
              )
            else
              Container(color: context.colors.artworkPlaceholder),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.05),
                    Colors.black.withValues(alpha: 0.65),
                    Colors.black.withValues(alpha: 0.92),
                  ],
                  stops: const [0, 0.62, 1],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 48,
                      height: 1.05,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: TextStyle(color: Colors.grey[300], fontSize: 14),
                  ),
                  const SizedBox(height: 18),
                  buildActionsRow(useAppleIcons: true, onDarkMedia: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

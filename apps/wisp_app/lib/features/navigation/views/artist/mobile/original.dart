// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../view.dart';

extension MobileOriginalArtistStyle on ArtistDetailViewState {
  Widget buildMobileArtistContentOriginal({
    required String imageUrl,
    required String name,
    required int followers,
    required Color headerColor,
  }) {
    final currentArtist = artist;
    final monthlyListeners = currentArtist?.monthlyListeners;
    final description = currentArtist?.description ?? '';
    final colors = context.colors;
    final topColor = Color.alphaBlend(
      headerColor.withValues(alpha: colors.isDark ? 0.35 : 0.6),
      colors.canvas,
    );

    final statsParts = <String>[
      if (monthlyListeners != null && monthlyListeners > 0)
        '${formatNumber(monthlyListeners)} monthly listeners',
      if (followers > 0) '${formatNumber(followers)} followers',
    ];
    final metadataLine = statsParts.join(' • ');

    return WispCustomScrollView(
      key: PageStorageKey(
        'artist_mobile_original_${currentArtist?.id ?? widget.artistId}',
      ),
      controller: scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + 56,
              20,
              12,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [topColor, colors.canvas],
              ),
            ),
            child: Column(
              children: [
                Container(
                  width: 196,
                  height: 196,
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
                    size: ArtworkSize.full,
                    sizeOverride: 196,
                    shape: ArtworkShape.circle,
                    fallbackIcon: Icons.person_rounded,
                    semanticLabel: context.l10n.artistPhotoLabel(name),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.06,
                  ),
                ),
                if (metadataLine.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    metadataLine,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: StickyActionBarDelegate(
            child: Container(
              color: colors.canvas,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: buildMobileActionsRow(useAppleIcons: false),
            ),
          ),
        ),
        if (currentArtist != null && currentArtist.topSongs.isNotEmpty)
          SliverToBoxAdapter(
            child: buildTopTracksSection(
              title: context.l10n.artistPopular,
              spotifyStyle: false,
            ),
          ),
        if ((currentArtist?.albums ?? []).isNotEmpty ||
            (currentArtist?.singles ?? []).isNotEmpty ||
            (currentArtist?.compilations ?? []).isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 20),
              child: buildDiscographySection(isDesktop: false, useGrid: false),
            ),
          ),
        if ((currentArtist?.featuring ?? []).isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 24),
              child: buildFeaturingSection(isDesktop: false),
            ),
          ),
        if ((currentArtist?.appearsOn ?? []).isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 24),
              child: buildAppearsOnSection(isDesktop: false),
            ),
          ),
        if (description.trim().isNotEmpty ||
            followers > 0 ||
            (monthlyListeners ?? 0) > 0 ||
            (currentArtist?.galleryImages ?? []).isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: buildAboutSection(isMobile: true),
            ),
          ),
        const MobileBottomPaddingSliver(extra: 0),
      ],
    );
  }
}

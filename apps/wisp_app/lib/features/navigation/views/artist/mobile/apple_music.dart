// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../view.dart';

extension MobileAppleMusicArtistStyle on ArtistDetailViewState {
  Widget buildMobileArtistContentApple({
    required String imageUrl,
    required String name,
    required int followers,
  }) {
    final resolvedHeroUrl = heroImageUrl.isNotEmpty ? heroImageUrl : imageUrl;
    final hasFeaturing = (artist?.featuring ?? []).isNotEmpty;
    final hasAppearsOn = (artist?.appearsOn ?? []).isNotEmpty;
    return WispCustomScrollView(
      key: PageStorageKey('artist_mobile_apple_${widget.artistId}'),
      controller: scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: _buildMobileAppleHero(
            imageUrl: resolvedHeroUrl,
            name: name,
            followers: followers,
            monthlyListeners: artist?.monthlyListeners,
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: StickyActionBarDelegate(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: context.colors.canvas,
              child: buildMobileActionsRow(useAppleIcons: true),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 26),
            child: Column(
              children: [
                buildMobileAppleTopSongsGrid(),
                const SizedBox(height: 20),
                buildMobileAppleAlbumsRow(),
                if (hasFeaturing) ...[
                  const SizedBox(height: 24),
                  buildFeaturingSection(isDesktop: false),
                ],
                if (hasAppearsOn) ...[
                  const SizedBox(height: 24),
                  buildAppearsOnSection(isDesktop: false),
                ],
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      context.l10n.artistInformation,
                      style: TextStyle(
                        color: context.colors.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      buildGalleryStrip(isMobile: true),
                      buildMobileAboutSection(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const MobileBottomPaddingSliver(extra: 0),
      ],
    );
  }

  Widget _buildMobileAppleHero({
    required String imageUrl,
    required String name,
    required int followers,
    required int? monthlyListeners,
  }) {
    final colors = context.colors;
    final subtitle = (monthlyListeners != null && monthlyListeners > 0)
        ? '${formatNumber(monthlyListeners)} monthly listeners'
        : '${formatNumber(followers)} followers';

    return SizedBox(
      height: 430,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (imageUrl.isNotEmpty)
            ArtworkThumbnail(
              source: ArtworkSource.fromUrl(imageUrl),
              size: ArtworkSize.full,
              height: 430,
              width: double.infinity,
              borderRadius: BorderRadius.zero,
              errorWidget: Container(color: colors.artworkPlaceholder),
            )
          else
            Container(color: colors.artworkPlaceholder),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.12),
                  Colors.black.withValues(alpha: 0.68),
                  colors.canvas,
                ],
                stops: const [0, 0.72, 1],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 48, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(),
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.isDark ? Colors.white : colors.textPrimary,
                      fontSize: 48,
                      height: 1.04,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: colors.isDark
                          ? Colors.grey[300]
                          : colors.textSecondary,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

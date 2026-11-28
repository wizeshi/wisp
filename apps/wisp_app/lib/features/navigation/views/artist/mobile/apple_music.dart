// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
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
    return WispCustomScrollView(
      key: PageStorageKey('artist_mobile_apple_${widget.artistId}'),
      controller: scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: _buildMobileAppleHero(
            imageUrl: imageUrl,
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
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Information',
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
                  child: buildMobileAboutSection(),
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
              errorWidget: Container(color: Colors.grey[900]),
            )
          else
            Container(color: Colors.grey[900]),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.08),
                  Colors.black.withValues(alpha: 0.72),
                  Colors.black,
                ],
                stops: const [0, 0.72, 1],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(),
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 48,
                      height: 1.04,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: TextStyle(color: Colors.grey[300], fontSize: 15),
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

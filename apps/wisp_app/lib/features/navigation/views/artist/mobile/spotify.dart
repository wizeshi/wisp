// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../view.dart';

extension MobileSpotifyArtistStyle on ArtistDetailViewState {
  Widget buildMobileArtistContentSpotify({
    required String imageUrl,
    required String name,
    required int followers,
  }) {
    const padding = 20.0;
    return Column(
      children: [
        Expanded(
          child: WispCustomScrollView(
            key: PageStorageKey('artist_mobile_spotify_${widget.artistId}'),
            controller: scrollController,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(padding, padding, padding, 0),
                  child: buildMobileHeader(
                    name,
                    imageUrl,
                    followers,
                    artist?.monthlyListeners,
                  ),
                ),
              ),
              SliverPersistentHeader(
                pinned: true,
                delegate: StickyActionBarDelegate(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: padding,
                      vertical: padding / 2,
                    ),
                    color: context.colors.canvas,
                    child: buildMobileActionsRow(useAppleIcons: false),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    buildTopTracksSection(),
                    const SizedBox(height: 24),
                    if ((artist?.albums ?? []).isNotEmpty) ...[
                      buildSpotifyAlbumsSection(isDesktop: false),
                      const SizedBox(height: 24),
                    ],
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: padding),
                  child: buildAboutSection(isMobile: true),
                ),
              ),
              const MobileBottomPaddingSliver(extra: 0),
            ],
          ),
        ),
      ],
    );
  }
}

// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/cards/artist_card.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/cards/user_card.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';
import '../view.dart';

Widget buildMobileAppleMusicUserContent(
  UserDetailViewState view,
  GenericUser user,
) {
  final children = <Widget>[
    view.buildHeroCard(user, useAppleChrome: true),
    const SizedBox(height: 16),
  ];

  if (user.publicPlaylists.isNotEmpty) {
    children.add(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: CardRail<GenericSimplePlaylist>(
          title: view.context.l10n.userPublicPlaylists,
          items: user.publicPlaylists,
          itemWidth: 180,
          itemBuilder: (context, playlist) => PlaylistCard(
            playlist: playlist.toPlaylist(),
            subtitle: view.playlistSubtitle(playlist),
          ),
        ),
      ),
    );
  }

  if (user.recentArtists.isNotEmpty) {
    children.add(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: CardRail<GenericSimpleArtist>(
          title: view.context.l10n.userRecentArtists,
          items: user.recentArtists,
          itemWidth: 180,
          itemBuilder: (context, artist) => ArtistCard(
            artist: artist,
          ),
        ),
      ),
    );
  }

  if (user.followers.isNotEmpty) {
    children.add(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: CardRail<GenericSimpleUser>(
          title: view.context.l10n.userFollowers,
          items: user.followers,
          itemWidth: 180,
          itemBuilder: (context, follower) => UserCard(
            user: follower,
            style: view.effectiveStyle,
          ),
        ),
      ),
    );
  }

  if (user.following.isNotEmpty) {
    children.add(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: CardRail<GenericSimpleUser>(
          title: view.context.l10n.userFollowing,
          items: user.following,
          itemWidth: 180,
          itemBuilder: (context, follower) => UserCard(
            user: follower,
            style: view.effectiveStyle,
          ),
        ),
      ),
    );
  }

  return WispListView(
    key: PageStorageKey('user_mobile_apple_${view.widget.userId}'),
    controller: view.scrollController,
    padding: EdgeInsets.fromLTRB(
      0,
      8,
      0,
      mobileBottomBarPadding(view.context, extra: 16),
    ),
    children: children,
  );
}

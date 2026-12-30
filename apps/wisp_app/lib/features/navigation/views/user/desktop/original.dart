// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/cards/artist_card.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/cards/user_card.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';
import '../view.dart';

Widget buildDesktopOriginalUserContent(
  UserDetailViewState view,
  GenericUser user,
) {
  final colors = view.context.colors;
  final children = <Widget>[];

  if (user.publicPlaylists.isNotEmpty) {
    children.add(
      CardRail<GenericSimplePlaylist>(
        title: view.context.l10n.userPublicPlaylists,
        items: user.publicPlaylists,
        itemWidth: 180,
        itemBuilder: (context, playlist) => PlaylistCard(
          playlist: playlist.toPlaylist(),
          subtitle: view.playlistSubtitle(playlist),
        ),
      ),
    );
  }

  if (user.recentArtists.isNotEmpty) {
    children.add(
      CardRail<GenericSimpleArtist>(
        title: view.context.l10n.userRecentArtists,
        items: user.recentArtists,
        itemWidth: 180,
        itemBuilder: (context, artist) => ArtistCard(artist: artist),
      ),
    );
  }

  if (user.followers.isNotEmpty) {
    children.add(
      CardRail<GenericSimpleUser>(
        title: view.context.l10n.userFollowers,
        items: user.followers,
        itemWidth: 180,
        itemBuilder: (context, follower) =>
            UserCard(user: follower, style: view.effectiveStyle),
      ),
    );
  }

  if (user.following.isNotEmpty) {
    children.add(
      CardRail<GenericSimpleUser>(
        title: view.context.l10n.userFollowing,
        items: user.following,
        itemWidth: 180,
        itemBuilder: (context, following) =>
            UserCard(user: following, style: view.effectiveStyle),
      ),
    );
  }

  return WispListView(
    key: PageStorageKey('user_desktop_original_${view.widget.userId}'),
    controller: view.scrollController,
    padding: const EdgeInsets.all(24),
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: view.buildHeroCard(user, useAppleChrome: false),
        ),
      ),
      if (children.isNotEmpty) ...[
        const SizedBox(height: 20),
        ...children,
      ],
    ],
  );
}

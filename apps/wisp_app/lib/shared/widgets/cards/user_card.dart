// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'generic_card.dart';

String userSubtitle(GenericSimpleUser user, {AppLocalizations? l10n, String? localeTag}) {
  final effectiveL10n = l10n ?? AppLocaleService.instance.l10n;
  if (user.isArtist) {
    return effectiveL10n.commonArtist;
  }
  if (user.isFollowed == true) {
    return effectiveL10n.commonFollowsYou;
  }
  final count = user.followerCount;
  if (count != null && count > 0) {
    final formatted = formatLocalizedCompactNumber(count, localeTag: localeTag);
    return effectiveL10n.commonFollowerCount(count, formatted);
  }
  return effectiveL10n.commonUser;
}

class UserCard extends StatelessWidget {
  final GenericSimpleUser user;
  final double? width;
  final String? subtitle;
  final AppStyle? style;

  const UserCard({
    super.key,
    required this.user,
    this.width,
    this.subtitle,
    this.style,
  });

  factory UserCard.fromUser({
    Key? key,
    required GenericUser user,
    double? width,
    String? subtitle,
    AppStyle? style,
  }) {
    return UserCard(
      key: key,
      user: GenericSimpleUser(
        id: user.id,
        source: user.source,
        displayName: user.displayName,
        avatarUrl: user.avatarUrl,
        followerCount: user.followerCount,
      ),
      width: width,
      subtitle: subtitle,
      style: style,
    );
  }

  bool get _isArtist => user.isArtist;

  void _onTap(BuildContext context) {
    if (_isArtist) {
      AppNavigation.instance.openArtist(
        context,
        artistId: user.id,
        fallbackName: user.displayName,
      );
    } else {
      AppNavigation.instance.openUser(
        context,
        userId: user.id,
        initialUser: GenericUser(
          id: user.id,
          source: user.source,
          displayName: user.displayName,
          avatarUrl: user.avatarUrl,
          followerCount: user.followerCount,
          followingCount: null,
          recentArtists: const [],
          publicPlaylists: const [],
          followers: const [],
          following: const [],
        ),
        style: style,
      );
    }
  }

  void _showContextMenu(BuildContext context, {Offset? position}) {
    if (_isArtist) {
      EntityContextMenus.showArtistMenu(
        context,
        artist: GenericSimpleArtist(
          id: user.id,
          source: user.source,
          name: user.displayName,
          thumbnailUrl: user.avatarUrl ?? '',
        ),
        globalPosition: position,
      );
    } else {
      EntityContextMenus.showUserMenu(
        context,
        user: user,
        globalPosition: position,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return GenericCard(
      title: user.displayName,
      subtitle: subtitle ??
          userSubtitle(
            user,
            l10n: l10n,
            localeTag: Localizations.maybeLocaleOf(context)?.toLanguageTag(),
          ),
      artwork: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(user.avatarUrl),
        size: ArtworkSize.large,
        shape: ArtworkShape.circle,
        fallbackIcon: Icons.person,
        semanticLabel: l10n.commonPhotoOf(user.displayName),
      ),
      onTap: () => _onTap(context),
      onSecondaryTapDown: (details) =>
          _showContextMenu(context, position: details.globalPosition),
      onLongPress: () => _showContextMenu(context),
      width: width,
    );
  }
}


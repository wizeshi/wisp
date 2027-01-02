// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/social/widgets/friends_activity_panel.dart';
import 'package:wisp/features/social/widgets/whats_new_sheet.dart';
import 'package:wisp/shared/widgets/cards/album_card.dart';
import 'package:wisp/shared/widgets/cards/artist_card.dart';
import 'package:wisp/shared/widgets/cards/episode_card.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/cards/show_card.dart';
import 'package:wisp/shared/widgets/cards/special_card.dart';
import 'package:wisp/shared/widgets/cards/track_card.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';
import 'package:wisp/shared/widgets/rows/album_row.dart';
import 'package:wisp/shared/widgets/rows/artist_row.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/rows/playlist_row.dart';
import 'package:wisp/shared/widgets/rows/show_row.dart';
import 'package:wisp/shared/widgets/rows/song_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'home_view_data.dart';

bool isRenderableHomeItem(dynamic item) => switch (item) {
  GenericPlaylist() => true,
  GenericAlbum() => true,
  GenericSimpleArtist() => true,
  GenericShow() => true,
  GenericSimpleShow() => true,
  GenericEpisode() => true,
  GenericSong() => true,
  _ => false,
};

Widget? buildHomeCard(
  dynamic item, {
  bool useSpecialCardStyle = false,
  String? specialEyebrow,
  bool compactSpecial = false,
}) {
  if (useSpecialCardStyle &&
      (item is GenericPlaylist ||
          item is GenericAlbum ||
          item is GenericSimpleArtist)) {
    return SpecialCard(
      item: item,
      eyebrow: specialEyebrow,
      compact: compactSpecial,
    );
  }
  return switch (item) {
    GenericPlaylist playlist => PlaylistCard(playlist: playlist),
    GenericAlbum album => AlbumCard(album: album),
    GenericSimpleArtist artist => ArtistCard(artist: artist),
    GenericShow show => ShowCard(show: show),
    GenericSimpleShow show => ShowCard.fromSimpleShow(show: show),
    GenericEpisode episode => EpisodeCard(episode: episode),
    GenericSong song => _HomeTrackCard(track: song),
    _ => null,
  };
}

class _HomeTrackCard extends StatelessWidget {
  final GenericSong track;

  const _HomeTrackCard({required this.track});

  @override
  Widget build(BuildContext context) {
    void play() {
      context.read<PlaybackCoordinator>().setQueue(
        [track],
        startIndex: 0,
        play: true,
      );
    }

    return TrackCard(
      track: track,
      onTap: play,
      onPlay: play,
      onLongPress: () => EntityContextMenus.showTrackMenu(
        context,
        track: track,
      ),
      onSecondaryTapDown: (details) => EntityContextMenus.showTrackMenu(
        context,
        track: track,
        globalPosition: details.globalPosition,
      ),
    );
  }
}

Widget? buildHomeSection(
  String title,
  List<dynamic> items, {
  bool showTitle = true,
  bool expandCardsToRowWidth = false,
  bool useSpecialCardStyle = false,
}) {
  final renderableItems = items.where(isRenderableHomeItem).toList(growable: false);
  if (renderableItems.isEmpty) {
    return null;
  }
  return CardRail<dynamic>(
    title: title,
    items: renderableItems,
    showTitle: showTitle,
    expandItemsToRailWidth: expandCardsToRowWidth,
    itemWidth: 200,
    itemHeight: useSpecialCardStyle ? 184 : null,
    itemBuilder: (context, item) =>
        buildHomeCard(
          item,
          useSpecialCardStyle: useSpecialCardStyle,
          specialEyebrow: title,
        ) ??
        const SizedBox.shrink(),
  );
}

String? _homeQuickTileKey(dynamic item) => switch (item) {
  GenericPlaylist(:final id) => 'playlist:$id',
  GenericAlbum(:final id) => 'album:$id',
  GenericSimpleArtist(:final id) => 'artist:$id',
  GenericShow(:final id) => 'show:$id',
  GenericSimpleShow(:final id) => 'show:$id',
  GenericEpisode(:final id) => 'episode:$id',
  GenericSong(:final id) => 'song:$id',
  _ => null,
};

List<dynamic> buildHomeQuickTileItems(HomeViewData data, {int limit = 8}) {
  final sourceItems = <dynamic>[];

  final likedPlaylist = data.savedPlaylists.cast<GenericPlaylist?>().firstWhere(
    (p) => isLikedSongsPlaylistId(p?.id),
    orElse: () => null,
  );
  if (likedPlaylist != null) {
    sourceItems.add(likedPlaylist);
  }

  if (data.homeSections.isNotEmpty) {
    sourceItems.addAll(data.homeSections.entries.first.value);
  }

  final seen = <String>{};
  final items = <dynamic>[];
  for (final item in sourceItems) {
    final key = _homeQuickTileKey(item);
    if (key == null || seen.contains(key)) continue;
    seen.add(key);
    items.add(item);
    if (items.length >= limit) break;
  }

  if (items.isNotEmpty) {
    return items;
  }

  for (final playlist in data.savedPlaylists.take(4)) {
    final key = _homeQuickTileKey(playlist);
    if (key != null && seen.add(key)) {
      items.add(playlist);
    }
  }
  for (final album in data.savedAlbums.take(4)) {
    final key = _homeQuickTileKey(album);
    if (key != null && seen.add(key) && items.length < limit) {
      items.add(album);
    }
  }
  return items;
}

Widget? buildHomeQuickTile(
  BuildContext context,
  dynamic item, {
  bool isMobile = false,
  required HomeViewActions actions,
}) {
  final tileBg = context.colors.surfaceSubtle;
  final height = isMobile ? 56.0 : 48.0;
  final playPosition =
      isMobile ? GenericRowPlayPosition.none : GenericRowPlayPosition.end;

  return switch (item) {
    GenericPlaylist playlist => PlaylistRow(
      playlist: playlist,
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
      playPosition: playPosition,
    ),
    GenericAlbum album => AlbumRow(
      album: album,
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
      playPosition: playPosition,
    ),
    GenericSimpleArtist artist => ArtistRow(
      artist: artist,
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
      playPosition: playPosition,
    ),
    GenericShow show => ShowRow(
      show: show,
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
    ),
    GenericSimpleShow show => ShowRow.fromSimpleShow(
      show: show,
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
    ),
    GenericEpisode episode => SongRow(
      song: episode.toSong(),
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
      playPosition: playPosition,
      onTap: () => actions.onPlaySong(episode.toSong()),
      onLongPress: () => actions.onShowTrackMenu(episode.toSong()),
    ),
    GenericSong song => SongRow(
      song: song,
      height: height,
      backgroundColor: tileBg,
      showSubtitle: !isMobile,
      playPosition: playPosition,
      onTap: () => actions.onPlaySong(song),
      onLongPress: () => actions.onShowTrackMenu(song),
    ),
    _ => null,
  };
}

List<Widget> buildHomeMobileHeaderActions(
  BuildContext context,
  HomeViewActions actions, {
  bool useAppleIcon = false,
}) {
  return [
    Selector<PreferencesProvider, bool>(
      selector: (context, prefs) => prefs.debugModeEnabled,
      builder: (context, debugModeEnabled, child) {
        if (!debugModeEnabled) {
          return const SizedBox.shrink();
        }
        return GenericIconButton(
          icon: Icon(
            Icons.bug_report_outlined,
            color: context.colors.textPrimary,
            size: 24,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          onPressed: actions.onOpenDebug,
        );
      },
    ),
    GenericIconButton(
      icon: Icon(
        useAppleIcon ? CupertinoIcons.settings : context.tokens.settingsIcon,
        color: context.colors.textPrimary,
        size: useAppleIcon ? 26 : 24,
      ),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      onPressed: actions.onOpenSettings,
    ),
  ];
}

Widget buildHomeMobileQuickActionPills(
  BuildContext context,
  HomeViewActions actions, {
  Color? pillBackgroundColor,
}) {
  final colors = context.colors;
  final bg = pillBackgroundColor ?? colors.surfaceSubtle;

  Widget buildPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: colors.borderSubtle)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: colors.textPrimary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        buildPill(
          icon: Symbols.headphones,
          label: context.l10n.titleBarDj,
          onTap: actions.onOpenDJ,
        ),
        Selector<MetadataManager, bool>(
          selector: (_, m) => m.hasAnyCapability(MetadataCapability.userSocial),
          builder: (context, supportsSocial, _) {
            if (!supportsSocial) return const SizedBox.shrink();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 8),
                buildPill(
                  icon: Icons.new_releases_outlined,
                  label: context.l10n.socialWhatsNew,
                  onTap: () => WhatsNewSheet.show(context),
                ),
                const SizedBox(width: 8),
                buildPill(
                  icon: Icons.group_outlined,
                  label: context.l10n.socialFriendsActivity,
                  onTap: () => FriendsActivityPanel.showSheet(context),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );
}


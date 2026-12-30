// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/views/list/view.dart'
    show SharedListType;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/services/playlist_playback_helper.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Featured horizontal card for Home hero / highlight sections.
///
/// Supports [GenericAlbum], [GenericPlaylist], and [GenericSimpleArtist].
class SpecialCard extends StatefulWidget {
  final dynamic item;
  final String? eyebrow;
  final double? width;
  final double? height;
  final bool compact;

  const SpecialCard({
    super.key,
    required this.item,
    this.eyebrow,
    this.width,
    this.height,
    this.compact = false,
  });

  @override
  State<SpecialCard> createState() => _SpecialCardState();
}

class _SpecialCardState extends State<SpecialCard> {
  ColorScheme? _palette;
  String? _lastImageUrl;
  Brightness? _lastBrightness;
  int _paletteReqId = 0;

  String get _imageUrl => switch (widget.item) {
    GenericAlbum(:final thumbnailUrl) => thumbnailUrl,
    GenericPlaylist(:final thumbnailUrl) => thumbnailUrl,
    GenericSimpleArtist(:final thumbnailUrl) => thumbnailUrl,
    _ => '',
  };

  void _ensurePalette(String imageUrl, Brightness brightness) {
    if (_lastImageUrl == imageUrl && _lastBrightness == brightness) {
      return;
    }
    _lastImageUrl = imageUrl;
    _lastBrightness = brightness;

    if (imageUrl.isEmpty) {
      _paletteReqId++;
      _palette = null;
      return;
    }

    CoverArtPaletteProvider? provider;
    try {
      provider = context.read<CoverArtPaletteProvider>();
    } on ProviderNotFoundException {
      return;
    }

    final cached = provider.cachedPaletteForImageUrl(
      imageUrl,
      brightness: brightness,
    );
    if (cached != null) {
      _paletteReqId++;
      _palette = cached;
      return;
    }

    final reqId = ++_paletteReqId;
    unawaited(
      provider.paletteForImageUrl(imageUrl, brightness: brightness).then((
        scheme,
      ) {
        if (!mounted || reqId != _paletteReqId || scheme == null) return;
        setState(() => _palette = scheme);
      }),
    );
  }

  void _openItem(BuildContext context) {
    switch (widget.item) {
      case final GenericAlbum album:
        AppNavigation.instance.openSharedList(
          context,
          id: album.id,
          type: SharedListType.album,
          initialTitle: album.title,
          initialThumbnailUrl: album.thumbnailUrl,
          source: album.source,
        );
      case final GenericPlaylist playlist:
        AppNavigation.instance.openSharedList(
          context,
          id: playlist.id,
          type: SharedListType.playlist,
          initialTitle: playlist.title,
          initialThumbnailUrl: playlist.thumbnailUrl,
          source: playlist.source,
        );
      case final GenericSimpleArtist artist:
        AppNavigation.instance.openArtist(
          context,
          artistId: artist.id,
          initialArtist: artist,
          source: artist.source,
        );
    }
  }

  Future<void> _togglePlayback(BuildContext context) async {
    switch (widget.item) {
      case final GenericAlbum album:
        final coordinator = context.read<PlaybackCoordinator>();
        final audioHandler = coordinator.audioHandler;
        if (audioHandler != null &&
            audioHandler.playbackContext?.type == PlaybackContextType.album &&
            audioHandler.playbackContext?.id == album.id) {
          if (coordinator.effectiveIsPlaying) {
            await coordinator.pause();
          } else {
            await coordinator.play();
          }
          return;
        }
        try {
          final fullAlbum = await context.read<MetadataManager>().getAlbumInfo(
            album.id,
            source: album.source,
          );
          final tracks = fullAlbum.songs ?? [];
          if (tracks.isEmpty || !context.mounted) return;
          await coordinator.setQueue(
            tracks,
            startIndex: 0,
            play: true,
            playbackContext: PlaybackContext(
              type: PlaybackContextType.album,
              name: fullAlbum.title,
              id: fullAlbum.id,
              source: fullAlbum.source,
            ),
          );
        } catch (_) {}
      case final GenericPlaylist playlist:
        await PlaylistPlaybackHelper.togglePlaylistPlayback(context, playlist);
      case final GenericSimpleArtist artist:
        final coordinator = context.read<PlaybackCoordinator>();
        final audioHandler = coordinator.audioHandler;
        if (audioHandler != null &&
            audioHandler.playbackContext?.type == PlaybackContextType.artist &&
            audioHandler.playbackContext?.id == artist.id) {
          if (coordinator.effectiveIsPlaying) {
            await coordinator.pause();
          } else {
            await coordinator.play();
          }
          return;
        }
        try {
          final fullArtist = await context
              .read<MetadataManager>()
              .getArtistInfo(artist.id, source: artist.source);
          final tracks = fullArtist.topSongs;
          if (tracks.isEmpty || !context.mounted) return;
          await coordinator.setQueue(
            tracks,
            startIndex: 0,
            play: true,
            playbackContext: PlaybackContext(
              type: PlaybackContextType.artist,
              name: fullArtist.name,
              id: fullArtist.id,
              source: fullArtist.source,
            ),
          );
        } catch (_) {}
    }
  }

  void _showContextMenu(BuildContext context, {Offset? globalPosition}) {
    switch (widget.item) {
      case final GenericAlbum album:
        EntityContextMenus.showAlbumMenu(
          context,
          album: album,
          globalPosition: globalPosition,
        );
      case final GenericPlaylist playlist:
        EntityContextMenus.showPlaylistMenu(
          context,
          playlist: playlist,
          globalPosition: globalPosition,
        );
      case final GenericSimpleArtist artist:
        EntityContextMenus.showArtistMenu(
          context,
          artist: artist,
          globalPosition: globalPosition,
        );
    }
  }

  bool _watchIsPlaying(BuildContext context) {
    try {
      return switch (widget.item) {
        final GenericAlbum album => context.watchIsPlayingAlbum(
          albumId: album.id,
          albumTitle: album.title,
        ),
        final GenericPlaylist playlist => context.watchIsPlayingPlaylist(
          playlistId: playlist.id,
          playlistTitle: playlist.title,
        ),
        final GenericSimpleArtist artist => context.watchIsPlayingArtist(
          artistId: artist.id,
          artistName: artist.name,
        ),
        _ => false,
      };
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final colors = context.colors;
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;

    _ensurePalette(_imageUrl, colors.brightness);

    final String kindLabel;
    final String title;
    final String subtitle;
    final Widget artwork;

    switch (item) {
      case final GenericAlbum album:
        kindLabel = context.l10n.commonAlbum.toUpperCase();
        title = album.title;
        subtitle = album.artists.map((artist) => artist.name).join(', ');
        artwork = ArtworkThumbnail(
          source: ArtworkSource.fromUrl(album.thumbnailUrl),
          size: ArtworkSize.large,
          borderRadius: tokens.artworkRadius,
          fallbackIcon: Icons.album,
          semanticLabel: context.l10n.commonArtworkFor(album.title),
        );
      case final GenericPlaylist playlist:
        kindLabel = context.l10n.commonPlaylist.toUpperCase();
        title = playlist.title;
        subtitle = playlistSubtitle(playlist);
        final isLiked =
            playlist.title == 'Liked Songs' ||
            isLikedSongsPlaylistId(playlist.id);
        artwork = isLiked
            ? ClipRRect(
                borderRadius: tokens.artworkRadius,
                child: const LikedSongsArt(),
              )
            : ArtworkThumbnail(
                source: ArtworkSource.fromUrl(playlist.thumbnailUrl),
                size: ArtworkSize.large,
                borderRadius: tokens.artworkRadius,
                fallbackIcon: Icons.playlist_play,
                semanticLabel: context.l10n.commonArtworkFor(playlist.title),
              );
      case final GenericSimpleArtist artist:
        kindLabel = context.l10n.commonArtist.toUpperCase();
        title = artist.name;
        subtitle = context.l10n.commonArtist;
        artwork = ArtworkThumbnail(
          source: ArtworkSource.fromUrl(artist.thumbnailUrl),
          size: ArtworkSize.large,
          shape: ArtworkShape.circle,
          fallbackIcon: Icons.person,
          semanticLabel: context.l10n.commonPhotoOf(artist.name),
        );
      default:
        return const SizedBox.shrink();
    }

    final tintSource = _palette?.primary;
    final gradientStart = tintSource != null
        ? colors.tintedHeader(tintSource)
        : colors.surfaceElevated;
    final gradientEnd = tintSource != null
        ? colors.tintedSubtle(tintSource)
        : colors.surface;
    final effectiveEyebrow = (widget.eyebrow != null &&
            widget.eyebrow!.trim().isNotEmpty)
        ? widget.eyebrow!.trim().toUpperCase()
        : kindLabel;
    final pad = widget.compact ? 12.0 : 16.0;
    final radius = tokens.cardRadius;

    Widget card = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [gradientStart, gradientEnd],
        ),
        border: Border.all(
          color: colors.borderSubtle,
          width: tokens.isApple ? 0.75 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: () => _openItem(context),
          onDoubleTap: () => unawaited(_togglePlayback(context)),
          onLongPress: isDesktopPlatform
              ? null
              : () => _showContextMenu(context),
          onSecondaryTapDown: (details) => _showContextMenu(
            context,
            globalPosition: details.globalPosition,
          ),
          child: Padding(
            padding: EdgeInsets.all(pad),
            child: Row(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: artwork,
                ),
                SizedBox(width: widget.compact ? 12 : 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              effectiveEyebrow,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              title,
                              maxLines: widget.compact ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: widget.compact ? 16 : 20,
                                fontWeight: FontWeight.bold,
                                height: 1.15,
                                color: colors.textPrimary,
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                subtitle,
                                maxLines: widget.compact ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: widget.compact ? 12 : 13,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: RepaintBoundary(
                          child: Builder(
                            builder: (context) {
                              final isPlaying = _watchIsPlaying(context);
                              return GenericFilledButton.icon(
                                icon: Icon(
                                  isPlaying
                                      ? tokens.pauseIcon
                                      : tokens.playIcon,
                                  size: widget.compact ? 16 : 18,
                                ),
                                label: Text(
                                  isPlaying
                                      ? context.l10n.commonPause
                                      : context.l10n.commonPlay,
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: widget.compact ? 12 : 16,
                                  vertical: widget.compact ? 6 : 8,
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    unawaited(_togglePlayback(context)),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return card;
  }
}

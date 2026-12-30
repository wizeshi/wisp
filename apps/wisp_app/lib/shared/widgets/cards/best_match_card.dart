// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/overlay/cover_play_button.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';

/// A card representing the best match / top result in search.
///
/// Supports tracks, artists, albums, and playlists, and adapts to both
/// Spotify and Apple Music styles, as well as desktop and mobile layouts.
class BestMatchCard extends StatelessWidget {
  final SearchBestMatch bestMatch;
  final bool isMobile;
  final double? height;
  final AppStyle? style;
  final VoidCallback? onTap;
  final VoidCallback? onPlay;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;

  const BestMatchCard({
    super.key,
    required this.bestMatch,
    this.isMobile = false,
    this.height,
    this.style,
    this.onTap,
    this.onPlay,
    this.onLongPress,
    this.onSecondaryTapDown,
  });

  void _showContextMenu(BuildContext context, {Offset? globalPosition}) {
    switch (bestMatch.kind) {
      case SearchBestMatchKind.track:
        final track = bestMatch.track;
        if (track != null) {
          EntityContextMenus.showTrackMenu(
            context,
            track: track,
            globalPosition: globalPosition,
          );
        }
      case SearchBestMatchKind.artist:
        final artist = bestMatch.artist;
        if (artist != null) {
          EntityContextMenus.showArtistMenu(
            context,
            artist: artist,
            globalPosition: globalPosition,
          );
        }
      case SearchBestMatchKind.album:
        final album = bestMatch.album;
        if (album != null) {
          EntityContextMenus.showAlbumMenu(
            context,
            album: album,
            globalPosition: globalPosition,
          );
        }
      case SearchBestMatchKind.playlist:
        final playlist = bestMatch.playlist;
        if (playlist != null) {
          EntityContextMenus.showPlaylistMenu(
            context,
            playlist: playlist,
            globalPosition: globalPosition,
          );
        }
      case SearchBestMatchKind.show:
      case SearchBestMatchKind.episode:
        break;
    }
  }

  void _defaultTap(BuildContext context) {
    switch (bestMatch.kind) {
      case SearchBestMatchKind.track:
        final track = bestMatch.track;
        if (track == null) return;
        final album = track.album;
        if (album != null && album.id.trim().isNotEmpty) {
          AppNavigation.instance.openSharedList(
            context,
            id: album.id,
            type: SharedListType.album,
            initialTitle: album.title,
            initialThumbnailUrl: album.thumbnailUrl,
            source: album.source.isNotEmpty ? album.source : track.source,
          );
        } else if (onPlay != null) {
          onPlay!();
        } else if (track.artists.isNotEmpty) {
          final artist = track.artists.first;
          AppNavigation.instance.openArtist(
            context,
            artistId: artist.id,
            initialArtist: artist,
            source: artist.source.isNotEmpty ? artist.source : track.source,
          );
        }
      case SearchBestMatchKind.artist:
        final artist = bestMatch.artist;
        if (artist == null) return;
        AppNavigation.instance.openArtist(
          context,
          artistId: artist.id,
          initialArtist: artist,
          source: artist.source,
        );
      case SearchBestMatchKind.album:
        final album = bestMatch.album;
        if (album == null) return;
        AppNavigation.instance.openSharedList(
          context,
          id: album.id,
          type: SharedListType.album,
          initialTitle: album.title,
          initialThumbnailUrl: album.thumbnailUrl,
          source: album.source,
        );
      case SearchBestMatchKind.playlist:
        final playlist = bestMatch.playlist;
        if (playlist == null) return;
        AppNavigation.instance.openSharedList(
          context,
          id: playlist.id,
          type: SharedListType.playlist,
          initialTitle: playlist.title,
          initialThumbnailUrl: playlist.thumbnailUrl,
          source: playlist.source,
        );
      case SearchBestMatchKind.show:
        final show = bestMatch.show;
        if (show == null) return;
        AppNavigation.instance.openShow(
          context,
          showId: show.id,
          source: show.source,
        );
      case SearchBestMatchKind.episode:
        final episode = bestMatch.episode;
        if (episode == null) return;
        AppNavigation.instance.openEpisode(
          context,
          episodeId: episode.id,
          source: episode.source,
        );
    }
  }

  bool _watchIsPlaying(BuildContext context) {
    return switch (bestMatch.kind) {
      SearchBestMatchKind.track => context.watchIsPlayingTrack(
        bestMatch.track!.id,
      ),
      SearchBestMatchKind.artist => context.watchIsPlayingArtist(
        artistId: bestMatch.artist!.id,
        artistName: bestMatch.artist!.name,
      ),
      SearchBestMatchKind.album => context.watchIsPlayingAlbum(
        albumId: bestMatch.album!.id,
        albumTitle: bestMatch.album!.title,
      ),
      SearchBestMatchKind.playlist => context.watchIsPlayingPlaylist(
        playlistId: bestMatch.playlist!.id,
        playlistTitle: bestMatch.playlist!.title,
      ),
      SearchBestMatchKind.show => false,
      SearchBestMatchKind.episode => context.watchIsPlayingTrack(
        bestMatch.episode!.id,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens =
        style != null ? WispStyleTokens.fromStyle(style!) : context.tokens;
    final isApple = tokens.isApple;

    final String title;
    final String subtitle;
    final String imageUrl;
    final String kindLabel;
    final bool isArtist = bestMatch.kind == SearchBestMatchKind.artist;

    final l10n = context.l10n;
    switch (bestMatch.kind) {
      case SearchBestMatchKind.track:
        final track = bestMatch.track!;
        title = track.title;
        subtitle = track.artists.map((a) => a.name).join(', ');
        imageUrl = track.thumbnailUrl;
        kindLabel = l10n.commonSong;
      case SearchBestMatchKind.artist:
        final artist = bestMatch.artist!;
        title = artist.name;
        subtitle = l10n.commonArtist;
        imageUrl = artist.thumbnailUrl;
        kindLabel = l10n.commonArtist;
      case SearchBestMatchKind.album:
        final album = bestMatch.album!;
        title = album.title;
        subtitle = album.artists.map((a) => a.name).join(', ');
        imageUrl = album.thumbnailUrl;
        kindLabel = l10n.commonAlbum;
      case SearchBestMatchKind.playlist:
        final playlist = bestMatch.playlist!;
        title = playlist.title;
        subtitle = playlist.author.displayName;
        imageUrl = playlist.thumbnailUrl;
        kindLabel = l10n.commonPlaylist;
      case SearchBestMatchKind.show:
        final show = bestMatch.show!;
        title = show.title;
        subtitle = show.publisher;
        imageUrl = show.thumbnailUrl;
        kindLabel = show.isAudiobook ? l10n.commonAudiobook : l10n.commonPodcast;
      case SearchBestMatchKind.episode:
        final episode = bestMatch.episode!;
        title = episode.title;
        subtitle = episode.showName;
        imageUrl = episode.thumbnailUrl;
        kindLabel = l10n.commonEpisode;
    }

    final handleTap = onTap ?? () => _defaultTap(context);
    final handleSecondaryTap = onSecondaryTapDown ??
        (details) => _showContextMenu(
              context,
              globalPosition: details.globalPosition,
            );
    final handleLongPress = onLongPress ?? () => _showContextMenu(context);

    if (isMobile) {
      return _buildMobileCard(
        context: context,
        title: title,
        subtitle: subtitle,
        imageUrl: imageUrl,
        isArtist: isArtist,
        onTap: handleTap,
        onSecondaryTapDown: handleSecondaryTap,
        onLongPress: handleLongPress,
      );
    }

    return _buildDesktopCard(
      context: context,
      tokens: tokens,
      title: title,
      subtitle: subtitle,
      imageUrl: imageUrl,
      kindLabel: kindLabel,
      isArtist: isArtist,
      isApple: isApple,
      onTap: handleTap,
      onSecondaryTapDown: handleSecondaryTap,
      onLongPress: handleLongPress,
    );
  }

  Widget _buildMobileCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required String imageUrl,
    required bool isArtist,
    required VoidCallback onTap,
    required GestureTapDownCallback onSecondaryTapDown,
    required VoidCallback onLongPress,
  }) {
    final artwork = ArtworkThumbnail(
      source: ArtworkSource.fromUrl(imageUrl),
      size: ArtworkSize.medium,
      sizeOverride: 56,
      shape: isArtist ? ArtworkShape.circle : ArtworkShape.rounded,
      fallbackIcon: isArtist ? context.tokens.personIcon : Icons.music_note,
      semanticLabel: 'Artwork for $title',
    );

    return GestureDetector(
      onSecondaryTapDown: onSecondaryTapDown,
      onLongPress: onLongPress,
      child: InkWell(
        onTap: onTap,
        borderRadius: context.tokens.cardRadius,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.colors.surfaceSubtle,
            borderRadius: context.tokens.cardRadius,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: Builder(
                  builder: (context) => CoverPlayOverlay(
                    isPlaying: _watchIsPlaying(context),
                    onPressed: onPlay,
                    waveformSize: 18,
                    child: artwork,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopCard({
    required BuildContext context,
    required WispStyleTokens tokens,
    required String title,
    required String subtitle,
    required String imageUrl,
    required String kindLabel,
    required bool isArtist,
    required bool isApple,
    required VoidCallback onTap,
    required GestureTapDownCallback onSecondaryTapDown,
    required VoidCallback onLongPress,
  }) {
    final colors = context.colors;
    final isOriginal = tokens.style == AppStyle.Original;

    final staticContent = Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: AspectRatio(
                aspectRatio: 1.0,
                child: ArtworkThumbnail(
                  source: ArtworkSource.fromUrl(imageUrl),
                  size: ArtworkSize.large,
                  shape: isArtist ? ArtworkShape.circle : ArtworkShape.rounded,
                  fallbackIcon: isArtist ? tokens.personIcon : Icons.music_note,
                  semanticLabel: context.l10n.commonArtworkFor(title),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 30,
              fontWeight: FontWeight.w700,
              height: 1.05,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: colors.isDark
                      ? Colors.black.withValues(alpha: 0.4)
                      : colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  kindLabel,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return HoverRegion(
      onTap: onTap,
      onSecondaryTapDown: onSecondaryTapDown,
      onLongPress: isDesktopPlatform ? null : onLongPress,
      borderRadius: tokens.cardRadius,
      child: SizedBox(
        width: double.infinity,
        height: height ?? double.infinity,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: Builder(
                builder: (context) {
                  final isHovered = HoverRegion.of(context) ?? false;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: isHovered
                          ? colors.hoverOverlay
                          : (isOriginal ? colors.surface : colors.surfaceSubtle),
                      borderRadius: tokens.cardRadius,
                      border: (isApple || isOriginal)
                          ? Border.all(color: colors.borderSubtle)
                          : null,
                    ),
                  );
                },
              ),
            ),
            staticContent,
            if (onPlay != null)
              Positioned(
                right: 8,
                bottom: 8,
                child: _BestMatchPlayButton(
                  watchIsPlaying: _watchIsPlaying,
                  tokens: tokens,
                  onPlay: onPlay!,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BestMatchPlayButton extends StatelessWidget {
  final bool Function(BuildContext) watchIsPlaying;
  final WispStyleTokens tokens;
  final VoidCallback onPlay;

  const _BestMatchPlayButton({
    required this.watchIsPlaying,
    required this.tokens,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHovered = HoverRegion.of(context) ?? false;
    final isPlaying = watchIsPlaying(context);

    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: !isHovered && !isPlaying,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          offset: (isHovered || isPlaying)
              ? Offset.zero
              : const Offset(0, 0.4),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 140),
            opacity: (isHovered || isPlaying) ? 1 : 0,
            child: Material(
              elevation: 8,
              shape: const CircleBorder(),
              color: theme.colorScheme.primary,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPlay,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(
                    isPlaying ? tokens.pauseIcon : tokens.playIcon,
                    color: theme.colorScheme.onPrimary,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

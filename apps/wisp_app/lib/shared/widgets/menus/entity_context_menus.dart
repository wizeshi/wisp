// Copyright © 2026 wizeshi

library;

import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;

import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart' as global_audio_player;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'adaptive_context_menu.dart';
import 'playlist_folder_modals.dart';
import 'inspect_dialog.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

class EntityContextMenus {
  static String _idWithoutPrefix(String id) {
    if (!id.contains(':')) return id;
    return id.split(':').last;
  }

  static Future<void> copyShareUrl(
    BuildContext context, {
    required String source,
    required String type,
    required String id,
  }) async {
    final cleanId = _idWithoutPrefix(id);
    final metadataManager = context.read<MetadataManager>();
    final url = await metadataManager.getShareUrl(
      source: source,
      type: type,
      id: cleanId,
    );
    if (!context.mounted) return;
    if (url == null || url.isEmpty) {
      context.showWarningAlert('Share URL is not supported by this cartridge');
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    context.showSuccessAlert('Link copied to clipboard');
  }

  /// Shows the track context menu with an optional "Enable/Disable Animated Canvas"
  /// action when the track's metadata cartridge supports canvas videos.
  static Future<void> showTrackMenuWithCanvasToggle(
    BuildContext context, {
    required GenericSong track,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final prefs = context.read<PreferencesProvider>();
    final canvasEnabled = prefs.animatedCanvasEnabled;
    final supportsCanvas = context.read<MetadataManager>().hasCapability(
      MetadataCapability.canvas,
      source: track.source,
    );
    await showTrackMenu(
      context,
      track: track,
      globalPosition: globalPosition,
      anchorRect: anchorRect,
      onBeforeNavigate: () =>
          AppNavigation.instance.disableFullPlayerDesktopMode(),
      additionalActions: [
        if (supportsCanvas && !track.isNarration)
          ContextMenuAction(
            id: 'toggle-animated-canvas-pref',
            label: canvasEnabled
                ? 'Disable Animated Canvas'
                : 'Enable Animated Canvas',
            icon: canvasEnabled
                ? Icons.motion_photos_off
                : Icons.motion_photos_on,
            onSelected: (_) {
              unawaited(prefs.setAnimatedCanvasEnabled(!canvasEnabled));
            },
          ),
      ],
    );
  }

  /// Builds a unified mobile context menu header with entity artwork,
  /// title/subtitle metadata, and the source cartridge icon.
  static Widget _buildMobilePreviewHeader(
    BuildContext context, {
    required String title,
    String? subtitle,
    required String thumbnailUrl,
    required String source,
    required IconData fallbackIcon,
    bool circularArtwork = false,
    bool isLikedPlaylist = false,
  }) {
    final colors = context.colors;

    final Widget framedArtwork = isLikedPlaylist
        ? ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: const SizedBox(width: 52, height: 52, child: LikedSongsArt()),
          )
        : ArtworkThumbnail(
            source: ArtworkSource.fromUrl(thumbnailUrl),
            size: ArtworkSize.small,
            sizeOverride: 52,
            shape: circularArtwork ? ArtworkShape.circle : ArtworkShape.rounded,
            borderRadius: circularArtwork ? null : BorderRadius.circular(8),
            fallbackIcon: fallbackIcon,
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(
        children: [
          framedArtwork,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          CartridgeIcon(
            cartridgeId: source,
            type: 'metadata',
            size: 22,
            color: colors.textSecondary,
            fallbackIcon: source.toLowerCase() == 'local'
                ? Icons.folder_outlined
                : Icons.music_note,
          ),
        ],
      ),
    );
  }

  static Future<List<GenericSong>> _resolveAllPlaylistTracks(
    BuildContext context,
    GenericPlaylist playlist,
  ) async {
    try {
      final metadataManager = context.read<MetadataManager>();
      final items = <PlaylistItem>[...?(playlist.songs)];

      if (items.isEmpty) {
        final firstPage = await metadataManager.getPlaylistInfo(
          playlist.id,
          offset: 0,
          limit: 50,
          source: playlist.source,
        );
        items.addAll(firstPage.songs ?? const []);
      }

      int offset = items.length;
      final total = playlist.total;
      while (total != null && offset < total) {
        final morePlaylist = await metadataManager.getPlaylistInfo(
          playlist.id,
          offset: offset,
          limit: 50,
          source: playlist.source,
        );
        final more = morePlaylist.songs ?? const <PlaylistItem>[];
        if (more.isEmpty) break;
        items.addAll(more);
        offset = items.length;
        if (more.length < 50) break;
      }

      return items
          .map(
            (item) => GenericSong(
              id: item.id,
              source: item.source,
              title: item.title,
              artists: item.artists,
              thumbnailUrl: item.thumbnailUrl,
              explicit: item.explicit,
              album: item.album,
              durationSecs: item.durationSecs,
            ),
          )
          .toList();
    } catch (_) {
      return playlist.songs
              ?.map(
                (item) => GenericSong(
                  id: item.id,
                  source: item.source,
                  title: item.title,
                  artists: item.artists,
                  thumbnailUrl: item.thumbnailUrl,
                  explicit: item.explicit,
                  album: item.album,
                  durationSecs: item.durationSecs,
                ),
              )
              .toList() ??
          const <GenericSong>[];
    }
  }

  static Future<List<GenericSong>> _resolvePlaylistTracks(
    BuildContext context,
    GenericPlaylist playlist,
  ) async {
    final fromModel =
        playlist.songs
            ?.map(
              (item) => GenericSong(
                id: item.id,
                source: item.source,
                title: item.title,
                artists: item.artists,
                thumbnailUrl: item.thumbnailUrl,
                explicit: item.explicit,
                album: item.album,
                durationSecs: item.durationSecs,
              ),
            )
            .toList() ??
        const <GenericSong>[];
    if (fromModel.isNotEmpty) return fromModel;
    try {
      final metadataManager = context.read<MetadataManager>();
      final full = await metadataManager.getPlaylistInfo(
        playlist.id,
        source: playlist.source,
      );
      return full.songs
              ?.map(
                (item) => GenericSong(
                  id: item.id,
                  source: item.source,
                  title: item.title,
                  artists: item.artists,
                  thumbnailUrl: item.thumbnailUrl,
                  explicit: item.explicit,
                  album: item.album,
                  durationSecs: item.durationSecs,
                ),
              )
              .toList() ??
          const <GenericSong>[];
    } catch (_) {
      return const <GenericSong>[];
    }
  }

  static Future<List<GenericSong>> _resolveAlbumTracks(
    BuildContext context,
    GenericAlbum album,
  ) async {
    final fromModel = album.songs ?? const <GenericSong>[];
    if (fromModel.isNotEmpty) return fromModel;
    try {
      final metadataManager = context.read<MetadataManager>();
      final full = await metadataManager.getAlbumInfo(
        album.id,
        source: album.source,
      );
      return full.songs ?? const <GenericSong>[];
    } catch (_) {
      return const <GenericSong>[];
    }
  }

  static Future<void> _appendTracksToQueue(
    BuildContext context,
    List<GenericSong> tracks,
  ) async {
    if (tracks.isEmpty) {
      context.showWarningAlert('No tracks available');
      return;
    }
    final player = context.read<global_audio_player.WispAudioHandler>();

    final mergedQueue = List<GenericSong>.from(player.queueTracks);
    final seen = mergedQueue
        .map((track) => '${track.source}:${track.id}')
        .toSet();

    var added = 0;
    for (final track in tracks) {
      final key = '${track.source}:${track.id}';
      if (seen.add(key)) {
        mergedQueue.add(track);
        added += 1;
      }
    }

    if (added == 0) {
      context.showInfoAlert('All tracks are already in queue');
      return;
    }

    var startIndex = 0;
    final currentTrackId = player.currentTrack?.id;
    if (currentTrackId != null) {
      final found = mergedQueue.indexWhere(
        (track) => track.id == currentTrackId,
      );
      if (found >= 0) startIndex = found;
    }

    await context.read<PlaybackCoordinator>().setQueue(
      mergedQueue,
      startIndex: startIndex,
      play: player.currentTrack != null ? player.isPlaying : false,
      playbackContext: player.playbackContext,
      shuffleEnabled: player.shuffleEnabled,
      originalQueue: player.shuffleEnabled
          ? List<GenericSong>.from(player.originalQueueTracks)
          : null,
    );

    if (!context.mounted) return;
    context.showSuccessAlert('Added $added track${added == 1 ? '' : 's'} to queue');
  }

  static List<ContextMenuAction> _buildAddToPlaylistActions(
    BuildContext context, {
    required GenericSong track,
  }) {
    final localState = context.read<LocalPlaylistState>();
    final libraryState = context.read<LibraryState>();
    final metadataManager = context.read<MetadataManager>();
    final userDisplayName = metadataManager.userDisplayName ?? '';
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final allPlaylists = libraryState.playlists;
    final candidates = allPlaylists.where((p) {
      if (isLikedSongsPlaylistId(p.id)) return false;
      if (localState.isLocalPlaylistId(p.id)) return true;
      if (userDisplayName.isNotEmpty &&
          p.author.displayName.trim().toLowerCase() ==
              userDisplayName.trim().toLowerCase()) {
        return true;
      }
      return false;
    }).toList();

    return [
      ContextMenuAction(
        id: 'new-playlist',
        label: 'New playlist',
        icon: Icons.add,
        onSelected: (ctx) async {
          final newPlaylist =
              await PlaylistFolderModals.showCreatePlaylistDialog(ctx);
          if (newPlaylist != null && ctx.mounted) {
            await ctx
                .read<LocalPlaylistState>()
                .addTrackFromSong(newPlaylist.id, track);
            if (ctx.mounted) {
              ctx.showSuccessAlert('Created and added to ${newPlaylist.title}');
            }
          }
        },
      ),
      for (final playlist in candidates)
        _buildPlaylistItemAction(
          context,
          playlist: playlist,
          track: track,
          activeIconColor: activeIconColor,
        ),
    ];
  }

  static ContextMenuAction _buildPlaylistItemAction(
    BuildContext context, {
    required GenericPlaylist playlist,
    required GenericSong track,
    required Color activeIconColor,
  }) {
    final colors = context.colors;
    return ContextMenuAction(
      id: 'add-to-${playlist.id}',
      label: playlist.title,
      keepOpenOnSelect: true,
      customLeading: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(playlist.thumbnailUrl),
        size: ArtworkSize.tiny,
        sizeOverride: 24,
        borderRadius: BorderRadius.circular(4),
        fallbackIcon: Icons.playlist_play,
        errorWidget: Icon(
          Icons.playlist_play,
          size: 18,
          color: colors.textSecondary,
        ),
      ),
      customTrailingBuilder: (tileCtx) {
        final mutedColor = tileCtx.colors.textMuted;
        final isLocal = tileCtx.read<LocalPlaylistState>().isLocalPlaylistId(
          playlist.id,
        );
        if (isLocal) {
          return Selector<LocalPlaylistState, bool>(
            selector: (_, local) => local.hasTrack(playlist.id, track.id),
            builder: (_, inPlaylist, _) => Icon(
              inPlaylist ? Icons.check_circle : Icons.radio_button_unchecked,
              color: inPlaylist ? activeIconColor : mutedColor,
              size: 20,
            ),
          );
        }

        return Selector<LibraryState, int>(
          selector: (_, libraryState) {
            final current = libraryState.playlists.firstWhere(
              (p) => p.id == playlist.id,
              orElse: () => playlist,
            );

            final trackIndex = libraryState.getPlaylistTrackIndex(current.id);
            final songs = current.songs;
            final clean = track.id.contains(':')
                ? track.id.split(':').last
                : track.id;

            if (trackIndex != null && trackIndex.tracks.isNotEmpty) {
              if (trackIndex.containsTrack(track.id)) return 1;
              final total = current.total ?? trackIndex.tracks.length;
              return total <= trackIndex.tracks.length ? 0 : 2;
            }

            if (songs != null && songs.isNotEmpty) {
              final inPlaylist = songs.any((s) {
                final sClean = s.id.contains(':')
                    ? s.id.split(':').last
                    : s.id;
                return s.id == track.id || sClean == clean;
              });
              if (inPlaylist) return 1;
              final total = current.total ?? songs.length;
              return total <= songs.length ? 0 : 2;
            }

            return 0;
          },
          builder: (_, status, _) => switch (status) {
            1 => Icon(Icons.check_circle, color: activeIconColor, size: 20),
            2 => Icon(
              Icons.remove_circle_outline,
              color: mutedColor,
              size: 20,
            ),
            _ => Icon(
              Icons.radio_button_unchecked,
              color: mutedColor,
              size: 20,
            ),
          },
        );
      },
      onSelected: (ctx) async {
        final local = ctx.read<LocalPlaylistState>();
        final metadata = ctx.read<MetadataManager>();
        final library = ctx.read<LibraryState>();
        final isLocal = local.isLocalPlaylistId(playlist.id);

        if (isLocal) {
          final inPlaylist = local.hasTrack(playlist.id, track.id);
          if (inPlaylist) {
            await local.removeTrack(playlist.id, track.id);
            if (ctx.mounted) {
              ctx.showSuccessAlert('Removed from ${playlist.title}');
            }
          } else {
            await local.addTrackFromSong(playlist.id, track);
            if (ctx.mounted) {
              ctx.showSuccessAlert('Added to ${playlist.title}');
            }
          }
          return;
        }

        final current = library.playlists.firstWhere(
          (p) => p.id == playlist.id,
          orElse: () => playlist,
        );
        var trackIndex = library.getPlaylistTrackIndex(current.id);

        // If songs have not been hydrated yet, fetch first page
        if (trackIndex == null || trackIndex.tracks.isEmpty) {
          try {
            final fetched = await metadata.getPlaylistInfo(
              current.id,
              source: current.source,
              limit: 100,
              policy: MetadataFetchPolicy.refreshIfExpired,
            );
            if (fetched.songs != null && fetched.songs!.isNotEmpty) {
              library.updatePlaylistSongs(current.id, fetched.songs!);
              trackIndex = library.getPlaylistTrackIndex(current.id);
            }
          } catch (_) {}
        }

        var inPlaylist = trackIndex?.containsTrack(track.id) ?? false;
        final hydratedCount = trackIndex?.tracks.length ?? 0;

        // If not in first page, but playlist has more tracks, check full list before adding
        if (!inPlaylist &&
            current.total != null &&
            current.total! > hydratedCount) {
          try {
            final full = await metadata.fetchFullPlaylistWithTracks(
              current.id,
              source: current.source,
            );
            if (full.songs != null) {
              library.updatePlaylistSongs(current.id, full.songs!);
              trackIndex = library.getPlaylistTrackIndex(current.id);
              inPlaylist = trackIndex?.containsTrack(track.id) ?? false;
            }
          } catch (_) {}
        }

        if (inPlaylist) {
          final targetUid = trackIndex?.uidForTrack(track.id);
          final isUid =
              targetUid != null &&
              RegExp(r'^[0-9a-fA-F]{16}$').hasMatch(targetUid);
          final trackIdOrUid = isUid ? targetUid : track.id;

          try {
            await metadata.removeTracksFromPlaylist(
              current.id,
              [trackIdOrUid],
              source: current.source,
            );
          } catch (e) {
            if (ctx.mounted) {
              ctx.showErrorAlert('Failed to remove from ${current.title}: $e');
            }
            return;
          }
          library.removeTrackIdFromPlaylist(current.id, track.id);
          if (ctx.mounted) {
            ctx.showSuccessAlert('Removed from ${current.title}');
          }
        } else {
          try {
            await metadata.addTracksToPlaylist(
              current.id,
              [track.id],
              source: current.source,
            );
          } catch (e) {
            if (ctx.mounted) {
              ctx.showErrorAlert('Failed to add to ${current.title}: $e');
            }
            return;
          }
          library.addTrackIdToPlaylist(
            current.id,
            track.id,
            source: current.source,
          );
          if (ctx.mounted) {
            ctx.showSuccessAlert('Added to ${current.title}');
          }
        }
      },
    );
  }

  static Future<void> showTrackMenu(
    BuildContext context, {
    required GenericSong track,
    Offset? globalPosition,
    Rect? anchorRect,
    List<ContextMenuAction> additionalActions = const [],
    Future<void> Function()? onBeforeNavigate,
  }) async {
    Rect? effectiveAnchorRect = anchorRect;
    if (effectiveAnchorRect == null && globalPosition == null) {
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        final overlay =
            Overlay.maybeOf(context, rootOverlay: true)?.context.findRenderObject()
                as RenderBox?;
        if (overlay != null) {
          effectiveAnchorRect = Rect.fromPoints(
            box.localToGlobal(Offset.zero, ancestor: overlay),
            box.localToGlobal(
              box.size.bottomRight(Offset.zero),
              ancestor: overlay,
            ),
          );
        }
      }
    }

    if (track.isNarration) {
      DJSessionController? djController;
      try {
        djController = context.read<DJSessionController>();
      } on ProviderNotFoundException {
        djController = null;
      }
      final isDebugMode =
          context.read<PreferencesProvider>().debugModeEnabled;
      final canSwitchVibe =
          djController != null &&
          djController.activeCapabilities.supportsVibeSwitch;
      final djActions = <ContextMenuAction>[
        ContextMenuAction(
          id: 'dj-skip-speech',
          label: 'Skip speech',
          icon: Symbols.skip_next,
          onSelected: (_) {
            unawaited(
              context.read<global_audio_player.WispAudioHandler>().skipDJSpeech(),
            );
          },
        ),
        if (canSwitchVibe)
          ContextMenuAction(
            id: 'dj-switch-vibe',
            label: 'Switch vibe',
            icon: Symbols.refresh,
            onSelected: (_) {
              unawaited(djController!.switchVibe());
            },
          ),
        ContextMenuAction(
          id: 'dj-open',
          label: 'Open DJ',
          icon: Symbols.headphones,
          onSelected: (_) async {
            if (onBeforeNavigate != null) {
              await onBeforeNavigate();
              if (!context.mounted) return;
            }
            AppNavigation.instance.navigateToDJView(context);
          },
        ),
        if (isDebugMode)
          ContextMenuAction(
            id: 'inspect-element',
            label: 'Inspect Element',
            icon: Icons.code,
            onSelected: (_) => InspectDialog.show(
              context,
              data: track.toJson(),
              title: 'Inspect Track',
            ),
          ),
      ];

      await showAdaptiveContextMenu(
        context: context,
        actions: djActions,
        anchorRect: effectiveAnchorRect,
        globalPosition: globalPosition,
        mobileHeaderBuilder: (headerContext) {
          final artistNames = track.artists.map((a) => a.name).join(', ');
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                const DJArtworkAvatar(size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(headerContext).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (artistNames.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          artistNames,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(headerContext).textTheme.bodySmall
                              ?.copyWith(
                                color: headerContext.colors.textSecondary,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
      return;
    }

    final metadataManager = context.read<MetadataManager>();
    await metadataManager.ensureLikedTracksLoaded(source: track.source);
    if (!context.mounted) return;
    final activeIconColor = Theme.of(context).colorScheme.primary;
    final isDebugMode =
        context.read<PreferencesProvider>().debugModeEnabled;

    final cacheManager = AudioCacheManager.instance;
    final isLiked = metadataManager.isTrackLiked(track.id, source: track.source);
    final isCached = cacheManager.isTrackCached(track.id);
    final isDownloading = cacheManager.isDownloading(track.id);
    final progress = cacheManager.getDownloadProgress(track.id) ?? 0;
    final hasAlbum = track.album != null && track.album!.id.isNotEmpty;

    final actions = <ContextMenuAction>[
      ContextMenuAction(
        id: 'likes-toggle',
        label: isLiked ? 'Remove from Likes' : 'Add to Likes',
        icon: isLiked ? Icons.favorite : Icons.favorite_border,
        iconColor: isLiked ? activeIconColor : null,
        onSelected: (_) => metadataManager.toggleTrackLike(track),
      ),
      ContextMenuAction(
        id: 'playlist-add',
        label: 'Add to Playlist',
        icon: Icons.playlist_add,
        submenuMaxHeightFactor: 0.25,
        children: _buildAddToPlaylistActions(context, track: track),
      ),
      ContextMenuAction(
        id: 'cache-toggle',
        label: isDownloading
            ? 'Downloading (${(progress * 100).toStringAsFixed(0)}%)'
            : (isCached ? 'Remove from Audio Cache' : 'Add to Audio Cache'),
        icon: isCached ? Icons.delete_outline : Icons.download_outlined,
        iconColor: isCached ? activeIconColor : null,
        enabled: !isDownloading,
        onSelected: (_) async {
          if (isCached) {
            await cacheManager.removeFromCache(track.id);
            if (!context.mounted) return;
            context.showSuccessAlert('Removed from audio cache');
            return;
          }
          final player = context.read<global_audio_player.WispAudioHandler>();
          final result = await player.downloadTrack(track);
          if (!context.mounted) return;
          final message = switch (result) {
            QueueDownloadResult.queued => 'Queued track for download',
            QueueDownloadResult.alreadyCached => 'Track already cached',
            QueueDownloadResult.alreadyQueued =>
              'Track already in download queue',
            QueueDownloadResult.blockedByNetworkOnlyMode =>
              'Downloads blocked because Network-only mode is enabled',
            QueueDownloadResult.storageLimitReached =>
              'Download failed: Storage limit reached',
          };
          if (result == QueueDownloadResult.queued ||
              result == QueueDownloadResult.alreadyCached) {
            context.showSuccessAlert(message);
          } else if (result == QueueDownloadResult.storageLimitReached) {
            context.showErrorAlert(message);
          } else {
            context.showWarningAlert(message);
          }
        },
      ),
      ContextMenuAction(
        id: 'search-alternatives',
        label: 'Search Alternatives',
        icon: Icons.ondemand_video,
        onSelected: (_) async {
          final player = context.read<global_audio_player.WispAudioHandler>();
          final selection = await AppNavigation.instance
              .openAudioAlternatives(track);
          if (!context.mounted || selection == null) return;

          await player.onAudioAlternativeUpdated(
            track.id,
            cartridgeId: selection.cartridgeID,
            mediaId: selection.mediaId,
          );

          if (!context.mounted) return;
          context.showSuccessAlert(
            selection.isClear
                ? '${selection.cartridgeID} mapping cleared'
                : 'Alternative saved for ${selection.cartridgeID}',
          );
        },
      ),
      ...additionalActions,
      ContextMenuAction(
        id: 'share',
        label: 'Share',
        icon: Icons.share,
        onSelected: (_) => copyShareUrl(
          context,
          source: track.source,
          type: 'track',
          id: track.id,
        ),
      ),
      if (hasAlbum)
        ContextMenuAction(
          id: 'go-album',
          label: 'Go to Album',
          icon: Icons.album,
          onSelected: (_) async {
            final album = track.album!;
            if (onBeforeNavigate != null) {
              await onBeforeNavigate();
              if (!context.mounted) return;
            }
            AppNavigation.instance.openSharedList(
              context,
              id: album.id,
              type: SharedListType.album,
              initialTitle: album.title,
              initialThumbnailUrl: album.thumbnailUrl,
            );
          },
        ),
      if (track.artists.length == 1)
        ContextMenuAction(
          id: 'go-artist',
          label: 'Go to Artist',
          icon: Icons.person,
          onSelected: (_) async {
            final artist = track.artists.first;
            if (onBeforeNavigate != null) {
              await onBeforeNavigate();
              if (!context.mounted) return;
            }
            AppNavigation.instance.openArtist(
              context,
              artistId: artist.id,
              initialArtist: artist,
            );
          },
        )
      else
        ContextMenuAction(
          id: 'artists-submenu',
          label: 'Artists',
          icon: Icons.groups,
          children: [
            for (final artist in track.artists)
              ContextMenuAction(
                id: 'artist-${artist.id}',
                label: artist.name,
                icon: Icons.person_outline,
                onSelected: (_) async {
                  if (onBeforeNavigate != null) {
                    await onBeforeNavigate();
                    if (!context.mounted) return;
                  }
                  AppNavigation.instance.openArtist(
                    context,
                    artistId: artist.id,
                    initialArtist: artist,
                  );
                },
              ),
          ],
        ),
      if (isDebugMode)
        ContextMenuAction(
          id: 'inspect-element',
          label: 'Inspect Element',
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: track.toJson(),
            title: 'Inspect Track',
          ),
        ),
    ];


    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: effectiveAnchorRect,
      globalPosition: globalPosition,
      mobileHeaderBuilder: (headerContext) {
        final artistNames = track.artists.map((artist) => artist.name).join(', ');
        final subtitle =
            artistNames.isNotEmpty ? artistNames : track.album?.title;
        return _buildMobilePreviewHeader(
          headerContext,
          title: track.title,
          subtitle: subtitle,
          thumbnailUrl: track.thumbnailUrl,
          source: track.source,
          fallbackIcon: Icons.music_note,
        );
      },
    );
  }

  static Future<void> showPlaylistMenu(
    BuildContext context, {
    required GenericPlaylist playlist,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final folderState = context.read<LibraryFolderState>();
    final folders = folderState.folders;
    final currentFolderId = folderState.folderIdForPlaylist(playlist.id);

    final moveChildren = <ContextMenuAction>[
      ContextMenuAction(
        id: 'move-none',
        label: currentFolderId == null ? '✓ No Folder' : 'No Folder',
        icon: Icons.folder_off_outlined,
        onSelected: (_) async {
          await folderState.movePlaylistIntoFolder(playlist.id, null);
          if (context.mounted && currentFolderId != null) {
            context.read<MetadataManager>().removePlaylistFromFolder(
              playlistId: playlist.id,
              source: playlist.source,
            );
          }
        },
      ),
      for (final folder in folders)
        ContextMenuAction(
          id: 'move-${folder.id}',
          label: currentFolderId == folder.id
              ? '✓ ${folder.title}'
              : folder.title,
          icon: Icons.folder,
          onSelected: (_) async {
            await folderState.movePlaylistIntoFolder(playlist.id, folder.id);
            if (context.mounted) {
              context.read<MetadataManager>().addPlaylistToFolder(
                playlistId: playlist.id,
                folderId: folder.id,
                source: playlist.source,
              );
            }
          },
        ),
    ];

    final actions = <ContextMenuAction>[
      ContextMenuAction(
        id: 'toggle-pin',
        label: playlist.isPinned
            ? 'Unpin from your library'
            : 'Pin to your library',
        icon: playlist.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
        onSelected: (_) async {
          final libraryState = context.read<LibraryState>();
          final success = await libraryState.togglePlaylistPin(playlist);
          if (!context.mounted) return;
          if (!success) {
            context.showErrorAlert('Failed to update pinned status');
          }
        },
      ),
      ContextMenuAction(
        id: 'add-queue',
        label: 'Add to Queue',
        icon: Icons.queue_music,
        onSelected: (_) async {
          final tracks = await _resolvePlaylistTracks(context, playlist);
          if (!context.mounted) return;
          await _appendTracksToQueue(context, tracks);
        },
      ),
      ContextMenuAction(
        id: 'add-tastes',
        label: 'Add to Tastes',
        icon: Icons.auto_awesome,
        onSelected: (_) async {
          final tracks = await _resolveAllPlaylistTracks(context, playlist);
          if (tracks.isEmpty) {
            if (!context.mounted) return;
            context.showWarningAlert('No tracks available in playlist');
            return;
          }
          await ListeningHabitsService.instance.enqueueTasteIngestion(
            tracks,
            sourceTitle: playlist.title,
          );
          if (!context.mounted) return;
          context.showInfoAlert(
            'Adding ${tracks.length} songs to your tastes in the background...',
          );
        },
      ),
      ContextMenuAction(
        id: 'download',
        label: 'Download',
        icon: Icons.download,
        children: [
          ContextMenuAction(
            id: 'download-meta',
            label: 'Download Metadata',
            icon: Icons.description_outlined,
            onSelected: (_) async {
              try {
                final metadataManager = context.read<MetadataManager>();
                await metadataManager.fetchFullPlaylistWithTracks(
                  playlist.id,
                  source: playlist.source,
                );
                if (!context.mounted) return;
                context.showSuccessAlert('Playlist metadata cached');
              } catch (e) {
                if (!context.mounted) return;
                context.showErrorAlert('Failed to cache metadata: $e');
              }
            },
          ),
          ContextMenuAction(
            id: 'download-cache',
            label: 'Download Audio',
            icon: Icons.download_outlined,
            onSelected: (_) async {
              final tracks = await _resolvePlaylistTracks(context, playlist);
              if (!context.mounted) return;
              if (tracks.isEmpty) {
                context.showWarningAlert('No tracks available to download');
                return;
              }
              final player = context
                  .read<global_audio_player.WispAudioHandler>();
              final results = await player.downloadTracks(tracks);
              if (!context.mounted) return;
              final queued = results[QueueDownloadResult.queued] ?? 0;
              context.showSuccessAlert(
                'Queued $queued track${queued == 1 ? '' : 's'} for download',
              );
            },
          ),
        ],
      ),
      ContextMenuAction(
        id: 'share',
        label: 'Share',
        icon: Icons.share,
        onSelected: (_) => copyShareUrl(
          context,
          source: playlist.source,
          type: 'playlist',
          id: playlist.id,
        ),
      ),
      ContextMenuAction(
        id: 'edit-details',
        label: 'Edit Details',
        icon: Icons.edit,
        onSelected: (_) =>
            PlaylistFolderModals.showRenamePlaylistDialog(context, playlist),
      ),
      ContextMenuAction(
        id: 'move-folder',
        label: 'Move to Folder',
        icon: Icons.folder_open,
        children: moveChildren,
      ),
      ContextMenuAction(
        id: 'delete',
        label: 'Delete',
        icon: Icons.delete_outline,
        destructive: true,
        onSelected: (_) async {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (dialogContext) {
              final dialogColors = dialogContext.colors;
              return AlertDialog(
                backgroundColor: dialogColors.surfaceElevated,
                title: Text(
                  'Delete playlist?',
                  style: TextStyle(color: dialogColors.textPrimary),
                ),
                content: Text(
                  'Are you sure you want to delete "${playlist.title}"? This cannot be undone.',
                  style: TextStyle(color: dialogColors.textSecondary),
                ),
                actions: [
                  GenericTextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: Text(
                      'Cancel',
                      style: TextStyle(color: dialogColors.textSecondary),
                    ),
                  ),
                  GenericFilledButton(
                    backgroundColor: Colors.red[700],
                    foregroundColor: Colors.white,
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Delete'),
                  ),
                ],
              );
            },
          );
          if (confirm != true || !context.mounted) return;
          final localPlaylists = context.read<LocalPlaylistState>();
          final metadataManager = context.read<MetadataManager>();
          final libraryState = context.read<LibraryState>();

          if (localPlaylists.isLocalPlaylistId(playlist.id)) {
            await localPlaylists.deletePlaylist(playlist.id);
            if (!context.mounted) return;
            context.showSuccessAlert('Playlist deleted');
          } else {
            try {
              await metadataManager.deletePlaylist(
                playlist.id,
                source: playlist.source,
              );
              libraryState.removePlaylist(playlist.id);
              if (!context.mounted) return;
              context.showSuccessAlert('Playlist deleted');
            } catch (e) {
              if (!context.mounted) return;
              context.showErrorAlert('Failed to delete playlist: $e');
            }
          }
        },
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: 'Inspect Element',
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: playlist.toJson(),
            title: 'Inspect Playlist',
          ),
        ),
    ];

    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: anchorRect,
      globalPosition: globalPosition,
      mobileHeaderBuilder: (headerContext) {
        final trackCount = playlist.total ?? playlist.songs?.length;
        final owner = playlist.author.displayName;
        final subtitleParts = <String>[
          owner.isNotEmpty ? owner : 'Playlist',
          if (trackCount != null && trackCount > 0)
            '$trackCount ${trackCount == 1 ? 'song' : 'songs'}',
        ];
        return _buildMobilePreviewHeader(
          headerContext,
          title: playlist.title,
          subtitle: subtitleParts.join(' • '),
          thumbnailUrl: playlist.thumbnailUrl,
          source: playlist.source,
          fallbackIcon: Icons.playlist_play,
          isLikedPlaylist: isLikedSongsPlaylistId(playlist.id),
        );
      },
    );
  }

  static GenericAlbum albumFrom(dynamic album) {
    if (album is GenericAlbum) return album;
    if (album is GenericSimpleAlbum) return album.toAlbum();
    throw ArgumentError.value(
      album,
      'album',
      'Expected GenericAlbum or GenericSimpleAlbum',
    );
  }

  static Future<void> showAlbumMenu(
    BuildContext context, {
    required dynamic album,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final parsedAlbum = albumFrom(album);
    final libraryState = context.read<LibraryState>();
    final isSaved = libraryState.isAlbumSaved(parsedAlbum.id);
    final resolvedAlbum = isSaved
        ? (libraryState.albums.where((a) => a.id == parsedAlbum.id).firstOrNull ??
              parsedAlbum)
        : parsedAlbum;
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final actions = <ContextMenuAction>[
      if (isSaved || resolvedAlbum.isPinned)
        ContextMenuAction(
          id: 'toggle-pin',
          label: resolvedAlbum.isPinned
              ? 'Unpin from your library'
              : 'Pin to your library',
          icon: resolvedAlbum.isPinned
              ? Icons.push_pin_outlined
              : Icons.push_pin,
          onSelected: (_) async {
            final success = await libraryState.toggleAlbumPin(resolvedAlbum);
            if (!context.mounted) return;
            if (!success) {
              context.showErrorAlert('Failed to update pinned status');
            }
          },
        ),
      ContextMenuAction(
        id: 'toggle-library',
        label: isSaved ? 'Remove from Library' : 'Add to Library',
        icon: isSaved ? Icons.bookmark_remove : Icons.bookmark_add,
        iconColor: isSaved ? activeIconColor : null,
        onSelected: (_) async {
          final metadataManager = context.read<MetadataManager>();
          if (!metadataManager.isAuthenticated) {
            if (!context.mounted) return;
            context.showWarningAlert('Cartridge is not connected.');
            return;
          }
          try {
            if (isSaved) {
              await metadataManager.unsaveAlbum(resolvedAlbum.id, source: resolvedAlbum.source);
              libraryState.removeAlbum(resolvedAlbum.id);
            } else {
              await metadataManager.saveAlbum(resolvedAlbum.id, source: resolvedAlbum.source);
              libraryState.addAlbum(resolvedAlbum);
            }
            if (!context.mounted) return;
            context.showSuccessAlert(
              isSaved ? 'Album removed from library' : 'Album saved',
            );
          } catch (e) {
            if (!context.mounted) return;
            context.showErrorAlert('Failed to update album: $e');
          }
        },
      ),
      ContextMenuAction(
        id: 'add-queue',
        label: 'Add to Queue',
        icon: Icons.queue_music,
        onSelected: (_) async {
          final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
          if (!context.mounted) return;
          await _appendTracksToQueue(context, tracks);
        },
      ),
      ContextMenuAction(
        id: 'add-tastes',
        label: 'Add to Tastes',
        icon: Icons.auto_awesome,
        onSelected: (_) async {
          final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
          if (tracks.isEmpty) {
            if (!context.mounted) return;
            context.showWarningAlert('No tracks available in album');
            return;
          }
          await ListeningHabitsService.instance.enqueueTasteIngestion(
            tracks,
            sourceTitle: resolvedAlbum.title,
          );
          if (!context.mounted) return;
          context.showInfoAlert(
            'Adding ${tracks.length} songs to your tastes in the background...',
          );
        },
      ),
      ContextMenuAction(
        id: 'download',
        label: 'Download',
        icon: Icons.download,
        children: [
          ContextMenuAction(
            id: 'download-meta',
            label: 'Download Metadata',
            icon: Icons.description_outlined,
            onSelected: (_) async {
              try {
                final metadataManager = context.read<MetadataManager>();
                await metadataManager.fetchFullAlbumWithTracks(
                  resolvedAlbum.id,
                  source: resolvedAlbum.source,
                );
                if (!context.mounted) return;
                context.showSuccessAlert('Album metadata cached');
              } catch (e) {
                if (!context.mounted) return;
                context.showErrorAlert('Failed to cache metadata: $e');
              }
            },
          ),
          ContextMenuAction(
            id: 'download-cache',
            label: 'Download Audio',
            icon: Icons.download_outlined,
            onSelected: (_) async {
              final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
              if (!context.mounted) return;
              if (tracks.isEmpty) {
                context.showWarningAlert('No tracks available to download');
                return;
              }
              final player = context
                  .read<global_audio_player.WispAudioHandler>();
              final results = await player.downloadTracks(tracks);
              if (!context.mounted) return;
              final queued = results[QueueDownloadResult.queued] ?? 0;
              context.showSuccessAlert(
                'Queued $queued track${queued == 1 ? '' : 's'} for download',
              );
            },
          ),
        ],
      ),
      ContextMenuAction(
        id: 'share',
        label: 'Share',
        icon: Icons.share,
        onSelected: (_) => copyShareUrl(
          context,
          source: resolvedAlbum.source,
          type: 'album',
          id: resolvedAlbum.id,
        ),
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: 'Inspect Element',
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: resolvedAlbum.toJson(),
            title: 'Inspect Album',
          ),
        ),
    ];

    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: anchorRect,
      globalPosition: globalPosition,
      mobileHeaderBuilder: (headerContext) {
        final artistsText =
            resolvedAlbum.artists.map((a) => a.name).join(', ');
        final subtitleParts = <String>[
          if (artistsText.isNotEmpty) artistsText,
          'Album',
          if (resolvedAlbum.releaseDate.year > 1900)
            '${resolvedAlbum.releaseDate.year}',
        ];
        return _buildMobilePreviewHeader(
          headerContext,
          title: resolvedAlbum.title,
          subtitle: subtitleParts.join(' • '),
          thumbnailUrl: resolvedAlbum.thumbnailUrl,
          source: resolvedAlbum.source,
          fallbackIcon: Icons.album,
        );
      },
    );
  }

  static Future<void> showArtistMenu(
    BuildContext context, {
    required GenericSimpleArtist artist,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final libraryState = context.read<LibraryState>();
    final isFollowed = libraryState.isArtistFollowed(artist.id);
    final resolvedArtist = isFollowed
        ? (libraryState.artists.where((a) => a.id == artist.id).firstOrNull ??
              artist)
        : artist;
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final actions = <ContextMenuAction>[
      if (isFollowed || resolvedArtist.isPinned)
        ContextMenuAction(
          id: 'toggle-pin',
          label: resolvedArtist.isPinned
              ? 'Unpin from your library'
              : 'Pin to your library',
          icon: resolvedArtist.isPinned
              ? Icons.push_pin_outlined
              : Icons.push_pin,
          onSelected: (_) async {
            final success = await libraryState.toggleArtistPin(resolvedArtist);
            if (!context.mounted) return;
            if (!success) {
              context.showErrorAlert('Failed to update pinned status');
            }
          },
        ),
      ContextMenuAction(
        id: 'follow-toggle',
        label: isFollowed ? 'Unfollow' : 'Follow',
        icon: isFollowed ? Icons.person_remove : Icons.person_add,
        iconColor: isFollowed ? activeIconColor : null,
        onSelected: (_) async {
          final metadataManager = context.read<MetadataManager>();
          if (!metadataManager.isAuthenticated) {
            if (!context.mounted) return;
            context.showWarningAlert('Cartridge is not connected.');
            return;
          }
          try {
            if (isFollowed) {
              await metadataManager.unfollowArtist(artist.id, source: artist.source);
              libraryState.removeArtist(artist.id);
            } else {
              await metadataManager.followArtist(artist.id, source: artist.source);
              libraryState.addArtist(artist);
            }
            if (!context.mounted) return;
            context.showSuccessAlert(
              isFollowed ? 'Unfollowed artist' : 'Followed artist',
            );
          } catch (e) {
            if (!context.mounted) return;
            context.showErrorAlert('Failed to update artist follow state: $e');
          }
        },
      ),
      ContextMenuAction(
        id: 'download-metadata',
        label: 'Download Metadata',
        icon: Icons.download_outlined,
        onSelected: (_) async {
          try {
            await context.read<MetadataManager>().getArtistInfo(
              artist.id,
              source: artist.source,
            );
            if (!context.mounted) return;
            context.showSuccessAlert('Artist metadata refreshed');
          } catch (e) {
            if (!context.mounted) return;
            context.showErrorAlert('Failed to refresh artist metadata: $e');
          }
        },
      ),
      ContextMenuAction(
        id: 'share',
        label: 'Share',
        icon: Icons.share,
        onSelected: (_) => copyShareUrl(
          context,
          source: artist.source,
          type: 'artist',
          id: artist.id,
        ),
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: 'Inspect Element',
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: artist.toJson(),
            title: 'Inspect Artist',
          ),
        ),
    ];

    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: anchorRect,
      globalPosition: globalPosition,
      mobileHeaderBuilder: (headerContext) => _buildMobilePreviewHeader(
        headerContext,
        title: artist.name,
        subtitle: 'Artist',
        thumbnailUrl: artist.thumbnailUrl,
        source: artist.source,
        fallbackIcon: Icons.person,
        circularArtwork: true,
      ),
    );
  }

  static Future<void> showFolderMenu(
    BuildContext context, {
    required PlaylistFolder folder,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final actions = <ContextMenuAction>[
      ContextMenuAction(
        id: 'toggle-pin',
        label: folder.isPinned
            ? 'Unpin from your library'
            : 'Pin to your library',
        icon: folder.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
        onSelected: (_) async {
          final folderState = context.read<LibraryFolderState>();
          final metadataManager = context.read<MetadataManager>();
          final success = await folderState.toggleFolderPin(
            folder.id,
            metadataManager: metadataManager,
          );
          if (!context.mounted) return;
          if (!success) {
            context.showErrorAlert('Failed to update pinned status');
          }
        },
      ),
      ContextMenuAction(
        id: 'rename',
        label: 'Rename',
        icon: Icons.edit,
        onSelected: (_) =>
            PlaylistFolderModals.showRenameFolderDialog(context, folder),
      ),
      ContextMenuAction(
        id: 'change-thumbnail',
        label: 'Change thumbnail',
        icon: Icons.image_outlined,
        onSelected: (_) =>
            PlaylistFolderModals.showChangeThumbnailDialog(context, folder),
      ),
      ContextMenuAction(
        id: 'delete',
        label: 'Delete',
        icon: Icons.delete_outline,
        destructive: true,
        onSelected: (_) =>
            context.read<LibraryFolderState>().deleteFolder(folder.id),
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: 'Inspect Element',
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: folder.toJson(),
            title: 'Inspect Folder',
          ),
        ),
    ];

    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: anchorRect,
      globalPosition: globalPosition,
    );
  }

  static Future<void> showUserMenu(
    BuildContext context, {
    required dynamic user,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final isDebugMode =
        context.read<PreferencesProvider>().debugModeEnabled;
    final Map<String, dynamic> userData;
    if (user is GenericUser) {
      userData = user.toJson();
    } else if (user is GenericSimpleUser) {
      userData = user.toJson();
    } else if (user is Map<String, dynamic>) {
      userData = user;
    } else {
      userData = {'raw': user.toString()};
    }

    final id = user is GenericUser
        ? user.id
        : (user is GenericSimpleUser ? user.id : '');
    final source = user is GenericUser
        ? user.source
        : (user is GenericSimpleUser
              ? user.source
              : context.read<MetadataManager>().activeCartridgeId);

    final actions = <ContextMenuAction>[
      if (id.isNotEmpty)
        ContextMenuAction(
          id: 'share',
          label: 'Share',
          icon: Icons.share,
          onSelected: (_) => copyShareUrl(
            context,
            source: source,
            type: 'user',
            id: id,
          ),
        ),
      if (isDebugMode)
        ContextMenuAction(
          id: 'inspect-element',
          label: 'Inspect Element',
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: userData,
            title: 'Inspect User',
          ),
        ),
    ];

    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: anchorRect,
      globalPosition: globalPosition,
    );
  }
}

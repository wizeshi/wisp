// Copyright © 2026 wizeshi

library;

import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;

import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/sidebar_hidden_store.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/cache/playlist_cover_store.dart';
import 'package:wisp/services/audio/blocked_artists_store.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';
import 'package:wisp/services/audio/sleep_timer_service.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart' as global_audio_player;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'adaptive_context_menu.dart';
import 'playlist_folder_modals.dart';
import 'playlist_picker_dialog.dart';
import 'track_credits_modal.dart';
import 'inspect_dialog.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

class EntityContextMenus {
  static String _idWithoutPrefix(String id) {
    if (!id.contains(':')) return id;
    return id.split(':').last;
  }

  static Future<LibraryMutationResult> _runMutation(
    BuildContext context,
    LibraryMutation mutation, {
    String? successOverride,
  }) async {
    final coordinator = context.read<LibraryWriteCoordinator>();
    final result = await coordinator.execute(mutation);
    if (!context.mounted) return result;
    if (result.success) {
      context.showSuccessAlert(successOverride ?? result.message);
    } else if (result.blocked) {
      context.showWarningAlert(result.message);
    } else {
      context.showErrorAlert(result.message);
    }
    return result;
  }

  /// Opens the generated radio playlist for a track, album, or artist.
  /// For tracks, falls back to [MetadataManager.getSimilarTracks] playback when
  /// the active cartridge does not return a radio playlist ID.
  static Future<void> openEntityRadio(
    BuildContext context, {
    required String type,
    required String id,
    required String source,
    GenericSong? seedTrack,
    Future<void> Function()? onBeforeNavigate,
  }) async {
    final metadata = context.read<MetadataManager>();
    try {
      final radioId = await metadata.getRadioPlaylistId(
        type: type,
        id: _idWithoutPrefix(id),
        source: source,
      );
      if (!context.mounted) return;
      if (radioId != null && radioId.isNotEmpty) {
        if (onBeforeNavigate != null) {
          await onBeforeNavigate();
          if (!context.mounted) return;
        }
        AppNavigation.instance.openSharedList(
          context,
          id: radioId,
          type: SharedListType.playlist,
          initialTitle: 'Radio',
          source: source,
        );
        return;
      }
      if (type == 'track' && seedTrack != null) {
        final similar = await metadata.getSimilarTracks(
          seedTrack.id,
          source: source,
        );
        if (!context.mounted) return;
        if (similar != null && similar.isNotEmpty) {
          final songs = similar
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
          await context.read<PlaybackCoordinator>().setQueue(
            songs,
            startIndex: 0,
            play: true,
          );
          if (!context.mounted) return;
          context.showSuccessAlert(context.l10n.menuPlayingTrackRadio);
          return;
        }
      }
      context.showWarningAlert(context.l10n.menuRadioUnavailable);
    } catch (e) {
      if (!context.mounted) return;
      context.showErrorAlert(context.l10n.menuRadioFailed('$e'));
    }
  }

  static List<ContextMenuAction> _buildSleepTimerChildren(BuildContext context) {
    final timer = SleepTimerService.instance;
    final items = <ContextMenuAction>[
      for (final d in SleepTimerService.presetDurations)
        ContextMenuAction(
          id: 'sleep-${d.inMinutes}',
          label: d.inMinutes >= 60
              ? context.l10n.menuSleepTimerHours(d.inHours)
              : context.l10n.menuSleepTimerMinutes(d.inMinutes),
          icon: Icons.bedtime_outlined,
          onSelected: (_) {
            timer.startDuration(d);
            if (context.mounted) {
              context.showInfoAlert(
                d.inMinutes >= 60
                    ? context.l10n.menuSleepTimerSetHours(d.inHours)
                    : context.l10n.menuSleepTimerSetMinutes(d.inMinutes),
              );
            }
          },
        ),
      ContextMenuAction(
        id: 'sleep-end-of-track',
        label: context.l10n.menuSleepTimerEndOfTrack,
        icon: Icons.skip_next_rounded,
        onSelected: (_) {
          timer.startEndOfTrack();
          if (context.mounted) {
            context.showInfoAlert(context.l10n.menuSleepTimerSetEndOfTrack);
          }
        },
      ),
      if (timer.isActive)
        ContextMenuAction(
          id: 'sleep-off',
          label: context.l10n.menuSleepTimerTurnOff,
          icon: Icons.timer_off_outlined,
          destructive: true,
          dividerBefore: true,
          onSelected: (_) {
            timer.cancel();
            if (context.mounted) {
              context.showInfoAlert(context.l10n.menuSleepTimerTurnedOff);
            }
          },
        ),
    ];
    return items;
  }

  static Future<void> _playTracksNext(
    BuildContext context,
    List<GenericSong> tracks,
  ) async {
    if (tracks.isEmpty) {
      context.showWarningAlert(context.l10n.menuNoTracksAvailable);
      return;
    }
    await context.read<PlaybackCoordinator>().playNext(tracks);
    if (!context.mounted) return;
    context.showSuccessAlert(
      tracks.length == 1
          ? context.l10n.menuPlayingNextSingle
          : context.l10n.menuPlayingNextMultiple(tracks.length),
    );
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
      context.showWarningAlert(context.l10n.menuShareUnsupported);
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    context.showSuccessAlert(context.l10n.menuLinkCopied);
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
                ? context.l10n.menuDisableAnimatedCanvas
                : context.l10n.menuEnableAnimatedCanvas,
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
      context.showWarningAlert(context.l10n.menuNoTracksAvailable);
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
      context.showInfoAlert(context.l10n.menuAllTracksInQueue);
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
    context.showSuccessAlert(context.l10n.menuAddedTracksToQueue(added));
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
          label: context.l10n.menuSkipSpeech,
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
            label: context.l10n.menuSwitchVibe,
            icon: Symbols.refresh,
            onSelected: (_) {
              unawaited(djController!.switchVibe());
            },
          ),
        ContextMenuAction(
          id: 'dj-open',
          label: context.l10n.menuOpenDj,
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
            label: context.l10n.menuInspectElement,
            icon: Icons.code,
            onSelected: (_) => InspectDialog.show(
              context,
              data: track.toJson(),
              title: context.l10n.menuInspectTrack,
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

    final trackPerms = await metadataManager.trackPermissions(
      track.id,
      source: track.source,
      context: track,
      isExcludedFromTaste: ListeningHabitsService.instance.isTrackExcluded(
        track.id,
      ),
    );
    if (!context.mounted) return;

    final cacheManager = AudioCacheManager.instance;
    final isLiked = metadataManager.isTrackLiked(track.id, source: track.source);
    final isCached = cacheManager.isTrackCached(track.id);
    final isDownloading = cacheManager.isDownloading(track.id);
    final progress = cacheManager.getDownloadProgress(track.id) ?? 0;
    final hasAlbum = track.album != null && track.album!.id.isNotEmpty;
    final sleepStatus = SleepTimerService.instance.statusLabel;

    final canToggleLike = isLiked ? trackPerms.canUnlike : trackPerms.canLike;
    final hasPlaylistActions = additionalActions.any(
      (a) => a.id == 'reorder-submenu' || a.id == 'remove-from-current-playlist',
    );
    final playlistAdditional = additionalActions
        .where(
          (a) =>
              a.id == 'reorder-submenu' || a.id == 'remove-from-current-playlist',
        )
        .toList();
    final otherAdditional = additionalActions
        .where(
          (a) =>
              a.id != 'reorder-submenu' && a.id != 'remove-from-current-playlist',
        )
        .toList();

    final actions = <ContextMenuAction>[
      // 1. Queue
      ContextMenuAction(
        id: 'play-next',
        label: context.l10n.menuPlayNext,
        icon: Icons.queue_play_next_rounded,
        onSelected: (_) => _playTracksNext(context, [track]),
      ),
      ContextMenuAction(
        id: 'add-queue',
        label: context.l10n.menuAddToQueue,
        icon: Icons.queue_music,
        onSelected: (_) => _appendTracksToQueue(context, [track]),
      ),
      // 2. Library & Playlist
      if (canToggleLike)
        ContextMenuAction(
          id: 'likes-toggle',
          label: isLiked
              ? context.l10n.menuRemoveFromLikes
              : context.l10n.menuAddToLikes,
          icon: isLiked ? Icons.favorite : Icons.favorite_border,
          iconColor: isLiked ? activeIconColor : null,
          dividerBefore: true,
          onSelected: (_) => _runMutation(
            context,
            LikeTrackMutation(track: track, liked: !isLiked),
          ),
        ),
      ContextMenuAction(
        id: 'playlist-add',
        label: context.l10n.menuAddToPlaylist,
        icon: Icons.playlist_add,
        dividerBefore: !canToggleLike,
        onSelected: (_) => PlaylistPickerDialog.show(
          context,
          tracks: [track],
          title: context.l10n.menuAddToPlaylistTitle,
        ),
      ),
      if (hasPlaylistActions) ...playlistAdditional,
      // 3. Navigate & Discover
      if (hasAlbum)
        ContextMenuAction(
          id: 'go-album',
          label: context.l10n.menuGoToAlbum,
          icon: Icons.album,
          dividerBefore: true,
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
          label: context.l10n.menuGoToArtist,
          icon: Icons.person,
          dividerBefore: !hasAlbum,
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
      else if (track.artists.isNotEmpty)
        ContextMenuAction(
          id: 'artists-submenu',
          label: context.l10n.commonArtists,
          icon: Icons.groups,
          dividerBefore: !hasAlbum,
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
      if (trackPerms.canRadio)
        ContextMenuAction(
          id: 'go-radio',
          label: context.l10n.menuGoToTrackRadio,
          icon: Icons.radio_rounded,
          dividerBefore: !hasAlbum && track.artists.isEmpty,
          onSelected: (_) => openEntityRadio(
            context,
            type: 'track',
            id: track.id,
            source: track.source,
            seedTrack: track,
            onBeforeNavigate: onBeforeNavigate,
          ),
        ),
      if (trackPerms.canViewCredits)
        ContextMenuAction(
          id: 'view-credits',
          label: context.l10n.menuViewCredits,
          icon: Icons.badge_outlined,
          dividerBefore:
              !hasAlbum && track.artists.isEmpty && !trackPerms.canRadio,
          onSelected: (_) => TrackCreditsModal.show(context, track),
        ),
      // 4. Playback & Audio
      ContextMenuAction(
        id: 'sleep-timer',
        label: sleepStatus != null
            ? context.l10n.menuSleepTimerWithStatus(sleepStatus)
            : context.l10n.menuSleepTimer,
        icon: Icons.bedtime_outlined,
        iconColor: sleepStatus != null ? activeIconColor : null,
        dividerBefore: true,
        children: _buildSleepTimerChildren(context),
      ),
      if (trackPerms.canExcludeFromTaste)
        ContextMenuAction(
          id: 'taste-exclude-toggle',
          label: trackPerms.isExcludedFromTaste
              ? context.l10n.menuIncludeInTaste
              : context.l10n.menuExcludeFromTaste,
          icon: trackPerms.isExcludedFromTaste
              ? Icons.insights_outlined
              : Icons.visibility_off_outlined,
          onSelected: (_) async {
            final nextExcluded = !trackPerms.isExcludedFromTaste;
            await ListeningHabitsService.instance.setTrackExcluded(
              track.id,
              nextExcluded,
            );
            try {
              await metadataManager.setTrackExcludedFromTaste(
                track.id,
                nextExcluded,
                source: track.source,
              );
            } catch (_) {}
            if (!context.mounted) return;
            context.showSuccessAlert(
              nextExcluded
                  ? context.l10n.menuExcludedFromTaste
                  : context.l10n.menuIncludedInTaste,
            );
          },
        ),
      ContextMenuAction(
        id: 'cache-toggle',
        label: isDownloading
            ? context.l10n.menuDownloadingPercent(
                (progress * 100).toStringAsFixed(0),
              )
            : (isCached
                  ? context.l10n.menuRemoveFromAudioCache
                  : context.l10n.menuAddToAudioCache),
        icon: isCached ? Icons.delete_outline : Icons.download_outlined,
        iconColor: isCached ? activeIconColor : null,
        enabled: !isDownloading,
        onSelected: (_) async {
          if (isCached) {
            await cacheManager.removeFromCache(track.id);
            if (!context.mounted) return;
            context.showSuccessAlert(context.l10n.menuRemovedFromAudioCache);
            return;
          }
          final player = context.read<global_audio_player.WispAudioHandler>();
          final result = await player.downloadTrack(track);
          if (!context.mounted) return;
          final l10n = context.l10n;
          final message = switch (result) {
            QueueDownloadResult.queued => l10n.menuQueuedTrackForDownload,
            QueueDownloadResult.alreadyCached => l10n.menuTrackAlreadyCached,
            QueueDownloadResult.alreadyQueued => l10n.menuTrackAlreadyQueued,
            QueueDownloadResult.blockedByNetworkOnlyMode =>
              l10n.menuDownloadsBlockedNetworkOnly,
            QueueDownloadResult.storageLimitReached =>
              l10n.menuDownloadStorageLimitReached,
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
        label: context.l10n.menuSearchAlternatives,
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
                ? context.l10n.menuMappingCleared(selection.cartridgeID)
                : context.l10n.menuAlternativeSaved(selection.cartridgeID),
          );
        },
      ),
      ...otherAdditional,
      // 5. Share & Debug
      ContextMenuAction(
        id: 'share',
        label: context.l10n.commonShare,
        icon: Icons.share,
        dividerBefore: true,
        onSelected: (_) => copyShareUrl(
          context,
          source: track.source,
          type: 'track',
          id: track.id,
        ),
      ),
      if (isDebugMode)
        ContextMenuAction(
          id: 'inspect-element',
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: track.toJson(),
            title: context.l10n.menuInspectTrack,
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
    bool fromSidebar = false,
  }) async {
    final folderState = context.read<LibraryFolderState>();
    LocalPlaylistState? localPlaylists;
    try {
      localPlaylists = context.read<LocalPlaylistState>();
    } on ProviderNotFoundException {
      localPlaylists = null;
    }
    final libraryState = context.read<LibraryState>();
    final metadataManager = context.read<MetadataManager>();
    final isLocal = localPlaylists?.isLocalPlaylistId(playlist.id) ?? false;
    final localEntry = isLocal ? localPlaylists?.getById(playlist.id) : null;
    final inLibrary =
        isLocal || libraryState.isPlaylistInLibrary(playlist.id);
    final normalizedId = LightweightPlaylistTracks.cleanTrackId(playlist.id);
    final libraryMatch = (!isLocal && inLibrary)
        ? libraryState.playlists
              .where(
                (p) =>
                    p.id == playlist.id ||
                    LightweightPlaylistTracks.cleanTrackId(p.id) ==
                        normalizedId,
              )
              .firstOrNull
        : null;
    final resolvedPlaylist = libraryMatch == null
        ? playlist
        : playlist.copyWith(
            isPinned: libraryMatch.isPinned || playlist.isPinned,
            isPublic: playlist.isPublic ?? libraryMatch.isPublic,
            author: playlist.author.id.isNotEmpty
                ? playlist.author
                : libraryMatch.author,
          );
    final isLikedList = isLikedSongsPlaylistId(resolvedPlaylist.id);
    final hasCustomCover =
        PlaylistCoverStore.instance.hasCustomCover(resolvedPlaylist.id);
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final PlaylistPermissions perms;
    if (isLocal && !(localEntry?.isLinked ?? false)) {
      perms = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isPinned: resolvedPlaylist.isPinned,
        isLocal: true,
        isRemoteBacked: false,
      );
    } else if (isLikedList) {
      perms = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isPinned: resolvedPlaylist.isPinned,
        isSystem: true,
      );
    } else {
      final fetchedPerms = await metadataManager.playlistPermissions(
        resolvedPlaylist.id,
        source: resolvedPlaylist.source,
        context: resolvedPlaylist,
        inLibrary: inLibrary,
        isPinned: resolvedPlaylist.isPinned,
      );
      final knownEditable = libraryState.isPlaylistEditable(resolvedPlaylist.id);
      perms = (knownEditable && !fetchedPerms.canAddTracks)
          ? fetchedPerms.copyWith(
              inLibrary: true,
              isCollaborator: !fetchedPerms.isOwner,
              canAddTracks: true,
              canRemoveTracks: true,
              canReorderTracks: true,
              canPin: true,
              canMoveToFolder: true,
            )
          : fetchedPerms;
    }
    if (!context.mounted) return;

    final selectedCartridge = libraryState.selectedCartridgeId;
    final folderScopeId = (playlist.source.isNotEmpty &&
            playlist.source.toLowerCase() != 'local')
        ? playlist.source
        : (selectedCartridge.isNotEmpty ? selectedCartridge : 'local');
    final folders = folderState.foldersForCartridge(folderScopeId);
    final currentFolderId = folderState.folderIdForPlaylist(playlist.id);

    final moveChildren = <ContextMenuAction>[
      ContextMenuAction(
        id: 'move-top',
        label: context.l10n.menuTopOfLibrary,
        icon: Icons.vertical_align_top_rounded,
        onSelected: (_) => _runMutation(
          context,
          MovePlaylistToFolderMutation(
            playlistId: playlist.id,
            source: playlist.source,
            folderId: null,
            rootlistPosition: const RootlistPosition.top(),
          ),
        ),
      ),
      ContextMenuAction(
        id: 'move-bottom',
        label: context.l10n.menuBottomOfLibrary,
        icon: Icons.vertical_align_bottom_rounded,
        onSelected: (_) => _runMutation(
          context,
          MovePlaylistToFolderMutation(
            playlistId: playlist.id,
            source: playlist.source,
            folderId: null,
            rootlistPosition: const RootlistPosition.bottom(),
          ),
        ),
      ),
      ContextMenuAction(
        id: 'move-none',
        label: currentFolderId == null
            ? '✓ ${context.l10n.menuNoFolder}'
            : context.l10n.menuNoFolder,
        icon: Icons.folder_off_outlined,
        dividerBefore: true,
        onSelected: (_) => _runMutation(
          context,
          MovePlaylistToFolderMutation(
            playlistId: playlist.id,
            source: playlist.source,
            folderId: null,
          ),
        ),
      ),
      for (final folder in folders)
        ContextMenuAction(
          id: 'move-${folder.id}',
          label: currentFolderId == folder.id
              ? '✓ ${folder.title}'
              : folder.title,
          icon: Icons.folder,
          onSelected: (_) => _runMutation(
            context,
            MovePlaylistToFolderMutation(
              playlistId: playlist.id,
              source: playlist.source,
              folderId: folder.id,
            ),
          ),
        ),
    ];

    final actions = <ContextMenuAction>[
      // 1. Queue
      ContextMenuAction(
        id: 'play-next',
        label: context.l10n.menuPlayNext,
        icon: Icons.queue_play_next_rounded,
        onSelected: (_) async {
          final tracks = await _resolvePlaylistTracks(context, playlist);
          if (!context.mounted) return;
          await _playTracksNext(context, tracks);
        },
      ),
      ContextMenuAction(
        id: 'add-queue',
        label: context.l10n.menuAddToQueue,
        icon: Icons.queue_music,
        onSelected: (_) async {
          final tracks = await _resolvePlaylistTracks(context, playlist);
          if (!context.mounted) return;
          await _appendTracksToQueue(context, tracks);
        },
      ),
      // 2. Library & Organization
      if (perms.canSaveToLibrary || perms.canRemoveFromLibrary)
        ContextMenuAction(
          id: 'toggle-library',
          label: perms.canRemoveFromLibrary
              ? context.l10n.menuRemoveFromLibrary
              : context.l10n.menuAddToLibrary,
          icon: perms.canRemoveFromLibrary
              ? Icons.bookmark_remove
              : Icons.bookmark_add,
          iconColor: perms.canRemoveFromLibrary ? activeIconColor : null,
          dividerBefore: true,
          onSelected: (_) => _runMutation(
            context,
            SavePlaylistMutation(
              playlist: resolvedPlaylist,
              saved: !perms.canRemoveFromLibrary,
            ),
          ),
        ),
      if (perms.canPin)
        ContextMenuAction(
          id: 'toggle-pin',
          label: resolvedPlaylist.isPinned
              ? context.l10n.menuUnpinFromLibrary
              : context.l10n.menuPinToLibrary,
          icon: resolvedPlaylist.isPinned
              ? Icons.push_pin_outlined
              : Icons.push_pin,
          dividerBefore:
              !(perms.canSaveToLibrary || perms.canRemoveFromLibrary),
          onSelected: (_) => _runMutation(
            context,
            PinItemMutation(
              type: 'playlist',
              id: resolvedPlaylist.id,
              source: resolvedPlaylist.source,
              pinned: !resolvedPlaylist.isPinned,
              playlist: resolvedPlaylist,
            ),
          ),
        ),
      if (perms.canMoveToFolder)
        ContextMenuAction(
          id: 'move-folder',
          label: context.l10n.menuMoveToFolder,
          icon: Icons.folder_open,
          dividerBefore:
              !(perms.canSaveToLibrary || perms.canRemoveFromLibrary) &&
              !perms.canPin,
          children: moveChildren,
        ),
      if (fromSidebar)
        ContextMenuAction(
          id: 'hide-sidebar',
          label: context.l10n.menuHideFromSidebar,
          icon: Icons.visibility_off_outlined,
          dividerBefore:
              !(perms.canSaveToLibrary || perms.canRemoveFromLibrary) &&
              !perms.canPin &&
              !perms.canMoveToFolder,
          onSelected: (_) async {
            await SidebarHiddenStore.instance.hide(
              type: 'playlist',
              id: playlist.id,
              label: playlist.title,
            );
            if (!context.mounted) return;
            context.showInfoAlert(context.l10n.menuHiddenFromSidebar);
          },
        ),
      // 3. Edit & Customize
      if (perms.canEditDetails)
        ContextMenuAction(
          id: 'edit-details',
          label: context.l10n.menuEditDetails,
          icon: Icons.edit,
          dividerBefore: true,
          onSelected: (_) => PlaylistFolderModals.showEditPlaylistDetailsDialog(
            context,
            resolvedPlaylist,
            permissions: perms,
          ),
        ),
      if (perms.canChangeVisibility)
        ContextMenuAction(
          id: 'toggle-public',
          label: (playlist.isPublic ?? true)
              ? context.l10n.menuMakePrivate
              : context.l10n.menuMakePublic,
          icon: (playlist.isPublic ?? true)
              ? Icons.lock_outline
              : Icons.public,
          dividerBefore: !perms.canEditDetails,
          onSelected: (_) => _runMutation(
            context,
            EditPlaylistMutation(
              playlistId: playlist.id,
              source: playlist.source,
              isPublic: !(playlist.isPublic ?? true),
              isLocal: isLocal,
              isRemoteBacked: !isLocal || (localEntry?.isLinked ?? false),
            ),
          ),
        ),
      ContextMenuAction(
        id: 'custom-cover',
        label: context.l10n.menuSetCustomCover,
        icon: Icons.image_outlined,
        dividerBefore: !perms.canEditDetails && !perms.canChangeVisibility,
        onSelected: (_) =>
            PlaylistFolderModals.showCustomPlaylistCoverDialog(
              context,
              playlist,
            ),
      ),
      if (hasCustomCover)
        ContextMenuAction(
          id: 'reset-cover',
          label: context.l10n.menuResetOriginalCover,
          icon: Icons.restart_alt_rounded,
          onSelected: (_) async {
            await PlaylistCoverStore.instance.clearCustomCover(playlist.id);
            if (!context.mounted) return;
            context.showSuccessAlert(context.l10n.menuCustomCoverRemoved);
          },
        ),
      // 4. Download, Extras & Share
      ContextMenuAction(
        id: 'download',
        label: context.l10n.commonDownload,
        icon: Icons.download,
        dividerBefore: true,
        children: [
          ContextMenuAction(
            id: 'download-meta',
            label: context.l10n.menuDownloadMetadata,
            icon: Icons.description_outlined,
            onSelected: (_) async {
              try {
                await metadataManager.fetchFullPlaylistWithTracks(
                  playlist.id,
                  source: playlist.source,
                );
                if (!context.mounted) return;
                context.showSuccessAlert(
                  context.l10n.menuPlaylistMetadataCached,
                );
              } catch (e) {
                if (!context.mounted) return;
                context.showErrorAlert(
                  context.l10n.menuFailedCacheMetadata('$e'),
                );
              }
            },
          ),
          ContextMenuAction(
            id: 'download-cache',
            label: context.l10n.menuDownloadAudio,
            icon: Icons.download_outlined,
            onSelected: (_) async {
              final tracks = await _resolvePlaylistTracks(context, playlist);
              if (!context.mounted) return;
              if (tracks.isEmpty) {
                context.showWarningAlert(context.l10n.menuNoTracksToDownload);
                return;
              }
              final player = context
                  .read<global_audio_player.WispAudioHandler>();
              final results = await player.downloadTracks(tracks);
              if (!context.mounted) return;
              final queued = results[QueueDownloadResult.queued] ?? 0;
              context.showSuccessAlert(
                context.l10n.menuQueuedTracksForDownload(queued),
              );
            },
          ),
        ],
      ),
      ContextMenuAction(
        id: 'add-tastes',
        label: context.l10n.menuAddToTastes,
        icon: Icons.auto_awesome,
        onSelected: (_) async {
          final tracks = await _resolveAllPlaylistTracks(context, playlist);
          if (tracks.isEmpty) {
            if (!context.mounted) return;
            context.showWarningAlert(context.l10n.menuNoTracksInPlaylist);
            return;
          }
          await ListeningHabitsService.instance.enqueueTasteIngestion(
            tracks,
            sourceTitle: playlist.title,
          );
          if (!context.mounted) return;
          context.showInfoAlert(
            context.l10n.menuAddingToTastes(tracks.length),
          );
        },
      ),
      ContextMenuAction(
        id: 'share',
        label: context.l10n.commonShare,
        icon: Icons.share,
        onSelected: (_) => copyShareUrl(
          context,
          source: playlist.source,
          type: 'playlist',
          id: playlist.id,
        ),
      ),
      // 5. Destructive & Debug
      if (perms.canDelete)
        ContextMenuAction(
          id: 'delete',
          label: context.l10n.commonDelete,
          icon: Icons.delete_outline,
          destructive: true,
          dividerBefore: true,
          onSelected: (_) async {
            final confirm = await showDialog<bool>(
              context: context,
              builder: (dialogContext) {
                final dialogColors = dialogContext.colors;
                return AlertDialog(
                  backgroundColor: dialogColors.surfaceElevated,
                  title: Text(
                    dialogContext.l10n.menuDeletePlaylistTitle,
                    style: TextStyle(color: dialogColors.textPrimary),
                  ),
                  content: Text(
                    dialogContext.l10n.menuDeletePlaylistBody(playlist.title),
                    style: TextStyle(color: dialogColors.textSecondary),
                  ),
                  actions: [
                    GenericTextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: Text(
                        dialogContext.l10n.commonCancel,
                        style: TextStyle(color: dialogColors.textSecondary),
                      ),
                    ),
                    GenericFilledButton(
                      backgroundColor: Colors.red[700],
                      foregroundColor: Colors.white,
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: Text(dialogContext.l10n.commonDelete),
                    ),
                  ],
                );
              },
            );
            if (confirm != true || !context.mounted) return;
            await _runMutation(
              context,
              DeletePlaylistMutation(
                playlistId: playlist.id,
                source: playlist.source,
                isLocal: isLocal,
                isRemoteBacked: !isLocal || (localEntry?.isLinked ?? false),
              ),
              successOverride: context.l10n.menuPlaylistDeleted,
            );
          },
        ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          dividerBefore: !perms.canDelete,
          onSelected: (_) => InspectDialog.show(
            context,
            data: playlist.toJson(),
            title: context.l10n.menuInspectPlaylist,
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
          owner.isNotEmpty ? owner : headerContext.l10n.commonPlaylist,
          if (trackCount != null && trackCount > 0)
            headerContext.l10n.commonSongCount(trackCount),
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
    final metadataManager = context.read<MetadataManager>();
    final isSaved = libraryState.isAlbumSaved(parsedAlbum.id);
    final resolvedAlbum = isSaved
        ? (libraryState.albums.where((a) => a.id == parsedAlbum.id).firstOrNull ??
              parsedAlbum)
        : parsedAlbum;
    final perms = await metadataManager.albumPermissions(
      resolvedAlbum.id,
      source: resolvedAlbum.source,
      context: resolvedAlbum,
      inLibrary: isSaved,
      isPinned: resolvedAlbum.isPinned,
    );
    if (!context.mounted) return;
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final canToggleAlbumLib =
        perms.canSaveToLibrary || perms.canRemoveFromLibrary;
    final albumIsSaved = perms.canRemoveFromLibrary || (isSaved && !perms.canSaveToLibrary);
    final hasAlbumRadio = metadataManager.hasCapability(
      MetadataCapability.radio,
      source: resolvedAlbum.source,
    );
    final actions = <ContextMenuAction>[
      // 1. Queue
      ContextMenuAction(
        id: 'play-next',
        label: context.l10n.menuPlayNext,
        icon: Icons.queue_play_next_rounded,
        onSelected: (_) async {
          final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
          if (!context.mounted) return;
          await _playTracksNext(context, tracks);
        },
      ),
      ContextMenuAction(
        id: 'add-queue',
        label: context.l10n.menuAddToQueue,
        icon: Icons.queue_music,
        onSelected: (_) async {
          final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
          if (!context.mounted) return;
          await _appendTracksToQueue(context, tracks);
        },
      ),
      // 2. Library
      if (canToggleAlbumLib)
        ContextMenuAction(
          id: 'toggle-library',
          label: albumIsSaved
              ? context.l10n.menuRemoveFromLibrary
              : context.l10n.menuAddToLibrary,
          icon: albumIsSaved ? Icons.bookmark_remove : Icons.bookmark_add,
          iconColor: albumIsSaved ? activeIconColor : null,
          dividerBefore: true,
          onSelected: (_) => _runMutation(
            context,
            SaveAlbumMutation(album: resolvedAlbum, saved: !albumIsSaved),
            successOverride: albumIsSaved
                ? context.l10n.menuAlbumRemovedFromLibrary
                : context.l10n.menuAlbumSaved,
          ),
        ),
      if (perms.canPin)
        ContextMenuAction(
          id: 'toggle-pin',
          label: resolvedAlbum.isPinned
              ? context.l10n.menuUnpinFromLibrary
              : context.l10n.menuPinToLibrary,
          icon: resolvedAlbum.isPinned
              ? Icons.push_pin_outlined
              : Icons.push_pin,
          dividerBefore: !canToggleAlbumLib,
          onSelected: (_) => _runMutation(
            context,
            PinItemMutation(
              type: 'album',
              id: resolvedAlbum.id,
              source: resolvedAlbum.source,
              pinned: !resolvedAlbum.isPinned,
              album: resolvedAlbum,
            ),
          ),
        ),
      ContextMenuAction(
        id: 'add-to-playlist',
        label: context.l10n.menuAddToPlaylist,
        icon: Icons.playlist_add,
        dividerBefore: !canToggleAlbumLib && !perms.canPin,
        onSelected: (_) async {
          final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
          if (!context.mounted) return;
          await PlaylistPickerDialog.show(
            context,
            tracks: tracks,
            title: context.l10n.menuAddAlbumToPlaylist,
          );
        },
      ),
      // 3. Discover & Data
      if (hasAlbumRadio)
        ContextMenuAction(
          id: 'go-radio',
          label: context.l10n.menuGoToAlbumRadio,
          icon: Icons.radio_rounded,
          dividerBefore: true,
          onSelected: (_) => openEntityRadio(
            context,
            type: 'album',
            id: resolvedAlbum.id,
            source: resolvedAlbum.source,
          ),
        ),
      ContextMenuAction(
        id: 'download',
        label: context.l10n.commonDownload,
        icon: Icons.download,
        dividerBefore: !hasAlbumRadio,
        children: [
          ContextMenuAction(
            id: 'download-meta',
            label: context.l10n.menuDownloadMetadata,
            icon: Icons.description_outlined,
            onSelected: (_) async {
              try {
                final metadataManager = context.read<MetadataManager>();
                await metadataManager.fetchFullAlbumWithTracks(
                  resolvedAlbum.id,
                  source: resolvedAlbum.source,
                );
                if (!context.mounted) return;
                context.showSuccessAlert(context.l10n.menuAlbumMetadataCached);
              } catch (e) {
                if (!context.mounted) return;
                context.showErrorAlert(
                  context.l10n.menuFailedCacheMetadata('$e'),
                );
              }
            },
          ),
          ContextMenuAction(
            id: 'download-cache',
            label: context.l10n.menuDownloadAudio,
            icon: Icons.download_outlined,
            onSelected: (_) async {
              final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
              if (!context.mounted) return;
              if (tracks.isEmpty) {
                context.showWarningAlert(context.l10n.menuNoTracksToDownload);
                return;
              }
              final player = context
                  .read<global_audio_player.WispAudioHandler>();
              final results = await player.downloadTracks(tracks);
              if (!context.mounted) return;
              final queued = results[QueueDownloadResult.queued] ?? 0;
              context.showSuccessAlert(
                context.l10n.menuQueuedTracksForDownload(queued),
              );
            },
          ),
        ],
      ),
      ContextMenuAction(
        id: 'add-tastes',
        label: context.l10n.menuAddToTastes,
        icon: Icons.auto_awesome,
        onSelected: (_) async {
          final tracks = await _resolveAlbumTracks(context, resolvedAlbum);
          if (tracks.isEmpty) {
            if (!context.mounted) return;
            context.showWarningAlert(context.l10n.menuNoTracksInAlbum);
            return;
          }
          await ListeningHabitsService.instance.enqueueTasteIngestion(
            tracks,
            sourceTitle: resolvedAlbum.title,
          );
          if (!context.mounted) return;
          context.showInfoAlert(
            context.l10n.menuAddingToTastes(tracks.length),
          );
        },
      ),
      // 4. Share & Debug
      ContextMenuAction(
        id: 'share',
        label: context.l10n.commonShare,
        icon: Icons.share,
        dividerBefore: true,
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
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: resolvedAlbum.toJson(),
            title: context.l10n.menuInspectAlbum,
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
          headerContext.l10n.commonAlbum,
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
    final metadataManager = context.read<MetadataManager>();
    final isFollowed = libraryState.isArtistFollowed(artist.id);
    final resolvedArtist = isFollowed
        ? (libraryState.artists.where((a) => a.id == artist.id).firstOrNull ??
              artist)
        : artist;
    final isBlocked = BlockedArtistsStore.instance.isArtistBlocked(artist.id);
    final perms = await metadataManager.artistPermissions(
      resolvedArtist.id,
      source: resolvedArtist.source,
      context: resolvedArtist,
      isFollowing: isFollowed,
      isPinned: resolvedArtist.isPinned,
      isBlocked: isBlocked,
    );
    if (!context.mounted) return;
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final canToggleFollow = perms.canFollow || perms.canUnfollow;
    final artistIsFollowed =
        perms.canUnfollow || (isFollowed && !perms.canFollow);
    final actions = <ContextMenuAction>[
      // 1. Library
      if (canToggleFollow)
        ContextMenuAction(
          id: 'follow-toggle',
          label: artistIsFollowed
              ? context.l10n.commonUnfollow
              : context.l10n.commonFollow,
          icon: artistIsFollowed ? Icons.person_remove : Icons.person_add,
          iconColor: artistIsFollowed ? activeIconColor : null,
          onSelected: (_) => _runMutation(
            context,
            FollowArtistMutation(
              artist: resolvedArtist,
              following: !artistIsFollowed,
            ),
            successOverride: artistIsFollowed
                ? context.l10n.menuArtistUnfollowed
                : context.l10n.menuArtistFollowed,
          ),
        ),
      if (perms.canPin)
        ContextMenuAction(
          id: 'toggle-pin',
          label: resolvedArtist.isPinned
              ? context.l10n.menuUnpinFromLibrary
              : context.l10n.menuPinToLibrary,
          icon: resolvedArtist.isPinned
              ? Icons.push_pin_outlined
              : Icons.push_pin,
          onSelected: (_) => _runMutation(
            context,
            PinItemMutation(
              type: 'artist',
              id: resolvedArtist.id,
              source: resolvedArtist.source,
              pinned: !resolvedArtist.isPinned,
              artist: resolvedArtist,
            ),
          ),
        ),
      // 2. Discover & Safety
      if (perms.canRadio)
        ContextMenuAction(
          id: 'go-radio',
          label: context.l10n.menuGoToArtistRadio,
          icon: Icons.radio_rounded,
          dividerBefore: true,
          onSelected: (_) => openEntityRadio(
            context,
            type: 'artist',
            id: resolvedArtist.id,
            source: resolvedArtist.source,
          ),
        ),
      ContextMenuAction(
        id: 'block-artist-toggle',
        label: isBlocked
            ? context.l10n.menuAllowArtist
            : context.l10n.menuDontPlayArtist,
        icon: isBlocked
            ? Icons.check_circle_outline
            : Icons.do_not_disturb_on_outlined,
        dividerBefore: !perms.canRadio,
        onSelected: (_) async {
          await BlockedArtistsStore.instance.toggleArtistBlocked(
            resolvedArtist.id,
            name: resolvedArtist.name,
          );
          if (!context.mounted) return;
          context.showInfoAlert(
            isBlocked
                ? context.l10n.menuArtistAllowedAgain(resolvedArtist.name)
                : context.l10n.menuWontPlayArtist(resolvedArtist.name),
          );
        },
      ),
      // 3. Data, Share & Debug
      ContextMenuAction(
        id: 'download-metadata',
        label: context.l10n.menuDownloadMetadata,
        icon: Icons.download_outlined,
        dividerBefore: true,
        onSelected: (_) async {
          try {
            await context.read<MetadataManager>().getArtistInfo(
              artist.id,
              source: artist.source,
            );
            if (!context.mounted) return;
            context.showSuccessAlert(context.l10n.menuArtistMetadataRefreshed);
          } catch (e) {
            if (!context.mounted) return;
            context.showErrorAlert(context.l10n.menuFailedRefreshArtist('$e'));
          }
        },
      ),
      ContextMenuAction(
        id: 'share',
        label: context.l10n.commonShare,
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
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: artist.toJson(),
            title: context.l10n.menuInspectArtist,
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
        subtitle: headerContext.l10n.commonArtist,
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
    bool fromSidebar = false,
  }) async {
    final metadataManager = context.read<MetadataManager>();
    final isRemote = folder.id.startsWith('spotify:user:') &&
        folder.id.contains(':folder:');
    final perms = await metadataManager.folderPermissions(
      folder.id,
      isRemote: isRemote,
      isPinned: folder.isPinned,
    );
    if (!context.mounted) return;

    final actions = <ContextMenuAction>[
      if (perms.canPin)
        ContextMenuAction(
          id: 'toggle-pin',
          label: folder.isPinned
              ? context.l10n.menuUnpinFromLibrary
              : context.l10n.menuPinToLibrary,
          icon: folder.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
          onSelected: (_) => _runMutation(
            context,
            PinItemMutation(
              type: 'folder',
              id: folder.id,
              source: metadataManager.activeCartridgeId,
              pinned: !folder.isPinned,
            ),
          ),
        ),
      if (perms.canRename)
        ContextMenuAction(
          id: 'rename',
          label: context.l10n.commonRename,
          icon: Icons.edit,
          onSelected: (_) =>
              PlaylistFolderModals.showRenameFolderDialog(context, folder),
        ),
      if (perms.canChangeThumbnail)
        ContextMenuAction(
          id: 'change-thumbnail',
          label: context.l10n.menuChangeThumbnail,
          icon: Icons.image_outlined,
          onSelected: (_) =>
              PlaylistFolderModals.showChangeThumbnailDialog(context, folder),
        ),
      if (fromSidebar)
        ContextMenuAction(
          id: 'hide-sidebar',
          label: context.l10n.menuHideFromSidebar,
          icon: Icons.visibility_off_outlined,
          onSelected: (_) async {
            await SidebarHiddenStore.instance.hide(
              type: 'folder',
              id: folder.id,
              label: folder.title,
            );
            if (!context.mounted) return;
            context.showInfoAlert(context.l10n.menuHiddenFromSidebar);
          },
        ),
      if (perms.canDelete)
        ContextMenuAction(
          id: 'delete',
          label: context.l10n.commonDelete,
          icon: Icons.delete_outline,
          destructive: true,
          dividerBefore: true,
          onSelected: (_) => _runMutation(
            context,
            DeleteFolderMutation(
              folderId: folder.id,
              source: metadataManager.activeCartridgeId,
              isRemote: isRemote,
            ),
          ),
        ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          dividerBefore: !perms.canDelete,
          onSelected: (_) => InspectDialog.show(
            context,
            data: folder.toJson(),
            title: context.l10n.menuInspectFolder,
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
    UserPermissions? permissions,
    VoidCallback? onStateChanged,
  }) async {
    final isDebugMode =
        context.read<PreferencesProvider>().debugModeEnabled;
    final metadataManager = context.read<MetadataManager>();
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
    final displayName = user is GenericUser
        ? user.displayName
        : (user is GenericSimpleUser ? user.displayName : '');
    final source = user is GenericUser
        ? user.source
        : (user is GenericSimpleUser
              ? user.source
              : metadataManager.activeCartridgeId);

    UserPermissions? perms = permissions;
    if (perms == null && id.isNotEmpty) {
      perms = await metadataManager.userPermissions(
        id,
        source: source,
        context: user is GenericUser ? user : null,
      );
    }
    if (!context.mounted) return;

    final actions = <ContextMenuAction>[
      // 1. Profile / Follow
      if (perms != null && perms.canEditProfile)
        ContextMenuAction(
          id: 'edit-profile',
          label: context.l10n.menuEditProfile,
          icon: Icons.edit_outlined,
          onSelected: (_) async {
            await PlaylistFolderModals.showEditUserProfileDialog(
              context,
              currentName: displayName,
              source: source,
            );
            onStateChanged?.call();
          },
        ),
      if (perms != null && (perms.canFollow || perms.canUnfollow))
        ContextMenuAction(
          id: 'follow-user',
          label: perms.canUnfollow
              ? context.l10n.commonUnfollow
              : context.l10n.commonFollow,
          icon: perms.canUnfollow ? Icons.person_remove : Icons.person_add,
          onSelected: (_) async {
            await _runMutation(
              context,
              FollowUserMutation(
                userId: id,
                source: source,
                following: !perms!.canUnfollow,
                displayName: displayName,
              ),
            );
            onStateChanged?.call();
          },
        ),
      // 2. Privacy & Safety
      if (perms != null && perms.canHideActivity)
        ContextMenuAction(
          id: 'toggle-activity-hidden',
          label: (perms.isActivityHidden ?? false)
              ? context.l10n.menuShowListeningActivity
              : context.l10n.menuHideListeningActivity,
          icon: (perms.isActivityHidden ?? false)
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          dividerBefore: true,
          onSelected: (_) async {
            final currentlyHidden = perms!.isActivityHidden ?? false;
            try {
              await metadataManager.setUserActivityHidden(
                id,
                !currentlyHidden,
                source: source,
              );
              if (!context.mounted) return;
              context.showSuccessAlert(
                currentlyHidden
                    ? context.l10n.menuListeningActivityShown
                    : context.l10n.menuListeningActivityHidden,
              );
              onStateChanged?.call();
            } catch (e) {
              if (!context.mounted) return;
              context.showErrorAlert(
                context.l10n.menuActivityVisibilityFailed('$e'),
              );
            }
          },
        ),
      if (perms != null && perms.canBlock)
        ContextMenuAction(
          id: 'block-user-toggle',
          label: perms.isBlocked
              ? context.l10n.menuUnblockUser
              : context.l10n.menuBlockUser,
          icon: perms.isBlocked ? Icons.lock_open : Icons.block,
          destructive: !perms.isBlocked,
          dividerBefore: !perms.canHideActivity,
          onSelected: (_) async {
            final wasBlocked = perms!.isBlocked;
            try {
              if (wasBlocked) {
                await metadataManager.unblockUser(id, source: source);
              } else {
                await metadataManager.blockUser(id, source: source);
              }
              if (!context.mounted) return;
              context.showSuccessAlert(
                wasBlocked
                    ? context.l10n.menuUserUnblocked
                    : context.l10n.menuUserBlocked,
              );
              onStateChanged?.call();
            } catch (e) {
              if (!context.mounted) return;
              context.showErrorAlert(
                context.l10n.menuBlockStatusFailed('$e'),
              );
            }
          },
        ),
      // 3. Share & Debug
      if (id.isNotEmpty)
        ContextMenuAction(
          id: 'share',
          label: context.l10n.commonShare,
          icon: Icons.share,
          dividerBefore: true,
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
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          dividerBefore: id.isEmpty,
          onSelected: (_) => InspectDialog.show(
            context,
            data: userData,
            title: context.l10n.menuInspectUser,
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

  static Future<void> showShowMenu(
    BuildContext context, {
    required GenericShow show,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final libraryState = context.read<LibraryState>();
    final metadataManager = context.read<MetadataManager>();
    final isSaved = libraryState.isShowSaved(show.id);
    final perms = await metadataManager.showPermissions(
      show.id,
      source: show.source,
      context: show,
      inLibrary: isSaved,
      isPinned: show.isPinned,
    );
    if (!context.mounted) return;
    final activeIconColor = Theme.of(context).colorScheme.primary;

    final canToggleShow =
        perms.canSaveToLibrary || perms.canRemoveFromLibrary;
    final showIsSaved =
        perms.canRemoveFromLibrary || (isSaved && !perms.canSaveToLibrary);
    final actions = <ContextMenuAction>[
      if (canToggleShow)
        ContextMenuAction(
          id: 'toggle-follow',
          label: showIsSaved
              ? context.l10n.commonUnfollow
              : context.l10n.commonFollow,
          icon: showIsSaved ? Icons.bookmark_remove : Icons.bookmark_add,
          iconColor: showIsSaved ? activeIconColor : null,
          onSelected: (_) => _runMutation(
            context,
            SaveShowMutation(show: show, saved: !showIsSaved),
          ),
        ),
      if (perms.canPin)
        ContextMenuAction(
          id: 'toggle-pin',
          label: show.isPinned
              ? context.l10n.menuUnpinFromLibrary
              : context.l10n.menuPinToLibrary,
          icon: show.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
          onSelected: (_) => _runMutation(
            context,
            PinItemMutation(
              type: 'show',
              id: show.id,
              source: show.source,
              pinned: !show.isPinned,
            ),
          ),
        ),
      ContextMenuAction(
        id: 'share',
        label: context.l10n.commonShare,
        icon: Icons.share,
        dividerBefore: true,
        onSelected: (_) => copyShareUrl(
          context,
          source: show.source,
          type: 'show',
          id: show.id,
        ),
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: show.toJson(),
            title: context.l10n.menuInspectShow,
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
        title: show.title,
        subtitle: show.publisher,
        thumbnailUrl: show.thumbnailUrl,
        source: show.source,
        fallbackIcon: Icons.podcasts_rounded,
      ),
    );
  }

  static Future<void> showEpisodeMenu(
    BuildContext context, {
    required GenericEpisode episode,
    Offset? globalPosition,
    Rect? anchorRect,
  }) async {
    final metadataManager = context.read<MetadataManager>();
    final progressStore = EpisodeProgressStore.instance;
    final entry = progressStore.getEntry(episode.id);
    final isDone = entry?.done ?? episode.finished;
    final perms = await metadataManager.episodePermissions(
      episode.id,
      source: episode.source,
      context: episode,
      isFinished: isDone,
    );
    if (!context.mounted) return;
    final song = episode.toSong();

    final canSaveEpisode =
        perms.canSaveToLibrary || perms.canRemoveFromLibrary;
    final actions = <ContextMenuAction>[
      // 1. Playback & Queue
      if (perms.canPlay)
        ContextMenuAction(
          id: 'play-episode',
          label: context.l10n.commonPlay,
          icon: Icons.play_arrow_rounded,
          onSelected: (_) => context.read<PlaybackCoordinator>().setQueue(
            [song],
            startIndex: 0,
            play: true,
            playbackContext: global_audio_player.PlaybackContext(
              type: global_audio_player.PlaybackContextType.show,
              id: episode.showId,
              name: episode.showName,
              source: episode.source,
            ),
          ),
        ),
      if (perms.canPlay)
        ContextMenuAction(
          id: 'play-next',
          label: context.l10n.menuPlayNext,
          icon: Icons.queue_play_next_rounded,
          onSelected: (_) => _playTracksNext(context, [song]),
        ),
      if (perms.canPlay)
        ContextMenuAction(
          id: 'add-queue',
          label: context.l10n.menuAddToQueue,
          icon: Icons.queue_music,
          onSelected: (_) => _appendTracksToQueue(context, [song]),
        ),
      // 2. Library & Progress
      if (canSaveEpisode)
        ContextMenuAction(
          id: 'save-episode',
          label: perms.canRemoveFromLibrary
              ? context.l10n.menuRemoveFromYourEpisodes
              : context.l10n.menuSaveToYourEpisodes,
          icon: perms.canRemoveFromLibrary
              ? Icons.bookmark_remove
              : Icons.bookmark_add,
          dividerBefore: true,
          onSelected: (_) => _runMutation(
            context,
            SaveEpisodeMutation(
              episode: episode,
              saved: !perms.canRemoveFromLibrary,
            ),
          ),
        ),
      ContextMenuAction(
        id: 'mark-done-toggle',
        label: isDone
            ? context.l10n.menuMarkAsUnplayed
            : context.l10n.menuMarkAsPlayed,
        icon: isDone ? Icons.radio_button_unchecked : Icons.check_circle_outline,
        dividerBefore: !canSaveEpisode,
        onSelected: (_) async {
          final durMs = episode.durationMs > 0
              ? episode.durationMs
              : episode.durationSecs * 1000;
          await progressStore.markDone(episode.id, !isDone, durationMs: durMs);
          if (!context.mounted) return;
          context.showSuccessAlert(
            isDone
                ? context.l10n.menuMarkedAsUnplayed
                : context.l10n.menuMarkedAsPlayed,
          );
        },
      ),
      // 3. Navigate, Share & Debug
      if (episode.showId.isNotEmpty)
        ContextMenuAction(
          id: 'go-show',
          label: context.l10n.menuGoToShow,
          icon: Icons.podcasts_rounded,
          dividerBefore: true,
          onSelected: (_) => AppNavigation.instance.openShow(
            context,
            showId: episode.showId,
            source: episode.source,
          ),
        ),
      ContextMenuAction(
        id: 'share',
        label: context.l10n.commonShare,
        icon: Icons.share,
        dividerBefore: episode.showId.isEmpty,
        onSelected: (_) => copyShareUrl(
          context,
          source: episode.source,
          type: 'episode',
          id: episode.id,
        ),
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled)
        ContextMenuAction(
          id: 'inspect-element',
          label: context.l10n.menuInspectElement,
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: episode.toJson(),
            title: context.l10n.menuInspectEpisode,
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
        title: episode.title,
        subtitle: episode.showName,
        thumbnailUrl: episode.thumbnailUrl,
        source: episode.source,
        fallbackIcon: Icons.podcasts_rounded,
      ),
    );
  }
}

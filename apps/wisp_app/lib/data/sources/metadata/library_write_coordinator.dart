// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';

/// Result returned by [LibraryWriteCoordinator.execute].
class LibraryMutationResult {
  final bool success;
  final String message;
  final String? createdId;
  final Object? error;
  final bool blocked;

  const LibraryMutationResult({
    required this.success,
    required this.message,
    this.createdId,
    this.error,
    this.blocked = false,
  });

  factory LibraryMutationResult.ok(String message, {String? createdId}) =>
      LibraryMutationResult(
        success: true,
        message: message,
        createdId: createdId,
      );

  factory LibraryMutationResult.blocked(String reason) =>
      LibraryMutationResult(success: false, message: reason, blocked: true);

  factory LibraryMutationResult.fail(String message, [Object? error]) =>
      LibraryMutationResult(success: false, message: message, error: error);
}

/// Sealed command hierarchy for every library/social/playlist mutation.
/// Modeled on rustify's `Change` + `Undo` pipeline so all writes share one
/// serialized queue, one 3-check permission gate, and consistent rollback.
sealed class LibraryMutation {
  const LibraryMutation();
  String get successMessage;
}

class LikeTrackMutation extends LibraryMutation {
  final GenericSong track;
  final bool liked;
  const LikeTrackMutation({required this.track, required this.liked});
  @override
  String get successMessage => liked ? 'Added to Likes' : 'Removed from Likes';
}

class SavePlaylistMutation extends LibraryMutation {
  final GenericPlaylist playlist;
  final bool saved;
  const SavePlaylistMutation({required this.playlist, required this.saved});
  @override
  String get successMessage =>
      saved ? 'Saved playlist to library' : 'Removed playlist from library';
}

class SaveAlbumMutation extends LibraryMutation {
  final GenericAlbum album;
  final bool saved;
  const SaveAlbumMutation({required this.album, required this.saved});
  @override
  String get successMessage =>
      saved ? 'Album saved to library' : 'Album removed from library';
}

class FollowArtistMutation extends LibraryMutation {
  final GenericSimpleArtist artist;
  final bool following;
  const FollowArtistMutation({required this.artist, required this.following});
  @override
  String get successMessage =>
      following ? 'Following artist' : 'Unfollowed artist';
}

class SaveShowMutation extends LibraryMutation {
  final GenericShow show;
  final bool saved;
  const SaveShowMutation({required this.show, required this.saved});
  @override
  String get successMessage =>
      saved ? 'Following show' : 'Unfollowed show';
}

class SaveEpisodeMutation extends LibraryMutation {
  final GenericEpisode episode;
  final bool saved;
  const SaveEpisodeMutation({required this.episode, required this.saved});
  @override
  String get successMessage =>
      saved ? 'Episode saved' : 'Episode removed';
}

class FollowUserMutation extends LibraryMutation {
  final String userId;
  final String source;
  final bool following;
  final String? displayName;
  const FollowUserMutation({
    required this.userId,
    required this.source,
    required this.following,
    this.displayName,
  });
  @override
  String get successMessage {
    final target = displayName?.isNotEmpty == true ? ' $displayName' : ' user';
    return following ? 'Following$target' : 'Unfollowed$target';
  }
}

class PinItemMutation extends LibraryMutation {
  final String type; // 'playlist' | 'album' | 'artist' | 'show' | 'folder'
  final String id;
  final String source;
  final bool pinned;
  final GenericPlaylist? playlist;
  final GenericAlbum? album;
  final GenericSimpleArtist? artist;
  const PinItemMutation({
    required this.type,
    required this.id,
    required this.source,
    required this.pinned,
    this.playlist,
    this.album,
    this.artist,
  });
  @override
  String get successMessage =>
      pinned ? 'Pinned to your library' : 'Unpinned from your library';
}

class CreatePlaylistMutation extends LibraryMutation {
  final String name;
  final String? description;
  final bool isPublic;
  final String? source;
  final List<GenericSong> initialTracks;
  const CreatePlaylistMutation({
    required this.name,
    this.description,
    this.isPublic = false,
    this.source,
    this.initialTracks = const [],
  });
  @override
  String get successMessage => 'Created "$name"';
}

class EditPlaylistMutation extends LibraryMutation {
  final String playlistId;
  final String source;
  final String? name;
  final String? description;
  final bool? isPublic;
  final bool isLocal;
  final bool isRemoteBacked;
  const EditPlaylistMutation({
    required this.playlistId,
    required this.source,
    this.name,
    this.description,
    this.isPublic,
    this.isLocal = false,
    this.isRemoteBacked = true,
  });
  @override
  String get successMessage => 'Playlist details updated';
}

class DeletePlaylistMutation extends LibraryMutation {
  final String playlistId;
  final String source;
  final bool isLocal;
  final bool isRemoteBacked;
  const DeletePlaylistMutation({
    required this.playlistId,
    required this.source,
    this.isLocal = false,
    this.isRemoteBacked = true,
  });
  @override
  String get successMessage => 'Playlist deleted';
}

class AddTracksToPlaylistMutation extends LibraryMutation {
  final String playlistId;
  final String source;
  final List<GenericSong> tracks;
  final bool isLocal;
  const AddTracksToPlaylistMutation({
    required this.playlistId,
    required this.source,
    required this.tracks,
    this.isLocal = false,
  });
  @override
  String get successMessage =>
      tracks.length == 1 ? 'Added to playlist' : 'Added ${tracks.length} songs to playlist';
}

class RemovePlaylistItemsMutation extends LibraryMutation {
  final String playlistId;
  final String source;
  final List<String> trackIds;
  final List<String> uidsOrIds;
  final bool isLocal;
  const RemovePlaylistItemsMutation({
    required this.playlistId,
    required this.source,
    required this.trackIds,
    List<String>? uidsOrIds,
    this.isLocal = false,
  }) : uidsOrIds = uidsOrIds ?? trackIds;
  @override
  String get successMessage =>
      trackIds.length == 1 ? 'Removed from playlist' : 'Removed ${trackIds.length} songs';
}

class ReorderPlaylistItemMutation extends LibraryMutation {
  final String playlistId;
  final String source;
  final String? itemUid;
  final PlaylistMovePosition? position;
  final int? oldIndex;
  final int? newIndex;
  final bool isLocal;
  const ReorderPlaylistItemMutation({
    required this.playlistId,
    required this.source,
    this.itemUid,
    this.position,
    this.oldIndex,
    this.newIndex,
    this.isLocal = false,
  });
  @override
  String get successMessage => 'Playlist order updated';
}

class CreateFolderMutation extends LibraryMutation {
  final String name;
  final String? source;
  final RootlistPosition position;
  const CreateFolderMutation({
    required this.name,
    this.source,
    this.position = const RootlistPosition.top(),
  });
  @override
  String get successMessage => 'Folder created';
}

class RenameFolderMutation extends LibraryMutation {
  final String folderId;
  final String newName;
  final String? source;
  final bool isRemote;
  const RenameFolderMutation({
    required this.folderId,
    required this.newName,
    this.source,
    this.isRemote = false,
  });
  @override
  String get successMessage => 'Folder renamed';
}

class DeleteFolderMutation extends LibraryMutation {
  final String folderId;
  final String? source;
  final bool isRemote;
  const DeleteFolderMutation({
    required this.folderId,
    this.source,
    this.isRemote = false,
  });
  @override
  String get successMessage => 'Folder deleted';
}

class MovePlaylistToFolderMutation extends LibraryMutation {
  final String playlistId;
  final String source;
  final String? folderId;
  final RootlistPosition? rootlistPosition;
  const MovePlaylistToFolderMutation({
    required this.playlistId,
    required this.source,
    this.folderId,
    this.rootlistPosition,
  });
  @override
  String get successMessage =>
      folderId != null ? 'Moved to folder' : 'Moved playlist';
}

class EditUserProfileMutation extends LibraryMutation {
  final String displayName;
  final String source;
  const EditUserProfileMutation({
    required this.displayName,
    required this.source,
  });
  @override
  String get successMessage => 'Profile updated';
}

class BlockUserMutation extends LibraryMutation {
  final String userId;
  final String source;
  final bool blocked;
  final String? displayName;
  const BlockUserMutation({
    required this.userId,
    required this.source,
    required this.blocked,
    this.displayName,
  });
  @override
  String get successMessage {
    final target = displayName?.isNotEmpty == true ? ' $displayName' : ' user';
    return blocked ? 'Blocked$target' : 'Unblocked$target';
  }
}

class HideUserActivityMutation extends LibraryMutation {
  final String userId;
  final String source;
  final bool hidden;
  const HideUserActivityMutation({
    required this.userId,
    required this.source,
    required this.hidden,
  });
  @override
  String get successMessage =>
      hidden ? 'Hidden their activity' : 'Showing their activity';
}

class ExcludeFromTasteMutation extends LibraryMutation {
  final String trackId;
  final String source;
  final bool excluded;
  const ExcludeFromTasteMutation({
    required this.trackId,
    required this.source,
    required this.excluded,
  });
  @override
  String get successMessage => excluded
      ? 'Excluded from your taste profile'
      : 'Included in your taste profile';
}

/// Centralized, serialized mutation coordinator for wisp.
/// Enforces the 3-check write gate (global `allowWriting`, cartridge auth/capability,
/// entity permission), performs optimistic updates, invalidates caches on success,
/// and rolls back cleanly on failure.
class LibraryWriteCoordinator extends ChangeNotifier {
  MetadataManager? _metadataManager;
  LibraryState? _libraryState;
  LibraryFolderState? _folderState;
  LocalPlaylistState? _localPlaylistState;
  Future<void> _queue = Future<void>.value();
  int _inFlightCount = 0;

  bool get isBusy => _inFlightCount > 0;

  void bind({
    required MetadataManager metadataManager,
    required LibraryState libraryState,
    required LibraryFolderState folderState,
    required LocalPlaylistState localPlaylistState,
  }) {
    _metadataManager = metadataManager;
    _libraryState = libraryState;
    _folderState = folderState;
    _localPlaylistState = localPlaylistState;
  }

  /// Executes [mutation] on the serialized write queue.
  Future<LibraryMutationResult> execute(
    LibraryMutation mutation, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    final completer = Completer<LibraryMutationResult>();
    _inFlightCount++;
    if (_inFlightCount == 1) notifyListeners();

    _queue = _queue.then((_) async {
      try {
        final result = await _runMutation(mutation).timeout(
          timeout,
          onTimeout: () => LibraryMutationResult.fail(
            'Request timed out. Please try again.',
          ),
        );
        completer.complete(result);
      } catch (e, stack) {
        logger.e(
          '[LibraryWriteCoordinator] Unexpected error for ${mutation.runtimeType}',
          error: e,
          stackTrace: stack,
        );
        completer.complete(
          LibraryMutationResult.fail('Failed to save changes: $e', e),
        );
      } finally {
        _inFlightCount = (_inFlightCount - 1).clamp(0, 1 << 20);
        if (_inFlightCount == 0) notifyListeners();
      }
    });

    return completer.future;
  }

  Future<LibraryMutationResult> _runMutation(LibraryMutation mutation) async {
    final metadata = _metadataManager;
    if (metadata == null) {
      return LibraryMutationResult.fail('Metadata manager is not ready.');
    }

    switch (mutation) {
      case LikeTrackMutation():
        return _handleLikeTrack(metadata, mutation);
      case SavePlaylistMutation():
        return _handleSavePlaylist(metadata, mutation);
      case SaveAlbumMutation():
        return _handleSaveAlbum(metadata, mutation);
      case FollowArtistMutation():
        return _handleFollowArtist(metadata, mutation);
      case SaveShowMutation():
        return _handleSaveShow(metadata, mutation);
      case SaveEpisodeMutation():
        return _handleSaveEpisode(metadata, mutation);
      case FollowUserMutation():
        return _handleFollowUser(metadata, mutation);
      case PinItemMutation():
        return _handlePinItem(metadata, mutation);
      case CreatePlaylistMutation():
        return _handleCreatePlaylist(metadata, mutation);
      case EditPlaylistMutation():
        return _handleEditPlaylist(metadata, mutation);
      case DeletePlaylistMutation():
        return _handleDeletePlaylist(metadata, mutation);
      case AddTracksToPlaylistMutation():
        return _handleAddTracks(metadata, mutation);
      case RemovePlaylistItemsMutation():
        return _handleRemoveItems(metadata, mutation);
      case ReorderPlaylistItemMutation():
        return _handleReorderItem(metadata, mutation);
      case CreateFolderMutation():
        return _handleCreateFolder(metadata, mutation);
      case RenameFolderMutation():
        return _handleRenameFolder(metadata, mutation);
      case DeleteFolderMutation():
        return _handleDeleteFolder(metadata, mutation);
      case MovePlaylistToFolderMutation():
        return _handleMovePlaylistToFolder(metadata, mutation);
      case EditUserProfileMutation():
        return _handleEditUserProfile(metadata, mutation);
      case BlockUserMutation():
        return _handleBlockUser(metadata, mutation);
      case HideUserActivityMutation():
        return _handleHideUserActivity(metadata, mutation);
      case ExcludeFromTasteMutation():
        return _handleExcludeFromTaste(metadata, mutation);
    }
  }

  String? _checkRemoteWriteGate(
    MetadataManager metadata, {
    required String? source,
    MetadataCapability? capability,
  }) {
    if (!metadata.allowWriting) {
      return 'Read-only mode is enabled in Accounts settings.';
    }
    if (!metadata.isAuthenticatedFor(source: source)) {
      return 'Cartridge is not connected.';
    }
    if (capability != null &&
        !metadata.canWriteTo(source: source, requiredCapability: capability)) {
      return 'This cartridge does not support this action.';
    }
    return null;
  }

  Future<LibraryMutationResult> _handleLikeTrack(
    MetadataManager metadata,
    LikeTrackMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.track.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);
    try {
      if (m.liked) {
        await metadata.likeTrack(m.track, source: m.track.source);
      } else {
        await metadata.unlikeTrack(m.track, source: m.track.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update like status: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleSavePlaylist(
    MetadataManager metadata,
    SavePlaylistMutation m,
  ) async {
    final library = _libraryState;
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.playlist.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final perms = await metadata.playlistPermissions(
      m.playlist.id,
      source: m.playlist.source,
      context: m.playlist,
      inLibrary: !m.saved,
    );
    if (m.saved && !perms.canSaveToLibrary) {
      return LibraryMutationResult.blocked(
        perms.isOwner
            ? 'You already own this playlist.'
            : 'Cannot save this playlist to your library.',
      );
    }
    if (!m.saved && !perms.canRemoveFromLibrary) {
      return LibraryMutationResult.blocked(
        perms.isOwner
            ? 'Owned playlists can only be deleted.'
            : 'Cannot remove this playlist from your library.',
      );
    }

    // Optimistic preview
    final prevInLibrary = library?.isPlaylistInLibrary(m.playlist.id) ?? false;
    if (m.saved) {
      library?.addPlaylist(m.playlist);
    } else {
      library?.removePlaylist(m.playlist.id);
    }

    try {
      if (m.saved) {
        await metadata.savePlaylist(m.playlist.id, source: m.playlist.source);
      } else {
        await metadata.unsavePlaylist(m.playlist.id, source: m.playlist.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      // Rollback
      if (prevInLibrary) {
        library?.addPlaylist(m.playlist);
      } else {
        library?.removePlaylist(m.playlist.id);
      }
      return LibraryMutationResult.fail('Failed to update playlist: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleSaveAlbum(
    MetadataManager metadata,
    SaveAlbumMutation m,
  ) async {
    final library = _libraryState;
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.album.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final prevSaved = library?.isAlbumSaved(m.album.id) ?? false;
    if (m.saved) {
      library?.addAlbum(m.album);
    } else {
      library?.removeAlbum(m.album.id);
    }

    try {
      if (m.saved) {
        await metadata.saveAlbum(m.album.id, source: m.album.source);
      } else {
        await metadata.unsaveAlbum(m.album.id, source: m.album.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      if (prevSaved) {
        library?.addAlbum(m.album);
      } else {
        library?.removeAlbum(m.album.id);
      }
      return LibraryMutationResult.fail('Failed to update album: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleFollowArtist(
    MetadataManager metadata,
    FollowArtistMutation m,
  ) async {
    final library = _libraryState;
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.artist.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final prevFollowed = library?.isArtistFollowed(m.artist.id) ?? false;
    if (m.following) {
      library?.addArtist(m.artist);
    } else {
      library?.removeArtist(m.artist.id);
    }

    try {
      if (m.following) {
        await metadata.followArtist(m.artist.id, source: m.artist.source);
      } else {
        await metadata.unfollowArtist(m.artist.id, source: m.artist.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      if (prevFollowed) {
        library?.addArtist(m.artist);
      } else {
        library?.removeArtist(m.artist.id);
      }
      return LibraryMutationResult.fail('Failed to update artist: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleSaveShow(
    MetadataManager metadata,
    SaveShowMutation m,
  ) async {
    final library = _libraryState;
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.show.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final prevSaved = library?.isShowSaved(m.show.id) ?? false;
    if (m.saved) {
      library?.addShow(m.show);
    } else {
      library?.removeShow(m.show.id);
    }

    try {
      if (m.saved) {
        await metadata.saveShow(m.show.id, source: m.show.source);
      } else {
        await metadata.unsaveShow(m.show.id, source: m.show.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      if (prevSaved) {
        library?.addShow(m.show);
      } else {
        library?.removeShow(m.show.id);
      }
      return LibraryMutationResult.fail('Failed to update show: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleSaveEpisode(
    MetadataManager metadata,
    SaveEpisodeMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.episode.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    try {
      if (m.saved) {
        await metadata.saveEpisode(m.episode.id, source: m.episode.source);
      } else {
        await metadata.unsaveEpisode(m.episode.id, source: m.episode.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update episode: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleFollowUser(
    MetadataManager metadata,
    FollowUserMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.userSocial,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    try {
      if (m.following) {
        await metadata.followUser(m.userId, source: m.source);
      } else {
        await metadata.unfollowUser(m.userId, source: m.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update follow state: $e', e);
    }
  }

  Future<LibraryMutationResult> _handlePinItem(
    MetadataManager metadata,
    PinItemMutation m,
  ) async {
    final library = _libraryState;
    final folderState = _folderState;
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.libraryWrite,
    );
    if (m.type != 'folder' && blocked != null) {
      return LibraryMutationResult.blocked(blocked);
    }

    try {
      bool ok = true;
      switch (m.type) {
        case 'playlist':
          if (library != null && m.playlist != null) {
            ok = await library.togglePlaylistPin(m.playlist!, pinned: m.pinned);
          } else {
            final uri = metadata.buildLibraryItemUri(
              type: 'playlist',
              id: m.id,
              source: m.source,
            );
            if (m.pinned) {
              await metadata.pinLibraryItem(uri: uri, source: m.source);
            } else {
              await metadata.unpinLibraryItem(uri: uri, source: m.source);
            }
          }
          break;
        case 'album':
          if (library != null && m.album != null) {
            ok = await library.toggleAlbumPin(m.album!, pinned: m.pinned);
          } else {
            final uri = metadata.buildLibraryItemUri(
              type: 'album',
              id: m.id,
              source: m.source,
            );
            if (m.pinned) {
              await metadata.pinLibraryItem(uri: uri, source: m.source);
            } else {
              await metadata.unpinLibraryItem(uri: uri, source: m.source);
            }
          }
          break;
        case 'artist':
          if (library != null && m.artist != null) {
            ok = await library.toggleArtistPin(m.artist!, pinned: m.pinned);
          } else {
            final uri = metadata.buildLibraryItemUri(
              type: 'artist',
              id: m.id,
              source: m.source,
            );
            if (m.pinned) {
              await metadata.pinLibraryItem(uri: uri, source: m.source);
            } else {
              await metadata.unpinLibraryItem(uri: uri, source: m.source);
            }
          }
          break;
        case 'show':
          final uri = metadata.buildLibraryItemUri(
            type: 'show',
            id: m.id,
            source: m.source,
          );
          if (m.pinned) {
            await metadata.pinLibraryItem(uri: uri, source: m.source);
          } else {
            await metadata.unpinLibraryItem(uri: uri, source: m.source);
          }
          break;
        case 'folder':
          if (folderState != null) {
            ok = await folderState.toggleFolderPin(
              m.id,
              pinned: m.pinned,
              metadataManager: metadata.allowWriting ? metadata : null,
            );
          }
          break;
      }
      if (!ok) {
        return LibraryMutationResult.fail('Failed to update pinned status');
      }
      metadata.permissionsCache.invalidate(
        cartridgeId: m.source,
        type: m.type,
        id: m.id,
      );
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update pinned status: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleCreatePlaylist(
    MetadataManager metadata,
    CreatePlaylistMutation m,
  ) async {
    if (m.source?.toLowerCase() == 'local') {
      final local = _localPlaylistState;
      if (local == null) {
        return LibraryMutationResult.fail('Local playlists are unavailable.');
      }
      final created = await local.createPlaylist(title: m.name);
      for (final track in m.initialTracks) {
        await local.addTrackFromSong(created.id, track);
      }
      return LibraryMutationResult.ok(m.successMessage, createdId: created.id);
    }

    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.playlistManagement,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    try {
      final createdId = await metadata.createPlaylist(
        name: m.name,
        description: m.description,
        isPublic: m.isPublic,
        source: m.source,
      );
      if (createdId.isEmpty) {
        return LibraryMutationResult.fail('Cartridge returned empty playlist ID.');
      }
      final effectiveSource = metadata.resolveSource(m.source);
      if (m.initialTracks.isNotEmpty) {
        final trackIds = m.initialTracks.map((t) => t.id).toList();
        const chunkSize = 100;
        for (var i = 0; i < trackIds.length; i += chunkSize) {
          final end = i + chunkSize > trackIds.length ? trackIds.length : i + chunkSize;
          await metadata.addTracksToPlaylist(
            createdId,
            trackIds.sublist(i, end),
            source: effectiveSource,
          );
        }
      }
      _libraryState?.addPlaylist(
        GenericPlaylist(
          id: createdId,
          source: effectiveSource,
          title: m.name,
          description: m.description ?? '',
          thumbnailUrl: '',
          author: GenericSimpleUser(
            id: metadata.userId ?? '',
            source: effectiveSource,
            displayName: metadata.userDisplayName ?? 'You',
          ),
          durationSecs: 0,
          total: m.initialTracks.length,
          isPublic: m.isPublic,
        ),
      );
      _libraryState?.markPlaylistEditable(createdId);
      await metadata.evictLibraryCache(source: effectiveSource);
      return LibraryMutationResult.ok(m.successMessage, createdId: createdId);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to create playlist: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleEditPlaylist(
    MetadataManager metadata,
    EditPlaylistMutation m,
  ) async {
    final local = _localPlaylistState;
    final library = _libraryState;

    if (m.isLocal && !m.isRemoteBacked) {
      if (m.name != null && m.name!.trim().isNotEmpty) {
        await local?.renamePlaylist(m.playlistId, m.name!.trim());
      }
      return LibraryMutationResult.ok(m.successMessage);
    }

    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.playlistManagement,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final perms = await metadata.playlistPermissions(
      m.playlistId,
      source: m.source,
    );
    if (!perms.canEditDetails) {
      return LibraryMutationResult.blocked(
        'You do not have permission to edit this playlist.',
      );
    }

    final localEntry = m.isLocal ? local?.getById(m.playlistId) : null;
    final targetId = localEntry?.linkedId ?? m.playlistId;
    final targetSource = localEntry?.linkedSource ?? m.source;

    if (m.isLocal && m.name != null && m.name!.trim().isNotEmpty) {
      await local?.renamePlaylist(m.playlistId, m.name!.trim());
    }

    try {
      if (m.name != null || m.description != null) {
        await metadata.updatePlaylistDetails(
          targetId,
          name: m.name,
          description: m.description,
          source: targetSource,
        );
      }
      if (m.isPublic != null && perms.canChangeVisibility) {
        await metadata.setPlaylistPublic(
          targetId,
          m.isPublic!,
          source: targetSource,
        );
      }
      library?.updatePlaylistMetadata(
        m.playlistId,
        title: m.name,
        description: m.description,
        isPublic: m.isPublic,
      );
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update playlist details: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleDeletePlaylist(
    MetadataManager metadata,
    DeletePlaylistMutation m,
  ) async {
    final local = _localPlaylistState;
    final library = _libraryState;
    final folderState = _folderState;

    if (m.isLocal && !m.isRemoteBacked) {
      await local?.deletePlaylist(m.playlistId);
      unawaited(folderState?.assignPlaylistToFolder(m.playlistId, null));
      return LibraryMutationResult.ok(m.successMessage);
    }

    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.playlistManagement,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final perms = await metadata.playlistPermissions(
      m.playlistId,
      source: m.source,
    );
    if (!perms.canDelete) {
      return LibraryMutationResult.blocked(
        perms.canRemoveFromLibrary
            ? 'You can only remove this playlist from your library.'
            : 'You do not have permission to delete this playlist.',
      );
    }

    final localEntry = m.isLocal ? local?.getById(m.playlistId) : null;
    final targetId = localEntry?.linkedId ?? m.playlistId;
    final targetSource = localEntry?.linkedSource ?? m.source;

    try {
      await metadata.deletePlaylist(targetId, source: targetSource);
      if (m.isLocal) {
        await local?.deletePlaylist(m.playlistId);
      }
      library?.removePlaylist(m.playlistId);
      unawaited(folderState?.assignPlaylistToFolder(m.playlistId, null));
      await metadata.evictLibraryCache(source: targetSource);
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to delete playlist: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleAddTracks(
    MetadataManager metadata,
    AddTracksToPlaylistMutation m,
  ) async {
    if (m.tracks.isEmpty) {
      return LibraryMutationResult.ok('No tracks to add');
    }
    final local = _localPlaylistState;
    final library = _libraryState;

    if (m.isLocal) {
      for (final track in m.tracks) {
        await local?.addTrackFromSong(m.playlistId, track);
      }
      return LibraryMutationResult.ok(m.successMessage);
    }

    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.playlistManagement,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    final trackIds = m.tracks.map((t) => t.id).toList();
    try {
      const chunkSize = 100;
      for (var i = 0; i < trackIds.length; i += chunkSize) {
        final end = i + chunkSize > trackIds.length ? trackIds.length : i + chunkSize;
        await metadata.addTracksToPlaylist(
          m.playlistId,
          trackIds.sublist(i, end),
          source: m.source,
        );
      }
      for (final track in m.tracks) {
        library?.addTrackIdToPlaylist(
          m.playlistId,
          track.id,
          source: m.source,
        );
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to add tracks: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleRemoveItems(
    MetadataManager metadata,
    RemovePlaylistItemsMutation m,
  ) async {
    final local = _localPlaylistState;
    final library = _libraryState;

    if (m.isLocal) {
      for (final id in m.trackIds) {
        await local?.removeTrack(m.playlistId, id);
      }
      return LibraryMutationResult.ok(m.successMessage);
    }

    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.playlistManagement,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    try {
      await metadata.removeTracksFromPlaylist(
        m.playlistId,
        m.uidsOrIds,
        source: m.source,
      );
      for (final id in m.trackIds) {
        library?.removeTrackIdFromPlaylist(m.playlistId, id);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to remove tracks: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleReorderItem(
    MetadataManager metadata,
    ReorderPlaylistItemMutation m,
  ) async {
    if (m.isLocal) {
      if (m.oldIndex != null && m.newIndex != null) {
        await _localPlaylistState?.reorderTrack(
          m.playlistId,
          m.oldIndex!,
          m.newIndex!,
        );
      }
      return LibraryMutationResult.ok(m.successMessage);
    }

    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.playlistManagement,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);

    try {
      if (m.itemUid != null && m.itemUid!.isNotEmpty && m.position != null) {
        try {
          await metadata.movePlaylistItems(
            m.playlistId,
            [m.itemUid!],
            m.position!,
            source: m.source,
          );
          return LibraryMutationResult.ok(m.successMessage);
        } catch (_) {
          // Fall back to index-based reorder if cartridge lacks movePlaylistItems.
        }
      }
      if (m.oldIndex != null && m.newIndex != null) {
        await metadata.reorderPlaylistTracks(
          m.playlistId,
          m.oldIndex!,
          m.newIndex!,
          source: m.source,
        );
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to reorder track: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleCreateFolder(
    MetadataManager metadata,
    CreateFolderMutation m,
  ) async {
    final folderState = _folderState;
    String? remoteId;
    if (metadata.canWriteTo(
      source: m.source,
      requiredCapability: MetadataCapability.folderManagement,
    )) {
      try {
        remoteId = await metadata.createFolder(
          name: m.name,
          position: m.position,
          source: m.source,
        );
      } catch (e) {
        logger.w('[LibraryWriteCoordinator] Remote createFolder failed: $e');
      }
    }
    if (folderState != null) {
      final created = await folderState.createFolder(
        title: m.name,
        idOverride: (remoteId != null && remoteId.isNotEmpty) ? remoteId : null,
      );
      return LibraryMutationResult.ok(m.successMessage, createdId: created.id);
    }
    return LibraryMutationResult.ok(m.successMessage, createdId: remoteId);
  }

  Future<LibraryMutationResult> _handleRenameFolder(
    MetadataManager metadata,
    RenameFolderMutation m,
  ) async {
    if (m.isRemote) {
      final blocked = _checkRemoteWriteGate(
        metadata,
        source: m.source,
        capability: MetadataCapability.folderManagement,
      );
      if (blocked != null) return LibraryMutationResult.blocked(blocked);
      try {
        await metadata.renameFolder(m.folderId, m.newName, source: m.source);
      } catch (e) {
        return LibraryMutationResult.fail('Failed to rename folder: $e', e);
      }
    }
    await _folderState?.renameFolder(m.folderId, m.newName);
    return LibraryMutationResult.ok(m.successMessage);
  }

  Future<LibraryMutationResult> _handleDeleteFolder(
    MetadataManager metadata,
    DeleteFolderMutation m,
  ) async {
    if (m.isRemote) {
      final blocked = _checkRemoteWriteGate(
        metadata,
        source: m.source,
        capability: MetadataCapability.folderManagement,
      );
      if (blocked != null) return LibraryMutationResult.blocked(blocked);
      try {
        await metadata.deleteFolder(m.folderId, source: m.source);
      } catch (e) {
        return LibraryMutationResult.fail('Failed to delete folder: $e', e);
      }
    }
    await _folderState?.deleteFolder(m.folderId);
    return LibraryMutationResult.ok(m.successMessage);
  }

  Future<LibraryMutationResult> _handleMovePlaylistToFolder(
    MetadataManager metadata,
    MovePlaylistToFolderMutation m,
  ) async {
    final folderState = _folderState;
    final previousFolderId = folderState?.folderIdForPlaylist(m.playlistId);
    await folderState?.movePlaylistIntoFolder(m.playlistId, m.folderId);

    if (metadata.canWriteTo(
      source: m.source,
      requiredCapability: MetadataCapability.libraryWrite,
    )) {
      try {
        if (m.folderId != null && m.folderId!.isNotEmpty) {
          await metadata.addPlaylistToFolder(
            playlistId: m.playlistId,
            folderId: m.folderId!,
            source: m.source,
          );
        } else if (m.rootlistPosition != null) {
          final uri = metadata.buildLibraryItemUri(
            type: 'playlist',
            id: m.playlistId,
            source: m.source,
          );
          await metadata.moveInRootlist(
            [uri],
            m.rootlistPosition!,
            source: m.source,
          );
        } else if (previousFolderId != null) {
          await metadata.removePlaylistFromFolder(
            playlistId: m.playlistId,
            source: m.source,
          );
        }
      } catch (e) {
        logger.w('[LibraryWriteCoordinator] Remote folder move failed: $e');
        await folderState?.movePlaylistIntoFolder(
          m.playlistId,
          previousFolderId,
        );
        return LibraryMutationResult.fail('Failed to move playlist: $e', e);
      }
    }
    return LibraryMutationResult.ok(m.successMessage);
  }

  Future<LibraryMutationResult> _handleEditUserProfile(
    MetadataManager metadata,
    EditUserProfileMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.userSocial,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);
    try {
      await metadata.editUserProfile(
        displayName: m.displayName,
        source: m.source,
      );
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update profile: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleBlockUser(
    MetadataManager metadata,
    BlockUserMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.userSocial,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);
    try {
      if (m.blocked) {
        await metadata.blockUser(m.userId, source: m.source);
      } else {
        await metadata.unblockUser(m.userId, source: m.source);
      }
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update block state: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleHideUserActivity(
    MetadataManager metadata,
    HideUserActivityMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.userSocial,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);
    try {
      await metadata.setUserActivityHidden(
        m.userId,
        m.hidden,
        source: m.source,
      );
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update activity visibility: $e', e);
    }
  }

  Future<LibraryMutationResult> _handleExcludeFromTaste(
    MetadataManager metadata,
    ExcludeFromTasteMutation m,
  ) async {
    final blocked = _checkRemoteWriteGate(
      metadata,
      source: m.source,
      capability: MetadataCapability.tasteProfile,
    );
    if (blocked != null) return LibraryMutationResult.blocked(blocked);
    try {
      await metadata.setTrackExcludedFromTaste(
        m.trackId,
        m.excluded,
        source: m.source,
      );
      return LibraryMutationResult.ok(m.successMessage);
    } catch (e) {
      return LibraryMutationResult.fail('Failed to update taste profile: $e', e);
    }
  }
}

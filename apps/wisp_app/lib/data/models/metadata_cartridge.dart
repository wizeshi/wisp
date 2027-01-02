// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/features/library/state/library_folders.dart';

abstract class MetadataCartridge extends ChangeNotifier {
  String get name => 'base';
  String get displayName => 'Base Metadata Cartridge';
  String get description => 'Base metadata cartridge. Not implemented.';
  String get logoURL => 'about:blank';
  String get iconURL => 'about:blank';
  String get cartridgeId => name.toLowerCase();

  /// Set of capabilities supported by this metadata cartridge.
  Set<MetadataCapability> get capabilities => const {MetadataCapability.search};

  /// Check whether this metadata cartridge supports a given capability.
  bool supports(MetadataCapability capability) => capabilities.contains(capability);

  /// Backwards-compatible check for library write mutations.
  bool get supportsLibraryWrite =>
      supports(MetadataCapability.libraryWrite) ||
      supports(MetadataCapability.library);

  /// Backwards-compatible check for seed-based radio generation.
  bool get supportsRadio =>
      supports(MetadataCapability.radio) ||
      supports(MetadataCapability.recommendations);

  // ---------------------------------------------------------------------------
  // Entity Permissions API (safe capability-driven defaults)
  // ---------------------------------------------------------------------------

  bool _matchesCurrentUser(String? candidateId, String? candidateDisplayName) {
    final myId = userId?.trim().toLowerCase() ?? '';
    final otherId = candidateId?.trim().toLowerCase() ?? '';
    if (myId.isNotEmpty && otherId.isNotEmpty) {
      return myId == otherId;
    }
    final myName = userDisplayName?.trim().toLowerCase() ?? '';
    final otherName = candidateDisplayName?.trim().toLowerCase() ?? '';
    if (myName.isNotEmpty && otherName.isNotEmpty) {
      return myName == otherName;
    }
    return false;
  }

  Future<PlaylistPermissions> playlistPermissions(
    String playlistId, {
    GenericPlaylist? context,
    bool inLibrary = false,
    bool isPinned = false,
  }) async {
    final isSystem = isLikedSongsPlaylistId(playlistId);
    final isOwner = !isSystem &&
        context != null &&
        _matchesCurrentUser(context.author.id, context.author.displayName);
    final isCollab = !isSystem &&
        !isOwner &&
        context != null &&
        context.collaborators.any(
          (c) => _matchesCurrentUser(c.id, c.displayName),
        );
    return PlaylistPermissions.fromState(
      isOwner: isOwner,
      isCollaborator: isCollab,
      inLibrary: inLibrary || isOwner,
      isPinned: context?.isPinned ?? isPinned,
      isPublic: context?.isPublic,
      isSystem: isSystem,
      isLocal: false,
      isRemoteBacked: true,
      canManagePlaylists: supports(MetadataCapability.playlistManagement),
      canWriteLibrary: supportsLibraryWrite,
      isAuthenticated: isAuthenticated,
      canShare: true,
    );
  }

  Future<AlbumPermissions> albumPermissions(
    String albumId, {
    GenericAlbum? context,
    bool inLibrary = false,
    bool isPinned = false,
  }) async {
    final canWrite = isAuthenticated && supportsLibraryWrite;
    return AlbumPermissions(
      inLibrary: inLibrary,
      isPinned: context?.isPinned ?? isPinned,
      canSaveToLibrary: canWrite && !inLibrary,
      canRemoveFromLibrary: canWrite && inLibrary,
      canPin: canWrite && inLibrary,
      canAddToPlaylist: true,
      canShare: true,
    );
  }

  Future<ArtistPermissions> artistPermissions(
    String artistId, {
    GenericSimpleArtist? context,
    bool isFollowing = false,
    bool isPinned = false,
    bool isBlocked = false,
  }) async {
    final canWrite = isAuthenticated && supportsLibraryWrite;
    return ArtistPermissions(
      isFollowing: isFollowing,
      isPinned: context?.isPinned ?? isPinned,
      isBlocked: isBlocked,
      canFollow: canWrite && !isFollowing,
      canUnfollow: canWrite && isFollowing,
      canPin: canWrite && isFollowing,
      canBlock: true,
      canRadio: supportsRadio,
      canShare: true,
    );
  }

  Future<UserPermissions> userPermissions(
    String userId, {
    GenericUser? context,
    bool isFollowing = false,
    bool isBlocked = false,
    bool? isActivityHidden,
  }) async {
    final isSelf = _matchesCurrentUser(userId, context?.displayName);
    final canSocial = isAuthenticated && supports(MetadataCapability.userSocial);
    return UserPermissions(
      isSelf: isSelf,
      isFollowing: isFollowing,
      isBlocked: isBlocked,
      isActivityHidden: isActivityHidden,
      canEditProfile: canSocial && isSelf,
      canFollow: canSocial && !isSelf && !isFollowing,
      canUnfollow: canSocial && !isSelf && isFollowing,
      canBlock: canSocial && !isSelf,
      canHideActivity: canSocial && !isSelf,
      canShare: true,
    );
  }

  Future<TrackPermissions> trackPermissions(
    String trackId, {
    GenericSong? context,
    String? playlistId,
    bool? isExcludedFromTaste,
    bool canRemoveFromPlaylist = false,
    bool canReorderInPlaylist = false,
  }) async {
    final isNarration = context?.isNarration ?? false;
    final isLocal = context?.source.toLowerCase() == 'local';
    final liked = !isNarration && isTrackLiked(trackId);
    final canWrite = isAuthenticated && supportsLibraryWrite && !isNarration && !isLocal;
    return TrackPermissions(
      isLiked: liked,
      isExcludedFromTaste: isExcludedFromTaste ?? false,
      isLocal: isLocal,
      isNarration: isNarration,
      canLike: canWrite && !liked,
      canUnlike: canWrite && liked,
      canAddToPlaylist: !isNarration,
      canRemoveFromPlaylist: canRemoveFromPlaylist,
      canReorderInPlaylist: canReorderInPlaylist,
      canExcludeFromTaste:
          isAuthenticated && supports(MetadataCapability.tasteProfile) && !isNarration && !isLocal,
      canViewCredits:
          supports(MetadataCapability.trackCredits) && !isNarration && !isLocal,
      canRadio: supportsRadio && !isNarration && !isLocal,
      canShare: !isNarration && !isLocal,
    );
  }

  Future<ShowPermissions> showPermissions(
    String showId, {
    GenericShow? context,
    bool inLibrary = false,
    bool isPinned = false,
  }) async {
    final canWrite =
        isAuthenticated && supports(MetadataCapability.podcasts) && supportsLibraryWrite;
    return ShowPermissions(
      inLibrary: inLibrary,
      isPinned: context?.isPinned ?? isPinned,
      canSaveToLibrary: canWrite && !inLibrary,
      canRemoveFromLibrary: canWrite && inLibrary,
      canPin: canWrite && inLibrary,
      canShare: true,
    );
  }

  Future<EpisodePermissions> episodePermissions(
    String episodeId, {
    GenericEpisode? context,
    bool inLibrary = false,
    bool isFinished = false,
  }) async {
    final videoOnly = context?.isVideoOnly ?? false;
    final canWrite =
        isAuthenticated && supports(MetadataCapability.podcasts) && supportsLibraryWrite;
    return EpisodePermissions(
      inLibrary: inLibrary,
      isFinished: context?.finished ?? isFinished,
      isVideoOnly: videoOnly,
      canSaveToLibrary: canWrite && !inLibrary,
      canRemoveFromLibrary: canWrite && inLibrary,
      canPlay: !videoOnly,
      canMarkPlayed: true,
      canAddToPlaylist: !videoOnly,
      canShare: true,
    );
  }

  Future<FolderPermissions> folderPermissions(
    String folderId, {
    bool isRemote = false,
    bool isPinned = false,
  }) async {
    final canRemote = isRemote
        ? (isAuthenticated && supports(MetadataCapability.folderManagement))
        : true;
    return FolderPermissions(
      isRemote: isRemote,
      isPinned: isPinned,
      canRename: canRemote,
      canDelete: canRemote,
      canPin: isRemote ? (isAuthenticated && supportsLibraryWrite) : true,
      canChangeThumbnail: true,
      canMoveItems: canRemote,
    );
  }

  /// Batch list of playlist IDs the viewer can add/remove tracks in.
  Future<Set<String>> getEditablePlaylistIds() async => const {};

  // State
  final _isAuthenticated = false;
  final _isLoading = false;
  String? _errorMessage;
  String? _userDisplayName;
  String? _userId;

  // Getters
  bool get isAuthenticated => _isAuthenticated;
  bool get isLoading => _isLoading;
  bool get supportsAuth => false;
  String? get errorMessage => _errorMessage;
  String? get userDisplayName => _userDisplayName;
  String? get userId => _userId;

  int? get likedTracksTotalCount => null;
  bool get hasLoadedLikedTracks => false;

  bool isTrackLiked(String trackId) => false;

  Future<void> ensureLikedTracksLoaded() async {}

  void setLikedTracksFromItems(List<PlaylistItem> items, {bool replace = true}) {}

  Future<void> toggleTrackLike(GenericSong track) async {}

  Future<void> likeTrack(GenericSong track) async {}

  Future<void> unlikeTrack(GenericSong track) async {}

  MetadataCartridge();

  /// Clear error message
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  /// Start OAuth login flow
  Future<void> login(BuildContext context) async {}

  /// Logout and clear token
  Future<void> logout() async {}

  /// Get shareable URL for an entity (track, album, artist, playlist)
  Future<String?> getShareUrl({
    required String type,
    required String id,
  }) async => null;

  /// Get track information by ID
  Future<GenericSong> getTrackInfo(
    String trackId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => throw UnimplementedError('getTrackInfo not supported by $name');

  Future<GenericSong?> getCachedTrackInfo(String trackId) async => null;

  /// Batch fetch track information preserving input order.
  /// Automatically chunks into 50-track batches and falls back to concurrent [getTrackInfo] calls.
  Future<List<GenericSong>> getTracks(
    List<String> trackIds, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (trackIds.isEmpty) return const [];
    final results = <GenericSong>[];
    const chunkSize = 50;
    for (var i = 0; i < trackIds.length; i += chunkSize) {
      final chunk = trackIds.sublist(
        i,
        i + chunkSize > trackIds.length ? trackIds.length : i + chunkSize,
      );
      final futures = chunk.map((id) => getTrackInfo(id, policy: policy));
      final chunkResults = await Future.wait(
        futures.map((f) => f.then<GenericSong?>((s) => s).catchError((_) => null)),
      );
      for (final song in chunkResults) {
        if (song != null) {
          results.add(song);
        }
      }
    }
    return results;
  }

  /// Batch check which track IDs are liked/saved.
  Future<Map<String, bool>> checkTracksLiked(List<String> trackIds) async {
    final map = <String, bool>{};
    for (final id in trackIds) {
      map[id] = isTrackLiked(id);
    }
    return map;
  }

  /// Get album information with pagination support
  Future<GenericAlbum> getAlbumInfo(
    String albumId, {
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => throw UnimplementedError('getAlbumInfo not supported by $name');

  Future<GenericAlbum?> getCachedAlbumInfo(
    String albumId, {
    int offset = 0,
    int limit = 50,
  }) async => null;

  /// Get playlist information with pagination support
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => throw UnimplementedError('getPlaylistInfo not supported by $name');

  Future<GenericPlaylist?> getCachedPlaylistInfo(
    String playlistId, {
    int offset = 0,
    int limit = 50,
  }) async => null;

  /// Get full artist information (top tracks + albums)
  Future<GenericArtist> getArtistInfo(
    String artistId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => throw UnimplementedError('getArtistInfo not supported by $name');

  Future<GenericArtist?> getCachedArtistInfo(String artistId) async => null;

  /// Fetch additional tracks for an album (for pagination)
  Future<List<GenericSong>> getMoreAlbumTracks(
    String albumId, {
    required int offset,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  /// Fetch additional tracks for a playlist (for pagination)
  Future<List<PlaylistItem>> getMorePlaylistTracks(
    String playlistId, {
    required int offset,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  /// Get user's saved playlists
  Future<List<GenericPlaylist>> getUserPlaylists({
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  /// Get user's saved tracks (liked songs)
  Future<List<PlaylistItem>> getUserSavedTracks({
    int limit = 50,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  Future<List<PlaylistItem>> getUserSavedTracksAll({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  Future<List<PlaylistItem>?> getCachedSavedTracksAll() async => null;

  Future<void> refreshSavedTracksAll() async {}

  Future<String> createPlaylist({
    required String name,
    String? description,
    bool isPublic = false,
  }) async => throw UnsupportedError('createPlaylist not supported by $name');

  Future<void> renamePlaylist(String playlistId, String name) async {}

  Future<void> updatePlaylistDetails(
    String playlistId, {
    String? name,
    String? description,
    bool? isPublic,
  }) async {
    if (name != null) {
      await renamePlaylist(playlistId, name);
    }
  }

  Future<void> deletePlaylist(String playlistId) async {}

  Future<void> addTracksToPlaylist(String playlistId, List<String> trackIds) async {}

  Future<void> removeTracksFromPlaylist(String playlistId, List<String> trackIds) async {}

  Future<void> reorderPlaylistTracks(String playlistId, int oldIndex, int newIndex) async {}

  /// Moves playlist item(s) identified by row UID to [position].
  Future<void> movePlaylistItems(
    String playlistId,
    List<String> uids,
    PlaylistMovePosition position,
  ) async {
    throw UnsupportedError('movePlaylistItems not supported by $displayName');
  }

  /// Saves (follows/adds) a playlist owned by another user to the viewer's library.
  Future<void> savePlaylist(String playlistId) async {
    throw UnsupportedError('savePlaylist not supported by $displayName');
  }

  /// Removes (unfollows) a non-owned playlist from the viewer's library.
  Future<void> unsavePlaylist(String playlistId) async {
    throw UnsupportedError('unsavePlaylist not supported by $displayName');
  }

  /// Updates playlist public/private visibility.
  Future<void> setPlaylistPublic(String playlistId, bool isPublic) async {
    await updatePlaylistDetails(playlistId, isPublic: isPublic);
  }

  /// Get user's saved albums
  Future<List<GenericAlbum>> getUserAlbums({
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  /// Get user's followed artists
  Future<List<GenericSimpleArtist>> getUserFollowedArtists({
    int limit = 20,
    String? after,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  /// Combined user library containing playlists, albums, and followed artists.
  /// Falls back to aggregating individual library collections.
  Future<GenericLibrary> getUserLibrary({
    LibrarySortMode sortMode = LibrarySortMode.recent,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final playlists = await getUserPlaylists(policy: policy);
    final albums = await getUserAlbums(policy: policy);
    final artists = await getUserFollowedArtists(policy: policy);
    return GenericLibrary(
      saved_albums: albums,
      saved_playlists: playlists,
      saved_artists: artists
          .map(
            (a) => GenericArtist(
              id: a.id,
              source: a.source,
              name: a.name,
              thumbnailUrl: a.thumbnailUrl,
              followers: 0,
              topSongs: const [],
              albums: const [],
            ),
          )
          .toList(),
    );
  }

  Future<GenericLibrary?> fetchUserLibrarySorted({
    required LibrarySortMode sortMode,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async => getUserLibrary(sortMode: sortMode, policy: policy);

  /// Get current user's profile
  Future<void> fetchUserProfile() async {}

  /// Search track specifically by International Standard Recording Code (ISRC)
  Future<GenericSong?> searchByIsrc(
    String isrc, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanIsrc = isrc.trim();
    if (cleanIsrc.isEmpty) return null;
    try {
      final results = await search('isrc:$cleanIsrc', limit: 1, policy: policy);
      if (results.tracks.isNotEmpty) {
        return results.tracks.first;
      }
    } catch (_) {}
    return null;
  }

  static final RegExp _bracketsRegex = RegExp(r'[\(\[\{].*?[\)\]\}]');

  /// Match or find equivalent track on this cartridge using ISRC, title, artist, and duration
  Future<GenericSong?> matchTrack({
    required String title,
    required String artist,
    String? album,
    Duration? duration,
    String? isrc,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (isrc != null && isrc.trim().isNotEmpty) {
      final matchedByIsrc = await searchByIsrc(isrc, policy: policy);
      if (matchedByIsrc != null) return matchedByIsrc;
    }

    try {
      final cleanTitle = title.replaceAll(_bracketsRegex, '').trim();
      final query = '$cleanTitle $artist';
      final results = await search(query, limit: 10, policy: policy);
      if (results.tracks.isEmpty) return null;

      GenericSong? bestMatch;
      int bestScore = -1;
      final targetTitle = title.toLowerCase();
      final targetArtist = artist.toLowerCase();

      for (final candidate in results.tracks) {
        var score = 0;
        final cTitle = candidate.title.toLowerCase();
        final cArtist = candidate.artists.map((a) => a.name).join(', ').toLowerCase();

        if (cTitle == targetTitle) {
          score += 50;
        } else if (cTitle.contains(cleanTitle.toLowerCase())) {
          score += 30;
        }

        if (cArtist == targetArtist) {
          score += 40;
        } else if (cArtist.contains(targetArtist) || targetArtist.contains(cArtist)) {
          score += 20;
        }

        if (duration != null) {
          final diff = (duration.inSeconds - candidate.durationSecs).abs();
          if (diff <= 3) {
            score += 20;
          } else if (diff <= 7) {
            score += 10;
          }
        }

        if (score > bestScore) {
          bestScore = score;
          bestMatch = candidate;
        }
      }

      if (bestScore >= 40) {
        return bestMatch;
      }
    } catch (_) {}
    return null;
  }

  /// Search for tracks, artists, albums, and playlists
  Future<SearchResults> search(
    String query, {
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  });

  /// Optional features with default graceful fallbacks
  Future<String?> getCanvasUrl(String trackId) async => null;

  Future<List<PlaylistItem>?> getSimilarTracks(String trackId) async => null;

  /// Returns DJ availability and capabilities if this cartridge supports [MetadataCapability.dj].
  Future<DJCapabilities?> getDJCapabilities() async => null;

  /// Starts a new DJ session for this cartridge.
  Future<DJSessionPage> startDJSession({
    String? prompt,
    String? language,
    String? market,
  }) async =>
      throw UnsupportedError('DJ not supported by $displayName');

  /// Fetches the next segment/page of an active DJ session.
  Future<DJSessionPage> nextDJSegment({
    required String sessionId,
    required Map<String, dynamic> cursor,
    DJSegmentReason reason = DJSegmentReason.continueSession,
    String? prompt,
    String? language,
    String? market,
  }) async =>
      throw UnsupportedError('DJ not supported by $displayName');

  Future<GenericHome?> getUserHome({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => null;

  Future<List<PlaylistItem>> getRecommended(
    String playlistId,
    List<String> skippedTrackIDs, {
    int numResults = 20,
  }) async => const [];

  Future<void> saveAlbum(String albumId) async {}

  Future<void> unsaveAlbum(String albumId) async {}

  Future<void> followArtist(String artistId) async {}

  Future<void> unfollowArtist(String artistId) async {}

  Future<GenericShowPage> getShowInfo(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async =>
      throw UnsupportedError('getShowInfo not supported by $displayName');

  Future<List<GenericEpisode>> getShowEpisodes(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
  }) async => const [];

  Future<GenericEpisode> getEpisodeInfo(
    String episodeId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async =>
      throw UnsupportedError('getEpisodeInfo not supported by $displayName');

  Future<EpisodeTranscript?> getEpisodeTranscript(
    String transcriptUrl,
  ) async => null;

  Future<void> saveShow(String showId) async {}

  Future<void> unsaveShow(String showId) async {}

  Future<void> saveEpisode(String episodeId) async {}

  Future<void> unsaveEpisode(String episodeId) async {}

  Future<Map<String, bool>> checkEntitiesSaved(List<String> uris) async =>
      const {};

  bool get supportsUserFollow => supports(MetadataCapability.userSocial);

  Future<void> followUser(String userId) {
    throw UnsupportedError('User following is not supported by $displayName');
  }

  Future<void> unfollowUser(String userId) {
    throw UnsupportedError('User following is not supported by $displayName');
  }

  Future<void> editUserProfile({String? displayName}) {
    throw UnsupportedError('editUserProfile not supported by ${this.displayName}');
  }

  Future<void> blockUser(String userId) {
    throw UnsupportedError('blockUser not supported by $displayName');
  }

  Future<void> unblockUser(String userId) {
    throw UnsupportedError('unblockUser not supported by $displayName');
  }

  Future<void> setUserActivityHidden(String userId, bool hidden) {
    throw UnsupportedError('setUserActivityHidden not supported by $displayName');
  }

  Future<String> createFolder({
    required String name,
    RootlistPosition position = const RootlistPosition.top(),
  }) {
    throw UnsupportedError('createFolder not supported by $displayName');
  }

  Future<void> renameFolder(String folderId, String newName) {
    throw UnsupportedError('renameFolder not supported by $displayName');
  }

  Future<void> deleteFolder(String folderId) {
    throw UnsupportedError('deleteFolder not supported by $displayName');
  }

  Future<void> moveInRootlist(
    List<String> uris,
    RootlistPosition position,
  ) {
    throw UnsupportedError('moveInRootlist not supported by $displayName');
  }

  Future<Set<String>> getIgnoredTrackIds() async => const {};

  Future<void> setTrackExcludedFromTaste(String trackId, bool excluded) {
    throw UnsupportedError('setTrackExcludedFromTaste not supported by $displayName');
  }

  Future<TrackCredits?> getTrackCredits(String trackId) async => null;

  Future<String?> getRadioPlaylistId({
    required String type,
    required String id,
  }) async => null;

  Future<List<FriendActivityItem>> getFriendsActivity() async => const [];

  Future<List<WhatsNewItem>> getWhatsNewFeed({int limit = 20}) async => const [];

  Future<void> markWhatsNewSeen({List<String>? itemIds}) async {}

  Future<List<RecentSearchItem>> getRecentSearches({int limit = 20}) async => const [];

  Future<void> saveRecentSearch(RecentSearchItem item) async {}

  Future<void> removeRecentSearch(RecentSearchItem item) async {}

  Future<List<RecentSearchItem>> getSearchSuggestions(String query) async => const [];

  Future<void> addPlaylistToFolder({
    required String playlistId,
    required String folderId,
  }) async {}

  Future<void> removePlaylistFromFolder({required String playlistId}) async {}

  Future<void> pinLibraryItem(String uri) async {}

  Future<void> unpinLibraryItem(String uri) async {}

  Future<GenericUser?> getUserProfile(
    String userId, {
    int playlistLimit = 10,
    int artistLimit = 10,
    int episodeLimit = 10,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => null;

  Future<List<GenericSimpleUser>> getUserFollowers(
    String userId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  Future<List<GenericSimpleUser>> getUserFollowing(
    String userId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => const [];

  Future<List<String>> getTrackGenres(String trackId) async => const [];

  Future<String?> getTrackIsrc(String trackId) async => null;

  Map<String, dynamic> dumpJson() => {
    'name': name,
    'displayName': displayName,
    'cartridgeId': cartridgeId,
  };
}

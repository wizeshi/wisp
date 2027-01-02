// Copyright © 2026 wizeshi

/// Shared playlist/album detail view
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/shared/widgets/menus/playlist_picker_dialog.dart';
import 'package:wisp/shared/widgets/menus/adaptive_context_menu.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/menus/inspect_dialog.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/cache/metadata_diff.dart';
import 'package:wisp/data/cache/metadata_revalidator.dart';
import 'package:wisp/data/cache/playlist_cover_store.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

import 'desktop/spotify.dart';
import 'desktop/apple_music.dart';
import 'desktop/original.dart';
import 'mobile/spotify.dart';
import 'mobile/apple_music.dart';
import 'mobile/original.dart';

enum SharedListType { playlist, album }

enum ListSortMethod { position, title, author, album, addedAt, duration, source }

String formatListTrackCount(int count, [AppLocalizations? l10n]) =>
    l10n != null
        ? l10n.commonSongCount(count)
        : '$count ${count == 1 ? 'song' : 'songs'}';

String formatListTotalDuration(int seconds, [AppLocalizations? l10n]) {
  if (l10n != null) {
    return formatLocalizedHumanDuration(seconds, l10n);
  }
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  if (hours > 0) {
    return '$hours hr $minutes min';
  }
  return '$minutes min';
}

typedef _ListItem = Object;

class SharedListDetailView extends StatefulWidget {
  final String id;
  final SharedListType type;
  final String? source;
  final String? initialTitle;
  final String? initialThumbnailUrl;
  @visibleForTesting
  final bool? isDesktopOverride;

  const SharedListDetailView({
    super.key,
    required this.id,
    required this.type,
    this.source,
    this.initialTitle,
    this.initialThumbnailUrl,
    this.isDesktopOverride,
  });

  @override
  State<SharedListDetailView> createState() => _SharedListDetailViewState();
}

class _SharedListDetailViewState extends State<SharedListDetailView> {
  bool get _isDesktop => widget.isDesktopOverride ?? isDesktopPlatform;
  bool _isLoading = true;
  bool _isRefreshing = false;
  MetadataRevalidatorToken _revalidationToken = MetadataRevalidatorToken();
  GenericPlaylist? _playlist;
  GenericAlbum? _album;
  PlaylistPermissions? _playlistPermissions;
  AlbumPermissions? _albumPermissions;
  bool _onlyLikedFilter = false;
  final Set<int> _selectedSourceIndices = {};
  int? _lastSelectedVisualIndex;
  List<int> _sortedIndices = [];
  ListSortMethod _sortMethod = ListSortMethod.position;
  bool _ascending = true;
  final ScrollController _desktopScrollController = ScrollController();
  final ScrollController _mobileScrollController = ScrollController();
  VoidCallback? _likedTracksListener;
  VoidCallback? _libraryListener;
  VoidCallback? _localPlaylistListener;
  late final MetadataManager _metadataManager;
  late final LocalPlaylistState _localPlaylists;
  late final LibraryState _libraryState;
  bool _pendingShuffle = false;
  global_audio_player.RepeatMode _pendingRepeatMode =
      global_audio_player.RepeatMode.off;
  String _searchQuery = '';
  List<PlaylistItem> _recommendedSongs = [];
  List<GenericSong> _cachedRecSongs = const [];
  List<_ListItem> _cachedItems = const [];
  List<GenericSong> _cachedSongsList = const [];
  List<DateTime?> _cachedDatesAdded = const [];
  int _cachedTotalDurationSecs = 0;
  final List<String> _skippedRecommendationTrackIDs = [];
  final Set<String> _addedRecommendationTrackIDs = {};
  final Set<String> _addingRecommendationTrackIDs = {};
  bool _isLoadingRecommendations = false;
  bool _restoredScrollOffset = false;

  void _syncPendingPlaybackModes() {
    final player = context.read<global_audio_player.WispAudioHandler>();
    _pendingShuffle = player.shuffleEnabled;
    _pendingRepeatMode = player.repeatMode;
  }

  @override
  void initState() {
    super.initState();
    _metadataManager = context.read<MetadataManager>();
    _localPlaylists = context.read<LocalPlaylistState>();
    _libraryState = context.read<LibraryState>();
    _syncPendingPlaybackModes();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    unawaited(_metadataManager.ensureLikedTracksLoaded());
    _attachListListeners();
    _loadListDetails();
  }

  void _detachListListeners() {
    if (_likedTracksListener != null) {
      _metadataManager.removeListener(_likedTracksListener!);
      _likedTracksListener = null;
    }
    if (_libraryListener != null) {
      _libraryState.removeListener(_libraryListener!);
      _libraryListener = null;
    }
    if (_localPlaylistListener != null) {
      _localPlaylists.removeListener(_localPlaylistListener!);
      _localPlaylistListener = null;
    }
  }

  void _attachListListeners() {
    _detachListListeners();
    if (widget.type != SharedListType.playlist) return;

    if (isLikedSongsPlaylistId(widget.id)) {
      _likedTracksListener = () {
        if (!mounted) return;
        final nextCount = _metadataManager.likedTracksTotalCount;
        final nextLoaded = _metadataManager.hasLoadedLikedTracks;
        if (nextCount == _lastLikedCount &&
            nextLoaded == _lastLikedLoaded &&
            _cachedItems.isNotEmpty) {
          return;
        }
        _lastLikedCount = nextCount;
        _lastLikedLoaded = nextLoaded;
        setState(_rebuildIndices);
      };
      _metadataManager.addListener(_likedTracksListener!);
      return;
    }

    _libraryListener = () {
      if (!mounted) return;
      GenericPlaylist? found;
      for (final p in _libraryState.playlists) {
        if (p.id == widget.id) {
          found = p;
          break;
        }
      }
      final updated = found;
      if (updated != null) {
        final updatedSongs = updated.songs;
        final hasIncomingTracks =
            updatedSongs != null && updatedSongs.isNotEmpty;
        final currentSongs = _playlist?.songs;

        if (hasIncomingTracks) {
          if (_playlist == null ||
              MetadataDiff.hasPlaylistItemListChanged(
                currentSongs,
                updatedSongs,
              )) {
            setState(() {
              _playlist = (_playlist ?? updated).copyWith(
                title: updated.title,
                description: updated.description,
                thumbnailUrl: updated.thumbnailUrl,
                isPinned: updated.isPinned,
                songs: updatedSongs,
                total: updated.total ?? updatedSongs.length,
                durationSecs: updatedSongs.fold<int>(
                  0,
                  (acc, s) => acc + s.durationSecs,
                ),
              );
              _rebuildIndices();
            });
          }
        } else if (_playlist != null) {
          // Metadata-only update from library (e.g. pinned state, title)
          // Preserve currently loaded tracks!
          if (_playlist!.title != updated.title ||
              _playlist!.description != updated.description ||
              _playlist!.thumbnailUrl != updated.thumbnailUrl ||
              _playlist!.isPinned != updated.isPinned) {
            setState(() {
              _playlist = _playlist!.copyWith(
                title: updated.title,
                description: updated.description,
                thumbnailUrl: updated.thumbnailUrl,
                isPinned: updated.isPinned,
              );
            });
          }
        }
      }
    };
    _libraryState.addListener(_libraryListener!);

    _localPlaylistListener = () {
      if (!mounted) return;
      final updated = _localPlaylists.getGenericPlaylist(widget.id);
      if (updated != null) {
        if (_playlist == null ||
            MetadataDiff.hasPlaylistItemListChanged(
              _playlist?.songs,
              updated.songs,
            )) {
          setState(() {
            _playlist = updated;
            _rebuildIndices();
          });
        }
      }
    };
    _localPlaylists.addListener(_localPlaylistListener!);
  }

  void _evictNonLibraryCacheFor(String id, SharedListType type, String? source) {
    if (type == SharedListType.playlist) {
      if (!isLikedSongsPlaylistId(id) &&
          !_localPlaylists.isLocalPlaylistId(id)) {
        _libraryState.pruneUnusedPlaylists();
      }
    } else {
      if (!_libraryState.isAlbumSaved(id)) {
        final effectiveSource = source ?? _album?.source;
        MetadataCacheStore.instance.evictL1Entity(
          cartridge: effectiveSource,
          type: 'album',
          id: id,
        );
        MetadataCacheStore.instance.evictL1Entity(
          cartridge: effectiveSource,
          type: 'full_album',
          id: id,
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant SharedListDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.type != widget.type ||
        oldWidget.source != widget.source) {
      _revalidationToken.cancel();
      _revalidationToken = MetadataRevalidatorToken();
      _evictNonLibraryCacheFor(oldWidget.id, oldWidget.type, oldWidget.source);
      _attachListListeners();
      _clearRecommendationsState();
      setState(() {
        _isLoading = true;
        _isRefreshing = false;
        _playlist = null;
        _album = null;
        _playlistPermissions = null;
        _albumPermissions = null;
        _sortedIndices = [];
        _cachedItems = const [];
        _cachedSongsList = const [];
        _cachedDatesAdded = const [];
        _cachedTotalDurationSecs = 0;
        _searchQuery = '';
        _selectedSourceIndices.clear();
        _lastSelectedVisualIndex = null;
        _restoredScrollOffset = false;
        _syncPendingPlaybackModes();
      });
      _loadListDetails();
    }
  }

  Future<void> _toggleSaveAlbum(bool isSaved) async {
    final album = _album;
    if (album == null) return;
    final metadataManager = context.read<MetadataManager>();
    if (!metadataManager.isAuthenticated) {
      if (mounted) {
        context.showWarningAlert(context.l10n.menuCartridgeNotConnected);
      }
      return;
    }

    try {
      if (isSaved) {
        await metadataManager.unsaveAlbum(album.id, source: album.source);
        if (mounted) context.read<LibraryState>().removeAlbum(album.id);
      } else {
        await metadataManager.saveAlbum(album.id, source: album.source);
        if (mounted) context.read<LibraryState>().addAlbum(album);
      }
      if (mounted) {
        context.showSuccessAlert(
          isSaved
              ? context.l10n.menuAlbumRemovedFromLibrary
              : context.l10n.menuAlbumSaved,
        );
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert(context.l10n.menuFailedUpdateAlbum('$e'));
      }
    }
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        _selectedSourceIndices.isNotEmpty) {
      setState(() {
        _selectedSourceIndices.clear();
        _lastSelectedVisualIndex = null;
      });
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _searchDebounceTimer?.cancel();
    _revalidationToken.cancel();
    final scrollOffset = _isDesktop
        ? (_desktopScrollController.hasClients ? _desktopScrollController.offset : null)
        : (_mobileScrollController.hasClients ? _mobileScrollController.offset : null);
    if (scrollOffset != null) {
      NavigationHistory.instance.saveScrollOffset(
        'list_${widget.type}_${widget.id}',
        scrollOffset,
      );
    }
    _evictNonLibraryCacheFor(widget.id, widget.type, widget.source);
    _detachListListeners();
    _desktopScrollController.dispose();
    _mobileScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadListDetails() async {
    final localPlaylists = _localPlaylists;
    final isLocal = widget.type == SharedListType.playlist &&
        !isLikedSongsPlaylistId(widget.id) &&
        localPlaylists.isLocalPlaylistId(widget.id);

    final metadataManager = _metadataManager;
    if (!isLocal && !metadataManager.hasEnabledCartridges) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
      return;
    }

    if (widget.type == SharedListType.playlist) {
      if (!isLikedSongsPlaylistId(widget.id) &&
          localPlaylists.isLocalPlaylistId(widget.id)) {
        final localPlaylist = localPlaylists.getGenericPlaylist(widget.id);
        if (localPlaylist != null) {
          _playlist = localPlaylist;
          _rebuildIndices();
          setState(() => _isLoading = false);
        }

        final localEntry = localPlaylists.getById(widget.id);
        if (localEntry?.isLinked == true && localEntry?.linkedId != null) {
          try {
            final cartridgePlaylist =
                await metadataManager.fetchFullPlaylistWithTracks(
              localEntry!.linkedId!,
              source: localEntry.linkedSource,
            );
            await localPlaylists.syncFromCartridge(
              id: widget.id,
              cartridgeTracks: cartridgePlaylist.songs ?? const [],
            );
            if (mounted) {
              final updated = localPlaylists.getGenericPlaylist(widget.id);
              if (updated != null) {
                _playlist = updated;
                _rebuildIndices();
                setState(() => _isLoading = false);
              }
            }
          } catch (e) {
            logger.w('[ListDetailView] Failed to sync linked playlist: $e');
          }
        }
        return;
      }

      if (isLikedSongsPlaylistId(widget.id)) {
        await MetadataRevalidator.revalidate<List<PlaylistItem>>(
          token: _revalidationToken,
          loadCache: () => metadataManager.getCachedLikedSongs(),
          fetchRemote: () => metadataManager.fetchLikedSongs(),
          hasChanged: (curr, fresh) =>
              MetadataDiff.hasPlaylistItemListChanged(curr, fresh),
          onData: (items, {required fromCache}) {
            if (!mounted) return;
            metadataManager.setLikedTracksFromItems(items);
            _playlist = _buildLikedSongsPlaylist(
              items,
              metadataManager.userDisplayName,
            );
            _rebuildIndices();
            setState(() => _isLoading = false);
          },
          onRefreshing: (refreshing) {
            if (mounted && _isRefreshing != refreshing) {
              setState(() => _isRefreshing = refreshing);
            }
          },
          onError: (e) {
            if (mounted && _playlist == null) {
              context.showErrorAlert(context.l10n.listFailedLoadLikedSongs('$e'));
            }
          },
        );
        if (mounted && !_revalidationToken.isCancelled) {
          unawaited(_loadRecommendationsIfEligible(forceRefresh: true));
        }
        return;
      }

      // Standard remote playlist
      await MetadataRevalidator.revalidate<GenericPlaylist>(
        token: _revalidationToken,
        loadCache: () => metadataManager.getCachedFullPlaylist(
          widget.id,
          source: widget.source,
        ),
        fetchRemote: () => metadataManager.fetchFullPlaylistWithTracks(
          widget.id,
          source: widget.source,
        ),
        hasChanged: (curr, fresh) =>
            MetadataDiff.hasPlaylistChanged(curr, fresh),
        onData: (playlist, {required fromCache}) {
          if (!mounted) return;
          _playlist = playlist;
          _rebuildIndices();
          setState(() => _isLoading = false);
        },
        onRefreshing: (refreshing) {
          if (mounted && _isRefreshing != refreshing) {
            setState(() => _isRefreshing = refreshing);
          }
        },
        onError: (e) {
          if (mounted && _playlist == null) {
            context.showErrorAlert(context.l10n.listFailedLoadPlaylist('$e'));
          }
        },
      );
      if (mounted && !_revalidationToken.isCancelled) {
        unawaited(_loadRecommendationsIfEligible(forceRefresh: true));
      }
    } else {
      // Album
      await MetadataRevalidator.revalidate<GenericAlbum>(
        token: _revalidationToken,
        loadCache: () => metadataManager.getCachedFullAlbum(
          widget.id,
          source: widget.source,
        ),
        fetchRemote: () => metadataManager.fetchFullAlbumWithTracks(
          widget.id,
          source: widget.source,
        ),
        hasChanged: (curr, fresh) => MetadataDiff.hasAlbumChanged(curr, fresh),
        onData: (album, {required fromCache}) {
          if (!mounted) return;
          _album = album;
          _rebuildIndices();
          setState(() => _isLoading = false);
        },
        onRefreshing: (refreshing) {
          if (mounted && _isRefreshing != refreshing) {
            setState(() => _isRefreshing = refreshing);
          }
        },
        onError: (e) {
          if (mounted && _album == null) {
            context.showErrorAlert(context.l10n.listFailedLoadAlbum('$e'));
          }
        },
      );
    }
  }

  void _safeSetState(VoidCallback fn) {
    if (mounted) {
      setState(fn);
    }
  }

  void _toggleCurrentTrackPlayback(
    global_audio_player.WispAudioHandler player,
  ) {
    final coordinator = context.read<PlaybackCoordinator>();
    if (player.isPlaying) {
      unawaited(coordinator.pause());
      return;
    }

    if (player.isLoading || player.isBuffering) {
      return;
    }

    unawaited(coordinator.play());
  }

  GenericPlaylist _buildLikedSongsPlaylist(
    List<PlaylistItem> items,
    String? displayName,
  ) {
    final durationSecs = items.fold<int>(
      0,
      (sum, item) => sum + item.durationSecs,
    );
    final activeSource =
        _metadataManager.activeCatalogCartridge?.cartridgeId ?? '';
    return GenericPlaylist(
      id: likedSongsPlaylistId,
      source: activeSource,
      title: likedSongsTitle,
      thumbnailUrl: '',
      author: GenericSimpleUser(
        id: 'liked_songs_user',
        source: activeSource,
        displayName: displayName ?? (mounted ? context.l10n.commonYou : 'You'),
      ),
      songs: items,
      durationSecs: durationSecs,
      total: items.length,
      hasMore: false,
    );
  }

  List<_ListItem> _computeItems() {
    if (widget.type == SharedListType.playlist) {
      if (isLikedSongsPlaylistId(widget.id)) {
        final items = _playlist?.songs ?? [];
        return items
            .where((item) => _metadataManager.isTrackLiked(item.id))
            .toList(growable: false);
      }
      return _playlist?.songs ?? const [];
    }
    return _album?.songs ?? const [];
  }

  List<_ListItem> get _items => _cachedItems;

  int? _lastLikedCount;
  bool? _lastLikedLoaded;
  Timer? _searchDebounceTimer;

  void _rebuildIndices() {
    _rebuildSourceCache();
  }

  void _rebuildSourceCache() {
    final items = _computeItems();
    _cachedItems = items;
    _cachedSongsList = List<GenericSong>.generate(
      items.length,
      (i) => _toGenericSong(items[i]),
      growable: false,
    );
    _cachedDatesAdded = List<DateTime?>.generate(
      items.length,
      (i) => _getAddedAt(items[i]),
      growable: false,
    );
    var totalSecs = 0;
    for (var i = 0; i < items.length; i++) {
      totalSecs += _getDuration(items[i]);
    }
    _cachedTotalDurationSecs = totalSecs;
    _rebuildSortedIndices();
  }

  void _rebuildSortedIndices() {
    final items = _cachedItems;
    final indices = List<int>.generate(items.length, (i) => i);

    final query = _searchQuery.trim().toLowerCase();
    if (query.isNotEmpty) {
      indices.removeWhere((i) => !_matchesQuery(items[i], query));
    }
    if (_onlyLikedFilter) {
      indices.removeWhere((i) => !_metadataManager.isTrackLiked(_cachedSongsList[i].id));
    }

    // Schwartzian transform: precompute lowercase sort keys once in O(N).
    List<String>? primaryKeys;
    List<String>? secondaryKeys;
    List<String>? tertiaryKeys;
    switch (_sortMethod) {
      case ListSortMethod.title:
        primaryKeys = List<String>.generate(
          items.length,
          (i) => _getTitle(items[i]).toLowerCase(),
          growable: false,
        );
      case ListSortMethod.author:
        primaryKeys = List<String>.generate(
          items.length,
          (i) => _getAuthor(items[i]).toLowerCase(),
          growable: false,
        );
        secondaryKeys = List<String>.generate(
          items.length,
          (i) => _getAlbumTitle(items[i]).toLowerCase(),
          growable: false,
        );
        tertiaryKeys = List<String>.generate(
          items.length,
          (i) => _getTitle(items[i]).toLowerCase(),
          growable: false,
        );
      case ListSortMethod.album:
        primaryKeys = List<String>.generate(
          items.length,
          (i) => _getAlbumTitle(items[i]).toLowerCase(),
          growable: false,
        );
      case ListSortMethod.source:
        primaryKeys = List<String>.generate(
          items.length,
          (i) => _getSource(items[i]).toLowerCase(),
          growable: false,
        );
      case ListSortMethod.position:
      case ListSortMethod.addedAt:
      case ListSortMethod.duration:
        break;
    }

    final datesAdded = _cachedDatesAdded;
    indices.sort((a, b) {
      int compare;
      switch (_sortMethod) {
        case ListSortMethod.position:
          compare = a.compareTo(b);
          break;
        case ListSortMethod.title:
        case ListSortMethod.album:
        case ListSortMethod.source:
          compare = primaryKeys![a].compareTo(primaryKeys[b]);
          break;
        case ListSortMethod.author:
          compare = primaryKeys![a].compareTo(primaryKeys[b]);
          if (compare == 0) {
            compare = secondaryKeys![a].compareTo(secondaryKeys[b]);
            if (compare == 0) {
              compare = tertiaryKeys![a].compareTo(tertiaryKeys[b]);
            }
          }
          break;
        case ListSortMethod.addedAt:
          final addedA = datesAdded[a];
          final addedB = datesAdded[b];
          if (addedA == null && addedB == null) {
            compare = 0;
          } else if (addedA == null) {
            compare = -1;
          } else if (addedB == null) {
            compare = 1;
          } else {
            compare = addedA.compareTo(addedB);
          }
          break;
        case ListSortMethod.duration:
          compare = _getDuration(items[a]).compareTo(_getDuration(items[b]));
          break;
      }
      return _ascending ? compare : -compare;
    });

    _sortedIndices = indices;
    if (!_restoredScrollOffset && indices.isNotEmpty) {
      _restoredScrollOffset = true;
      final savedOffset = NavigationHistory.instance.getScrollOffset(
        'list_${widget.type}_${widget.id}',
      );
      if (savedOffset != null && savedOffset > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final ctrl = _isDesktop
              ? _desktopScrollController
              : _mobileScrollController;
          if (ctrl.hasClients) {
            ctrl.jumpTo(savedOffset.clamp(0.0, ctrl.position.maxScrollExtent));
          }
        });
      }
    }
  }

  bool _matchesQuery(_ListItem item, String query) {
    final title = _getTitle(item).toLowerCase();
    final author = _getAuthor(item).toLowerCase();
    final album = _getAlbumTitle(item).toLowerCase();
    return title.contains(query) ||
        author.contains(query) ||
        album.contains(query);
  }

  void _sortBy(ListSortMethod method, {bool? ascending}) {
    if (ascending != null) {
      _ascending = ascending;
      _sortMethod = method;
    } else if (method == _sortMethod) {
      if (_ascending) {
        _ascending = false;
      } else {
        _sortMethod = ListSortMethod.position;
        _ascending = true;
      }
    } else {
      _sortMethod = method;
      _ascending = true;
    }
    setState(_rebuildSortedIndices);
  }

  String _getTitle(_ListItem item) {
    if (item is GenericSong) return item.title;
    if (item is PlaylistItem) return item.title;
    return '';
  }

  String _getAuthor(_ListItem item) {
    final artists = _getArtists(item);
    if (artists.isEmpty) return '';
    return artists.first.name;
  }

  String _getAlbumTitle(_ListItem item) {
    if (item is GenericSong) return item.album?.title ?? '';
    if (item is PlaylistItem) return item.album?.title ?? '';
    return '';
  }

  int _getDuration(_ListItem item) {
    if (item is GenericSong) return item.durationSecs;
    if (item is PlaylistItem) return item.durationSecs;
    return 0;
  }

  DateTime? _getAddedAt(_ListItem item) {
    if (item is PlaylistItem) return item.addedAt;
    return null;
  }

  String _getSource(_ListItem item) {
    if (item is GenericSong) return item.source;
    if (item is PlaylistItem) return item.source;
    return '';
  }

  List<GenericSimpleArtist> _getArtists(_ListItem item) {
    if (item is GenericSong) return item.artists;
    if (item is PlaylistItem) return item.artists;
    return [];
  }

  GenericSong _toGenericSong(_ListItem item) {
    if (item is GenericSong) return item;
    if (item is PlaylistItem) {
      return GenericSong(
        id: item.id,
        source: item.source,
        title: item.title,
        artists: item.artists,
        thumbnailUrl: item.thumbnailUrl,
        explicit: item.explicit,
        album: item.album,
        durationSecs: item.durationSecs,
      );
    }
    return GenericSong(
      id: '',
      source: '',
      title: '',
      artists: [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
    );
  }

  List<GenericSong> _buildQueueSongs() {
    return _sortedIndices
        .map((index) => _toGenericSong(_items[index]))
        .toList();
  }

  int? _findTrackIndexInQueue(
    List<GenericSong> queue,
    GenericSong song, {
    required int preferredIndex,
    required int currentIndex,
  }) {
    if (queue.isEmpty) return null;
    if (preferredIndex >= 0 &&
        preferredIndex < queue.length &&
        queue[preferredIndex].id == song.id) {
      return preferredIndex;
    }
    final searchStart = (currentIndex + 1).clamp(0, queue.length);
    for (var i = searchStart; i < queue.length; i++) {
      if (queue[i].id == song.id) {
        return i;
      }
    }
    final wrapEnd = currentIndex.clamp(0, queue.length - 1);
    for (var i = 0; i <= wrapEnd; i++) {
      if (queue[i].id == song.id) {
        return i;
      }
    }
    return null;
  }

  Future<void> _playQueueAt(int index) async {
    if (index < 0 || index >= _sortedIndices.length) return;
    final originalIndex = _sortedIndices[index];
    if (originalIndex < 0 || originalIndex >= _cachedSongsList.length) return;
    final selectedSong = _cachedSongsList[originalIndex];

    final player = context.read<global_audio_player.WispAudioHandler>();
    final coordinator = context.read<PlaybackCoordinator>();

    if (_isCurrentListActive(player)) {
      final currentId = player.currentTrack?.id;
      final isCurrentSong =
          currentId != null &&
          currentId.isNotEmpty &&
          currentId == selectedSong.id;

      if (isCurrentSong) {
        if (_isDesktop) {
          _toggleCurrentTrackPlayback(player);
        } else {
          await coordinator.seek(Duration.zero);
          if (!player.isPlaying && !player.isLoading && !player.isBuffering) {
            await coordinator.play();
          }
        }
        return;
      }

      final queueIndex = _findTrackIndexInQueue(
        player.queueTracks,
        selectedSong,
        preferredIndex: index,
        currentIndex: player.currentIndex,
      );
      if (queueIndex != null) {
        await coordinator.playQueueIndex(queueIndex);
        return;
      }
    }

    if (widget.type == SharedListType.playlist) {
      context.read<LibraryFolderState>().markPlaylistPlayed(widget.id);
    }
    final originalQueue = _buildQueueSongs();
    final queue = List<GenericSong>.from(originalQueue);
    if (queue.isEmpty || index >= queue.length) return;

    final isActive = _isCurrentListActive(player);
    final shouldShuffle = isActive ? player.shuffleEnabled : _pendingShuffle;
    final targetRepeatMode =
        isActive ? player.repeatMode : _pendingRepeatMode;

    var startIndex = index;
    if (shouldShuffle && queue.length > 1) {
      final current = queue[index];
      queue.removeAt(index);
      queue.shuffle(Random());
      queue.insert(0, current);
      startIndex = 0;
    }

    await coordinator.setQueue(
      queue,
      startIndex: startIndex,
      play: true,
      playbackContext: _viewContext,
      shuffleEnabled: shouldShuffle,
      originalQueue: shouldShuffle ? originalQueue : null,
      repeatMode: targetRepeatMode,
    );
    if (widget.type == SharedListType.playlist && mounted) {
      context.read<LibraryFolderState>().markPlaylistPlayed(widget.id);
    }
  }

  Future<void> _playFromStart({bool? shuffleOverride}) async {
    if (widget.type == SharedListType.playlist) {
      context.read<LibraryFolderState>().markPlaylistPlayed(widget.id);
    }
    final originalQueue = _buildQueueSongs();
    final queue = List<GenericSong>.from(originalQueue);
    if (queue.isEmpty) return;

    final shouldShuffle = shuffleOverride ?? _pendingShuffle;
    if (shouldShuffle && queue.length > 1) {
      queue.shuffle(Random());
    }

    await context.read<PlaybackCoordinator>().setQueue(
      queue,
      startIndex: 0,
      play: true,
      playbackContext: _viewContext,
      shuffleEnabled: shouldShuffle,
      originalQueue: shouldShuffle ? originalQueue : null,
      repeatMode: _pendingRepeatMode,
    );
    if (widget.type == SharedListType.playlist && mounted) {
      context.read<LibraryFolderState>().markPlaylistPlayed(widget.id);
    }
  }

  /// The [PlaybackContext] this view's own queue is (or would be) built
  /// with — "this playlist" / "this album". Passed to every [TrackRow] so
  /// a row only shows itself as current/playing when the queue actually
  /// loaded in the player is *this* one, not some other list that happens
  /// to contain the same song. Mirrors the context built in
  /// [_setQueueAndPlay]; [_isCurrentListPlaying] compares against it via
  /// [PlaybackContext.matches].
  PlaybackContext get _viewContext {
    final contextName = widget.type == SharedListType.playlist
        ? (_playlist?.title ?? '')
        : (_album?.title ?? '');
    final contextSource = widget.type == SharedListType.playlist
        ? _playlist?.source
        : _album?.source;
    return PlaybackContext(
      type: widget.type == SharedListType.playlist
          ? PlaybackContextType.playlist
          : PlaybackContextType.album,
      id: widget.id,
      name: contextName,
      source: contextSource ?? widget.source ?? context.read<MetadataManager>().activeCartridgeId,
    );
  }

  bool _isCurrentListActive(global_audio_player.WispAudioHandler player) {
    if (player.currentTrack == null) return false;
    final playerContext = player.playbackContext;
    return playerContext != null && playerContext.matches(_viewContext);
  }

  /// Download all tracks in the list
  Future<void> _downloadAll() async {
    final tracks = _buildQueueSongs();
    if (tracks.isEmpty) return;

    final cacheManager = AudioCacheManager.instance;
    final alreadyCached = tracks
        .where((t) => cacheManager.isTrackCached(t.id))
        .length;
    final toDownload = tracks.length - alreadyCached;

    if (toDownload == 0) {
      context.showInfoAlert(context.l10n.listAllTracksCached);
      return;
    }

    // Show confirmation dialog
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return AlertDialog(
          backgroundColor: colors.surfaceElevated,
          title: Text(
            dialogContext.l10n.listDownloadAllTitle,
            style: TextStyle(color: colors.textPrimary),
          ),
          content: Text(
            'Download $toDownload tracks for offline playback?\n\n${alreadyCached > 0 ? '$alreadyCached tracks already cached.' : ''}',
            style: TextStyle(color: colors.textSecondary),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              foregroundColor: colors.textSecondary,
              child: Text(dialogContext.l10n.commonCancel),
            ),
            GenericElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              backgroundColor: Theme.of(dialogContext).colorScheme.primary,
              foregroundColor: Theme.of(dialogContext).colorScheme.onPrimary,
              child: Text(dialogContext.l10n.commonDownload),
            ),
          ],
        );
      },
    );

    if (confirm == true) {
      if (!mounted) {
        return;
      }
      final player = context.read<global_audio_player.WispAudioHandler>();
      final results = await player.downloadTracks(tracks);
      if (mounted) {
        final queued = results[QueueDownloadResult.queued] ?? 0;
        final blockedNetworkOnly =
            results[QueueDownloadResult.blockedByNetworkOnlyMode] ?? 0;

        var message =
            'Queued $queued track${queued == 1 ? '' : 's'} for download';
        if (queued == 0 && blockedNetworkOnly > 0) {
          message = 'Downloads blocked because Network-only mode is enabled';
        } else if (blockedNetworkOnly > 0) {
          message += ' • $blockedNetworkOnly blocked';
        }

        context.showSuccessAlert(message);
      }
    }
  }

  Future<void> _appendTracksToQueue(
    List<GenericSong> tracks, {
    required String contextType,
    required String contextName,
    String? contextSource,
  }) async {
    if (tracks.isEmpty) return;

    final player = context.read<global_audio_player.WispAudioHandler>();
    final mergedQueue = List<GenericSong>.from(player.queueTracks);
    final seen = mergedQueue
        .map((track) => '${track.source}:${track.id}')
        .toSet();

    var addedCount = 0;
    for (final track in tracks) {
      final key = '${track.source}:${track.id}';
      if (seen.add(key)) {
        mergedQueue.add(track);
        addedCount += 1;
      }
    }

    if (addedCount == 0) {
      context.showInfoAlert(context.l10n.menuAllTracksInQueue);
      return;
    }

    var startIndex = 0;
    final currentTrackId = player.currentTrack?.id;
    if (currentTrackId != null) {
      final foundIndex = mergedQueue.indexWhere(
        (track) => track.id == currentTrackId,
      );
      if (foundIndex >= 0) {
        startIndex = foundIndex;
      }
    }

    await context.read<PlaybackCoordinator>().setQueue(
      mergedQueue,
      startIndex: startIndex,
      play: player.currentTrack != null ? player.isPlaying : false,
      playbackContext: PlaybackContext(
        type: contextType == 'playlist'
            ? PlaybackContextType.playlist
            : PlaybackContextType.album,
        id: widget.id,
        name: contextName,
        source: contextSource ?? widget.source ?? context.read<MetadataManager>().activeCartridgeId,
      ),
      shuffleEnabled: player.shuffleEnabled,
      originalQueue: player.shuffleEnabled
          ? List<GenericSong>.from(player.originalQueueTracks)
          : null,
    );

    if (!mounted) return;
    context.showSuccessAlert(
      context.l10n.menuAddedTracksToQueue(addedCount),
    );
  }



  int _totalDurationSecs() => _cachedTotalDurationSecs;

  void _openUser(GenericSimpleUser user) {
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
    );
  }

  bool _shouldShowRecommendations() {
    if (!mounted || _revalidationToken.isCancelled) return false;
    if (widget.type != SharedListType.playlist) return false;
    if (isLikedSongsPlaylistId(widget.id)) return false;
    if (_playlist == null) return false;
    if (_playlist!.source == 'local') return false;
    if (_localPlaylists.isLocalPlaylistId(widget.id)) return false;
    final supportsRecs = _metadataManager.hasCapability(
      MetadataCapability.recommendations,
      source: _playlist!.source,
    );
    if (!supportsRecs) return false;
    final perms = _effectivePlaylistPermissions();
    if (!perms.canAddTracks) return false;
    return _playlist!.id.trim().isNotEmpty;
  }

  void _clearRecommendationsState() {
    _recommendedSongs = [];
    _cachedRecSongs = const [];
    _isLoadingRecommendations = false;
    _skippedRecommendationTrackIDs.clear();
    _addedRecommendationTrackIDs.clear();
    _addingRecommendationTrackIDs.clear();
  }

  void _appendSkippedRecommendationTrackIDs(Iterable<String> trackIDs) {
    for (final trackID in trackIDs) {
      final normalized = trackID.trim();
      if (normalized.isEmpty) continue;
      if (_skippedRecommendationTrackIDs.contains(normalized)) continue;
      _skippedRecommendationTrackIDs.add(normalized);
    }
  }

  void _markCurrentRecommendationsAsSkipped() {
    _appendSkippedRecommendationTrackIDs(
      _recommendedSongs
          .where((track) => !_addedRecommendationTrackIDs.contains(track.id))
          .map((track) => track.id),
    );
  }

  Future<void> _loadRecommendationsIfEligible({
    bool forceRefresh = false,
    bool markCurrentAsSkipped = false,
  }) async {
    if (!mounted || _revalidationToken.isCancelled) return;
    if (!_shouldShowRecommendations()) {
      if (!mounted) {
        _clearRecommendationsState();
        return;
      }
      _safeSetState(_clearRecommendationsState);
      return;
    }

    if (_isLoadingRecommendations) return;
    if (!forceRefresh && _recommendedSongs.isNotEmpty) return;

    final playlistID = _playlist?.id ?? widget.id;
    if (playlistID.trim().isEmpty) return;

    if (markCurrentAsSkipped) {
      _markCurrentRecommendationsAsSkipped();
    }

    if (!mounted || _revalidationToken.isCancelled) return;
    _safeSetState(() {
      _isLoadingRecommendations = true;
    });

    try {
      final recommendations = await _metadataManager.getRecommended(
        playlistID,
        _skippedRecommendationTrackIDs,
        numResults: 20,
        source: _playlist?.source,
      );
      if (!mounted || _revalidationToken.isCancelled) {
        _recommendedSongs = recommendations.take(10).toList();
        _cachedRecSongs = _recommendedSongs.map(_toGenericSong).toList(growable: false);
        _isLoadingRecommendations = false;
        return;
      }
      _safeSetState(() {
        _recommendedSongs = recommendations.take(10).toList();
        _cachedRecSongs = _recommendedSongs.map(_toGenericSong).toList(growable: false);
        _isLoadingRecommendations = false;
      });
    } catch (e) {
      if (!mounted || _revalidationToken.isCancelled) {
        _isLoadingRecommendations = false;
        return;
      }
      _safeSetState(() {
        _isLoadingRecommendations = false;
      });
    }
  }

  Future<void> _refreshRecommendations() async {
    await _loadRecommendationsIfEligible(
      forceRefresh: true,
      markCurrentAsSkipped: true,
    );
  }

  Future<void> _addRecommendedTrack(GenericSong song) async {
    final playlist = _playlist;
    if (playlist == null || song.id.trim().isEmpty) return;
    if (_addingRecommendationTrackIDs.contains(song.id)) return;
    if (_addedRecommendationTrackIDs.contains(song.id)) return;

    final currentSongs = List<PlaylistItem>.from(playlist.songs ?? const []);
    final newPlaylistItem = PlaylistItem(
      id: song.id,
      source: song.source,
      title: song.title,
      artists: song.artists,
      thumbnailUrl: song.thumbnailUrl,
      explicit: song.explicit,
      album: song.album,
      durationSecs: song.durationSecs,
      addedAt: DateTime.now(),
      trackNumber: currentSongs.length + 1,
    );
    currentSongs.add(newPlaylistItem);

    _safeSetState(() {
      _addingRecommendationTrackIDs.add(song.id);
      _playlist = playlist.copyWith(
        songs: currentSongs,
        total: (playlist.total != null)
            ? playlist.total! + 1
            : currentSongs.length,
        durationSecs:
            currentSongs.fold<int>(0, (acc, s) => acc + s.durationSecs),
      );
      _rebuildIndices();
    });

    final local = context.read<LocalPlaylistState>();
    final isLocal = local.isLocalPlaylistId(playlist.id);

    try {
      if (isLocal) {
        await local.addTrackFromSong(playlist.id, song);
      } else {
        await _metadataManager.addTracksToPlaylist(
          playlist.id,
          [song.id],
          source: playlist.source,
        );
        if (mounted) {
          context
              .read<LibraryState>()
              .updatePlaylistSongs(playlist.id, currentSongs);
        }
      }
      if (!mounted) return;
      _safeSetState(() {
        _addingRecommendationTrackIDs.remove(song.id);
        _addedRecommendationTrackIDs.add(song.id);
      });
      context.showSuccessAlert(context.l10n.listAddedToPlaylist);
    } catch (e) {
      if (!mounted) return;
      _safeSetState(() {
        _addingRecommendationTrackIDs.remove(song.id);
        _playlist = playlist;
        _rebuildIndices();
      });
      context.showErrorAlert(context.l10n.listFailedAddTrack('$e'));
    }
  }

  void _toggleTrackLike(GenericSong song) {
    if (_metadataManager.isTrackLiked(song.id)) {
      unawaited(_metadataManager.unlikeTrack(song, source: song.source));
    } else {
      unawaited(_metadataManager.likeTrack(song, source: song.source));
    }
  }

  PlaylistPermissions _effectivePlaylistPermissions() {
    if (_playlistPermissions != null) return _playlistPermissions!;
    final isLocal = _localPlaylists.isLocalPlaylistId(widget.id);
    final localEntry = isLocal ? _localPlaylists.getById(widget.id) : null;
    if (isLocal && !(localEntry?.isLinked ?? false)) {
      return PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isPinned: _playlist?.isPinned ?? false,
        isLocal: true,
        isRemoteBacked: false,
      );
    }
    if (isLikedSongsPlaylistId(widget.id)) {
      return PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
        isSystem: true,
      );
    }
    final cached = _metadataManager.getCachedPlaylistPermissions(
      widget.id,
      source: _playlist?.source ?? widget.source,
    );
    if (cached != null) return cached;
    final inLib = _libraryState.isPlaylistInLibrary(widget.id);
    final editable = _libraryState.isPlaylistEditable(widget.id);
    final uid = _metadataManager.userId?.trim().toLowerCase() ?? '';
    final isOwner =
        editable ||
        (uid.isNotEmpty &&
            (_playlist?.author.id.trim().toLowerCase() ?? '') == uid);
    return PlaylistPermissions.fromState(
      isOwner: isOwner,
      inLibrary: inLib,
      isPinned: _playlist?.isPinned ?? false,
      isPublic: _playlist?.isPublic,
      canWriteLibrary: _metadataManager.allowWriting,
      canManagePlaylists: _metadataManager.allowWriting,
    );
  }

  Future<void> _refreshEntityPermissions() async {
    if (!mounted) return;
    if (widget.type == SharedListType.playlist) {
      if (isLikedSongsPlaylistId(widget.id)) return;
      final isLocal = _localPlaylists.isLocalPlaylistId(widget.id);
      final localEntry = isLocal ? _localPlaylists.getById(widget.id) : null;
      if (isLocal && !(localEntry?.isLinked ?? false)) return;
      try {
        final perms = await _metadataManager.playlistPermissions(
          widget.id,
          source: _playlist?.source ?? widget.source,
          context: _playlist,
          inLibrary: _libraryState.isPlaylistInLibrary(widget.id),
          isPinned: _playlist?.isPinned ?? false,
        );
        if (mounted) setState(() => _playlistPermissions = perms);
      } catch (_) {}
    } else {
      try {
        final perms = await _metadataManager.albumPermissions(
          widget.id,
          source: _album?.source ?? widget.source,
          context: _album,
          inLibrary: _libraryState.isAlbumSaved(widget.id),
          isPinned: _album?.isPinned ?? false,
        );
        if (mounted) setState(() => _albumPermissions = perms);
      } catch (_) {}
    }
  }

  void _toggleLikeList() {
    if (widget.type == SharedListType.album) {
      final album = _album;
      if (album == null) return;
      final isSaved = _libraryState.isAlbumSaved(widget.id);
      unawaited(
        context.read<LibraryWriteCoordinator>().execute(
          SaveAlbumMutation(album: album, saved: !isSaved),
        ).then((result) {
          if (!mounted) return;
          if (result.success) {
            setState(() {
              _albumPermissions = _albumPermissions?.copyWith(
                inLibrary: !isSaved,
                canSaveToLibrary: isSaved,
                canRemoveFromLibrary: !isSaved,
              );
            });
            context.showSuccessAlert(result.message);
          } else if (result.blocked) {
            context.showWarningAlert(result.message);
          } else {
            context.showErrorAlert(result.message);
          }
        }),
      );
      return;
    }

    final playlist = _playlist;
    if (playlist == null) return;
    final perms = _effectivePlaylistPermissions();
    if (!perms.canSaveToLibrary && !perms.canRemoveFromLibrary) return;
    final nextSaved = !perms.inLibrary;
    unawaited(
      context.read<LibraryWriteCoordinator>().execute(
        SavePlaylistMutation(playlist: playlist, saved: nextSaved),
      ).then((result) {
        if (!mounted) return;
        if (result.success) {
          setState(() {
            _playlistPermissions = perms.copyWith(
              inLibrary: nextSaved,
              canSaveToLibrary: !nextSaved,
              canRemoveFromLibrary: nextSaved,
            );
          });
          context.showSuccessAlert(result.message);
        } else if (result.blocked) {
          context.showWarningAlert(result.message);
        } else {
          context.showErrorAlert(result.message);
        }
      }),
    );
  }

  void _handlePlayAll() {
    if (_items.isEmpty) return;
    final player = context.read<global_audio_player.WispAudioHandler>();
    if (_isCurrentListActive(player)) {
      _toggleCurrentTrackPlayback(player);
    } else {
      _playFromStart();
    }
  }

  void _handleShuffle() {
    if (_items.isEmpty) return;
    final player = context.read<global_audio_player.WispAudioHandler>();
    if (_isCurrentListActive(player)) {
      unawaited(context.read<PlaybackCoordinator>().toggleShuffle());
    } else {
      setState(() => _pendingShuffle = !_pendingShuffle);
    }
  }

  void _handleAppleMusicDesktopShuffle() {
    if (_items.isEmpty) return;
    final player = context.read<global_audio_player.WispAudioHandler>();
    if (_isCurrentListActive(player)) {
      unawaited(context.read<PlaybackCoordinator>().toggleShuffle());
    } else {
      unawaited(_playFromStart(shuffleOverride: true));
    }
  }

  void _handleToggleLoop() {
    final player = context.read<global_audio_player.WispAudioHandler>();
    if (_isCurrentListActive(player)) {
      unawaited(context.read<PlaybackCoordinator>().toggleRepeat());
    } else {
      setState(() {
        _pendingRepeatMode = global_audio_player.RepeatMode.values[
            (_pendingRepeatMode.index + 1) %
                global_audio_player.RepeatMode.values.length];
      });
    }
  }

  PlaybackContext get _recommendationsViewContext => PlaybackContext(
    type: PlaybackContextType.playlist,
    id: '${widget.id}:recommendations',
    name: context.l10n.listRecommendedTracks,
    source: _playlist?.source ?? widget.source ?? '',
  );

  Future<void> _playRecommendedTrack(GenericSong song) async {
    final player = context.read<global_audio_player.WispAudioHandler>();
    final coordinator = context.read<PlaybackCoordinator>();
    final recContext = _recommendationsViewContext;
    final isRecActive = player.playbackContext?.matches(recContext) ?? false;

    if (isRecActive && player.currentTrack?.id == song.id) {
      if (_isDesktop) {
        _toggleCurrentTrackPlayback(player);
      } else {
        await coordinator.seek(Duration.zero);
        if (!player.isPlaying && !player.isLoading && !player.isBuffering) {
          await coordinator.play();
        }
      }
      return;
    }

    final recQueue = _cachedRecSongs.isNotEmpty
        ? List<GenericSong>.from(_cachedRecSongs)
        : <GenericSong>[song];
    final startIndex = recQueue.indexWhere((s) => s.id == song.id);
    final effectiveQueue = startIndex >= 0 ? recQueue : <GenericSong>[song];

    await coordinator.setQueue(
      effectiveQueue,
      startIndex: startIndex >= 0 ? startIndex : 0,
      play: true,
      playbackContext: recContext,
      shuffleEnabled: false,
      repeatMode: _pendingRepeatMode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLocal = widget.type == SharedListType.playlist &&
        !isLikedSongsPlaylistId(widget.id) &&
        context.select<LocalPlaylistState, bool>(
          (l) => l.isLocalPlaylistId(widget.id),
        );
    final isAlbumSaved = widget.type == SharedListType.album &&
        context.select<LibraryState, bool>(
          (library) => library.isAlbumSaved(widget.id),
        );
    final isPlaylistSaved = widget.type == SharedListType.playlist &&
        context.select<LibraryState, bool>(
          (library) => library.isPlaylistInLibrary(widget.id),
        );
    final allowWriting = context.select<MetadataManager, bool>(
      (m) => m.allowWriting,
    );
    final playlistPerms = widget.type == SharedListType.playlist
        ? _effectivePlaylistPermissions().applyWriteGate(allowWriting)
        : null;
    final showLikeButton = widget.type == SharedListType.album
        ? (_albumPermissions?.applyWriteGate(allowWriting) == null ||
              (_albumPermissions!.canSaveToLibrary ||
                  _albumPermissions!.canRemoveFromLibrary))
        : (playlistPerms!.canSaveToLibrary ||
              playlistPerms.canRemoveFromLibrary);
    final isListLiked = widget.type == SharedListType.playlist
        ? (isLikedSongsPlaylistId(widget.id) || isPlaylistSaved)
        : isAlbumSaved;

    if (widget.type == SharedListType.playlist &&
        _playlist != null &&
        _playlistPermissions == null &&
        !isLocal &&
        !isLikedSongsPlaylistId(widget.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _playlistPermissions == null) {
          unawaited(_refreshEntityPermissions());
        }
      });
    } else if (widget.type == SharedListType.album &&
        _album != null &&
        _albumPermissions == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _albumPermissions == null) {
          unawaited(_refreshEntityPermissions());
        }
      });
    }

    final hasEnabledCartridges = context.select<MetadataManager, bool>(
      (m) => m.hasEnabledCartridges,
    );
    if (!isLocal && !hasEnabledCartridges) {
      return CartridgeDisabledState(
        message: context.l10n.homeNoMetadataCartridge,
      );
    }
    final style = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );

    final isDesktop = _isDesktop;
    final loadedTitle = _playlist?.title ?? _album?.title;
    final title = (loadedTitle != null && loadedTitle.isNotEmpty)
        ? loadedTitle
        : (widget.initialTitle ?? '');
    final loadedImageUrl = _playlist?.thumbnailUrl ?? _album?.thumbnailUrl;
    final baseImageUrl = (loadedImageUrl != null && loadedImageUrl.isNotEmpty)
        ? loadedImageUrl
        : (widget.initialThumbnailUrl ?? '');
    final imageUrl = widget.type == SharedListType.playlist
        ? PlaylistCoverStore.instance.resolveCover(widget.id, baseImageUrl)
        : baseImageUrl;
    final subtitle = widget.type == SharedListType.playlist
        ? _playlist?.author.displayName
        : _album?.artists.map((a) => a.name).join(', ');

    final subtitleUser = widget.type == SharedListType.playlist
        ? _playlist?.author
        : null;

    final subtitleArtists = widget.type == SharedListType.album
        ? _album?.artists
        : null;

    final subtitleImageUrl = widget.type == SharedListType.playlist
        ? _playlist?.author.avatarUrl
        : (_album != null && _album!.artists.isNotEmpty)
        ? _album!.artists.first.thumbnailUrl
        : null;

    final total = widget.type == SharedListType.playlist
        ? (_playlist?.total ?? _items.length)
        : (_album?.total ?? _items.length);

    final description = widget.type == SharedListType.playlist
        ? _playlist?.description
        : null;

    final showLoadingSpinner =
        _isLoading && _playlist == null && _album == null;
    Widget content = showLoadingSpinner
        ? const Center(child: CircularProgressIndicator())
        : ListenableBuilder(
            listenable: PlaylistCoverStore.instance,
            builder: (context, _) {
              final resolvedImage = widget.type == SharedListType.playlist
                  ? PlaylistCoverStore.instance.resolveCover(
                      widget.id,
                      imageUrl,
                    )
                  : imageUrl;
              return _buildListContentByStyle(
                style: style,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: resolvedImage,
                subtitleImageUrl: subtitleImageUrl,
                total: total,
                isDesktop: isDesktop,
                description: description,
                isLiked: isListLiked,
                showLikeButton: showLikeButton,
              );
            },
          );

    final isReadOnlyBanner =
        !isLocal && !allowWriting && !showLoadingSpinner;
    final wrappedContent = Stack(
      children: [
        content,
        if (isReadOnlyBanner)
          Positioned(
            top: isDesktop ? 8.0 : MediaQuery.paddingOf(context).top + 8.0,
            right: 12,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: context.colors.surfaceElevated.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: context.colors.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_outline,
                      size: 13,
                      color: context.colors.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      context.l10n.menuReadOnly,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_selectedSourceIndices.isNotEmpty)
          Positioned(
            bottom: isDesktop ? 16.0 : 88.0,
            left: 0,
            right: 0,
            child: Center(
              child: Material(
                color: context.colors.surfaceElevated,
                elevation: 8,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.l10n.menuSelectedHint(
                          _selectedSourceIndices.length,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      GenericTextButton(
                        onPressed: () {
                          setState(() {
                            _selectedSourceIndices.clear();
                            _lastSelectedVisualIndex = null;
                          });
                        },
                        child: Text(
                          context.l10n.commonClear,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_isRefreshing && !showLoadingSpinner)
          Positioned(
            top: isDesktop ? 0.0 : MediaQuery.paddingOf(context).top,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    backgroundColor: Colors.transparent,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (!isDesktop) {
      return wrappedContent;
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: wrappedContent,
    );
  }

  Widget _buildListContentByStyle({
    required AppStyle style,
    required String title,
    required String? subtitle,
    required GenericSimpleUser? subtitleUser,
    required List<GenericSimpleArtist>? subtitleArtists,
    required String? subtitleImageUrl,
    required String imageUrl,
    required int total,
    required bool isDesktop,
    required String? description,
    required bool isLiked,
    required bool showLikeButton,
  }) {
    final totalDurationSecs = _totalDurationSecs();
    final showRecs = _shouldShowRecommendations();
    final recSongs = _cachedRecSongs;
    final recContext = _recommendationsViewContext;
    final songsList = _cachedSongsList;
    final datesAdded = _cachedDatesAdded;
    final isAlbum = widget.type == SharedListType.album;
    final albumReleaseDate = isAlbum ? _album?.releaseDate : null;
    final albumReleaseDatePrecision = isAlbum
        ? _album?.releaseDatePrecision
        : null;
    final albumLabel = isAlbum ? _album?.label : null;
    final albumCopyrights = isAlbum
        ? (_album?.copyrights ?? const <String>[])
        : const <String>[];
    final scrollController =
        isDesktop ? _desktopScrollController : _mobileScrollController;

    switch (style) {
      case AppStyle.Spotify:
        return isDesktop
            ? DesktopSpotifyListView(
                id: widget.id,
                type: widget.type,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: imageUrl,
                subtitleImageUrl: subtitleImageUrl,
                description: description,
                releaseDate: albumReleaseDate,
                releaseDatePrecision: albumReleaseDatePrecision,
                label: albumLabel,
                copyrights: albumCopyrights,
                totalTracks: total,
                totalDurationSecs: totalDurationSecs,
                isLiked: isLiked,
                showLikeButton: showLikeButton,
                isLoading: _isLoading,
                viewContext: _viewContext,
                recommendationsViewContext: recContext,
                songs: songsList,
                datesAdded: datesAdded,
                sortedIndices: _sortedIndices,
                sortMethod: _sortMethod,
                sortAscending: _ascending,
                pendingShuffle: _pendingShuffle,
                pendingRepeatMode: _pendingRepeatMode,
                showRecommendations: showRecs,
                recommendedSongs: recSongs,
                isLoadingRecommendations: _isLoadingRecommendations,
                addingRecommendationTrackIDs: _addingRecommendationTrackIDs,
                addedRecommendationTrackIDs: _addedRecommendationTrackIDs,
                onPlayAll: _handlePlayAll,
                onShuffle: _handleShuffle,
                onToggleLoop: _handleToggleLoop,
                onDownloadAll: _downloadAll,
                onToggleLike: _toggleLikeList,
                onContextMenu: (ctx, pos) => _showListContextMenu(anchorContext: ctx, globalPosition: pos),
                onPlayTrack: _playQueueAt,
                selectedTrackIndices: _selectedSourceIndices,
                onTrackTap: _handleTrackTap,
                onTrackRowContextMenu: _handleTrackRowContextMenu,
                onTrackToggleLike: _toggleTrackLike,
                onTrackContextMenu: (ctx, song, pos) => _showSongContextMenu(song, anchorContext: ctx, globalPosition: pos),
                onSort: _sortBy,
                onSearchQueryChanged: _handleSearchChanged,
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
                onAddRecommendedTrack: _addRecommendedTrack,
                onPlayRecommendedTrack: _playRecommendedTrack,
                onRefreshRecommendations: _refreshRecommendations,
                onOpenUser: _openUser,
                scrollController: scrollController,
              )
            : MobileSpotifyListView(
                id: widget.id,
                type: widget.type,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: imageUrl,
                subtitleImageUrl: subtitleImageUrl,
                description: description,
                releaseDate: albumReleaseDate,
                releaseDatePrecision: albumReleaseDatePrecision,
                label: albumLabel,
                copyrights: albumCopyrights,
                totalTracks: total,
                totalDurationSecs: totalDurationSecs,
                isLiked: isLiked,
                showLikeButton: showLikeButton,
                isLoading: _isLoading,
                viewContext: _viewContext,
                recommendationsViewContext: recContext,
                songs: songsList,
                sortedIndices: _sortedIndices,
                sortMethod: _sortMethod,
                sortAscending: _ascending,
                pendingShuffle: _pendingShuffle,
                showRecommendations: showRecs,
                recommendedSongs: recSongs,
                isLoadingRecommendations: _isLoadingRecommendations,
                addingRecommendationTrackIDs: _addingRecommendationTrackIDs,
                addedRecommendationTrackIDs: _addedRecommendationTrackIDs,
                onPlayAll: _handlePlayAll,
                onShuffle: _handleShuffle,
                onToggleLike: _toggleLikeList,
                onContextMenu: (ctx, pos) => _showListContextMenu(anchorContext: ctx, globalPosition: pos),
                onPlayTrack: _playQueueAt,
                onTrackToggleLike: _toggleTrackLike,
                onTrackContextMenu: (ctx, song, pos) => _showSongContextMenu(song, anchorContext: ctx, globalPosition: pos),
                onSort: _sortBy,
                onAddRecommendedTrack: _addRecommendedTrack,
                onPlayRecommendedTrack: _playRecommendedTrack,
                onRefreshRecommendations: _refreshRecommendations,
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
                onOpenUser: _openUser,
                scrollController: scrollController,
              );
      case AppStyle.AppleMusic:
        return isDesktop
            ? DesktopAppleMusicListView(
                id: widget.id,
                type: widget.type,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: imageUrl,
                subtitleImageUrl: subtitleImageUrl,
                description: description,
                releaseDate: albumReleaseDate,
                releaseDatePrecision: albumReleaseDatePrecision,
                label: albumLabel,
                copyrights: albumCopyrights,
                totalTracks: total,
                totalDurationSecs: totalDurationSecs,
                isLiked: isLiked,
                showLikeButton: showLikeButton,
                isLoading: _isLoading,
                viewContext: _viewContext,
                recommendationsViewContext: recContext,
                songs: songsList,
                datesAdded: datesAdded,
                sortedIndices: _sortedIndices,
                sortMethod: _sortMethod,
                sortAscending: _ascending,
                pendingShuffle: _pendingShuffle,
                pendingRepeatMode: _pendingRepeatMode,
                showRecommendations: showRecs,
                recommendedSongs: recSongs,
                isLoadingRecommendations: _isLoadingRecommendations,
                addingRecommendationTrackIDs: _addingRecommendationTrackIDs,
                addedRecommendationTrackIDs: _addedRecommendationTrackIDs,
                onPlayAll: _handlePlayAll,
                onShuffle: _handleAppleMusicDesktopShuffle,
                onToggleLoop: _handleToggleLoop,
                onDownloadAll: _downloadAll,
                onToggleLike: _toggleLikeList,
                onContextMenu: (ctx, pos) => _showListContextMenu(anchorContext: ctx, globalPosition: pos),
                onPlayTrack: _playQueueAt,
                selectedTrackIndices: _selectedSourceIndices,
                onTrackTap: _handleTrackTap,
                onTrackRowContextMenu: _handleTrackRowContextMenu,
                onTrackToggleLike: _toggleTrackLike,
                onTrackContextMenu: (ctx, song, pos) => _showSongContextMenu(song, anchorContext: ctx, globalPosition: pos),
                onSort: _sortBy,
                onSearchQueryChanged: _handleSearchChanged,
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
                onAddRecommendedTrack: _addRecommendedTrack,
                onPlayRecommendedTrack: _playRecommendedTrack,
                onRefreshRecommendations: _refreshRecommendations,
                onOpenUser: _openUser,
                scrollController: scrollController,
              )
            : MobileAppleMusicListView(
                id: widget.id,
                type: widget.type,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: imageUrl,
                subtitleImageUrl: subtitleImageUrl,
                description: description,
                releaseDate: albumReleaseDate,
                releaseDatePrecision: albumReleaseDatePrecision,
                label: albumLabel,
                copyrights: albumCopyrights,
                totalTracks: total,
                totalDurationSecs: totalDurationSecs,
                isLiked: isLiked,
                showLikeButton: showLikeButton,
                isLoading: _isLoading,
                viewContext: _viewContext,
                recommendationsViewContext: recContext,
                songs: songsList,
                datesAdded: datesAdded,
                sortedIndices: _sortedIndices,
                sortMethod: _sortMethod,
                sortAscending: _ascending,
                pendingShuffle: _pendingShuffle,
                showRecommendations: showRecs,
                recommendedSongs: recSongs,
                isLoadingRecommendations: _isLoadingRecommendations,
                addingRecommendationTrackIDs: _addingRecommendationTrackIDs,
                addedRecommendationTrackIDs: _addedRecommendationTrackIDs,
                onPlayAll: _handlePlayAll,
                onShuffle: _handleShuffle,
                onToggleLoop: _handleToggleLoop,
                onDownloadAll: _downloadAll,
                onToggleLike: _toggleLikeList,
                onContextMenu: (ctx, pos) => _showListContextMenu(anchorContext: ctx, globalPosition: pos),
                onPlayTrack: _playQueueAt,
                onTrackToggleLike: _toggleTrackLike,
                onTrackContextMenu: (ctx, song, pos) => _showSongContextMenu(song, anchorContext: ctx, globalPosition: pos),
                onSort: _sortBy,
                onSearchQueryChanged: _handleSearchChanged,
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
                onAddRecommendedTrack: _addRecommendedTrack,
                onPlayRecommendedTrack: _playRecommendedTrack,
                onRefreshRecommendations: _refreshRecommendations,
                onOpenUser: _openUser,
                scrollController: scrollController,
              );
      case AppStyle.Original:
        return isDesktop
            ? DesktopOriginalListView(
                id: widget.id,
                type: widget.type,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: imageUrl,
                subtitleImageUrl: subtitleImageUrl,
                description: description,
                releaseDate: albumReleaseDate,
                releaseDatePrecision: albumReleaseDatePrecision,
                label: albumLabel,
                copyrights: albumCopyrights,
                totalTracks: total,
                totalDurationSecs: totalDurationSecs,
                isLiked: isLiked,
                showLikeButton: showLikeButton,
                isLoading: _isLoading,
                viewContext: _viewContext,
                recommendationsViewContext: recContext,
                songs: songsList,
                datesAdded: datesAdded,
                sortedIndices: _sortedIndices,
                sortMethod: _sortMethod,
                sortAscending: _ascending,
                pendingShuffle: _pendingShuffle,
                pendingRepeatMode: _pendingRepeatMode,
                showRecommendations: showRecs,
                recommendedSongs: recSongs,
                isLoadingRecommendations: _isLoadingRecommendations,
                addingRecommendationTrackIDs: _addingRecommendationTrackIDs,
                addedRecommendationTrackIDs: _addedRecommendationTrackIDs,
                onPlayAll: _handlePlayAll,
                onShuffle: _handleShuffle,
                onToggleLoop: _handleToggleLoop,
                onDownloadAll: _downloadAll,
                onToggleLike: _toggleLikeList,
                onContextMenu: (ctx, pos) => _showListContextMenu(anchorContext: ctx, globalPosition: pos),
                onPlayTrack: _playQueueAt,
                selectedTrackIndices: _selectedSourceIndices,
                onTrackTap: _handleTrackTap,
                onTrackRowContextMenu: _handleTrackRowContextMenu,
                onTrackToggleLike: _toggleTrackLike,
                onTrackContextMenu: (ctx, song, pos) => _showSongContextMenu(song, anchorContext: ctx, globalPosition: pos),
                onSort: _sortBy,
                onSearchQueryChanged: _handleSearchChanged,
                onAddRecommendedTrack: _addRecommendedTrack,
                onPlayRecommendedTrack: _playRecommendedTrack,
                onRefreshRecommendations: _refreshRecommendations,
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
                onOpenUser: _openUser,
                scrollController: scrollController,
              )
            : MobileOriginalListView(
                id: widget.id,
                type: widget.type,
                title: title,
                subtitle: subtitle,
                subtitleUser: subtitleUser,
                subtitleArtists: subtitleArtists,
                imageUrl: imageUrl,
                subtitleImageUrl: subtitleImageUrl,
                description: description,
                releaseDate: albumReleaseDate,
                releaseDatePrecision: albumReleaseDatePrecision,
                label: albumLabel,
                copyrights: albumCopyrights,
                totalTracks: total,
                totalDurationSecs: totalDurationSecs,
                isLiked: isLiked,
                showLikeButton: showLikeButton,
                isLoading: _isLoading,
                viewContext: _viewContext,
                recommendationsViewContext: recContext,
                songs: songsList,
                sortedIndices: _sortedIndices,
                sortMethod: _sortMethod,
                sortAscending: _ascending,
                pendingShuffle: _pendingShuffle,
                showRecommendations: showRecs,
                recommendedSongs: recSongs,
                isLoadingRecommendations: _isLoadingRecommendations,
                addingRecommendationTrackIDs: _addingRecommendationTrackIDs,
                addedRecommendationTrackIDs: _addedRecommendationTrackIDs,
                onPlayAll: _handlePlayAll,
                onShuffle: _handleShuffle,
                onToggleLike: _toggleLikeList,
                onContextMenu: (ctx, pos) => _showListContextMenu(anchorContext: ctx, globalPosition: pos),
                onPlayTrack: _playQueueAt,
                onTrackToggleLike: _toggleTrackLike,
                onTrackContextMenu: (ctx, song, pos) => _showSongContextMenu(song, anchorContext: ctx, globalPosition: pos),
                onSort: _sortBy,
                onAddRecommendedTrack: _addRecommendedTrack,
                onPlayRecommendedTrack: _playRecommendedTrack,
                onRefreshRecommendations: _refreshRecommendations,
                onOpenAlbum: _openAlbum,
                onOpenArtist: _openArtist,
                onOpenUser: _openUser,
                scrollController: scrollController,
              );
    }
  }

  void _handleSearchChanged(String query) {
    _searchDebounceTimer?.cancel();
    if (_cachedItems.length > 100 && query.isNotEmpty) {
      _searchDebounceTimer = Timer(const Duration(milliseconds: 130), () {
        if (!mounted) return;
        setState(() {
          _searchQuery = query;
          _rebuildSortedIndices();
        });
      });
      return;
    }
    setState(() {
      _searchQuery = query;
      _rebuildSortedIndices();
    });
  }

  void _openAlbum(GenericSimpleAlbum? album) {
    if (album == null) return;
    AppNavigation.instance.openSharedList(
      context,
      id: album.id,
      type: SharedListType.album,
      initialTitle: album.title,
      source: album.source.isNotEmpty ? album.source : widget.source,
    );
  }

  void _openArtist(GenericSimpleArtist artist) {
    AppNavigation.instance.openArtist(
      context,
      artistId: artist.id,
      initialArtist: artist,
      source: artist.source.isNotEmpty ? artist.source : widget.source,
    );
  }

  Rect? _anchorRectFromContext(BuildContext? anchorContext) {
    if (anchorContext == null) return null;
    final overlay =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()
            as RenderBox;
    final renderObject = anchorContext.findRenderObject();
    if (renderObject is! RenderBox) return null;
    return Rect.fromPoints(
      renderObject.localToGlobal(Offset.zero, ancestor: overlay),
      renderObject.localToGlobal(renderObject.size.bottomRight(Offset.zero), ancestor: overlay),
    );
  }

  Future<void> _downloadListMetadata() async {
    try {
      if (widget.type == SharedListType.playlist) {
        if (_localPlaylists.isLocalPlaylistId(widget.id)) {
          final localEntry = _localPlaylists.getById(widget.id);
          if (localEntry == null || !localEntry.isLinked) {
            if (mounted) {
              context.showInfoAlert(
                'Local playlist metadata is already stored on device',
              );
            }
            return;
          }
          await _metadataManager.fetchFullPlaylistWithTracks(
            localEntry.linkedId!,
            source: localEntry.linkedSource,
          );
          if (mounted) {
            context.showSuccessAlert(context.l10n.menuPlaylistMetadataCached);
          }
          return;
        }
        final full = await _metadataManager.fetchFullPlaylistWithTracks(
          widget.id,
          source: _playlist?.source ?? widget.source,
        );
        if (!mounted) return;
        setState(() {
          _playlist = full;
          _rebuildIndices();
        });
        context.showSuccessAlert(context.l10n.menuPlaylistMetadataCached);
        return;
      }

      final full = await _metadataManager.fetchFullAlbumWithTracks(
        widget.id,
        source: _album?.source ?? widget.source,
      );
      if (!mounted) return;
      setState(() {
        _album = full;
        _rebuildIndices();
      });
      context.showSuccessAlert(context.l10n.menuAlbumMetadataCached);
    } catch (e) {
      if (!mounted) return;
      context.showErrorAlert(context.l10n.listFailedDownloadMetadata('$e'));
    }
  }

  Future<void> _confirmAndDeletePlaylist() async {
    if (isLikedSongsPlaylistId(widget.id)) return;
    final colors = context.colors;
    final title = _playlist?.title ?? widget.initialTitle ?? 'this playlist';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: dialogContext.colors.surfaceElevated,
          title: Text(
            dialogContext.l10n.menuDeletePlaylistTitle,
            style: TextStyle(color: dialogContext.colors.textPrimary),
          ),
          content: Text(
            dialogContext.l10n.menuDeletePlaylistBody(title),
            style: TextStyle(color: dialogContext.colors.textSecondary),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                dialogContext.l10n.commonCancel,
                style: TextStyle(color: dialogContext.colors.textSecondary),
              ),
            ),
            GenericFilledButton(
              backgroundColor: colors.isDark ? Colors.red[400] : Colors.red[700],
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                dialogContext.l10n.commonDelete,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted) return;

    final folderState = context.read<LibraryFolderState>();
    final isLocal = _localPlaylists.isLocalPlaylistId(widget.id);
    final localEntry = isLocal ? _localPlaylists.getById(widget.id) : null;
    final result = await context.read<LibraryWriteCoordinator>().execute(
      DeletePlaylistMutation(
        playlistId: widget.id,
        source: _playlist?.source ??
            widget.source ??
            _metadataManager.activeCartridgeId,
        isLocal: isLocal,
        isRemoteBacked: !isLocal || (localEntry?.isLinked ?? false),
      ),
    );
    if (!mounted) return;
    if (result.success) {
      unawaited(folderState.assignPlaylistToFolder(widget.id, null));
      context.showSuccessAlert(context.l10n.menuPlaylistDeleted);
      if (NavigationHistory.instance.canGoBack) {
        NavigationHistory.instance.goBack();
      } else {
        AppNavigation.instance.goLibrary();
      }
    } else if (result.blocked) {
      context.showWarningAlert(result.message);
    } else {
      context.showErrorAlert(result.message);
    }
  }

  Future<void> _showListContextMenu({
    BuildContext? anchorContext,
    Offset? globalPosition,
  }) async {
    final actions = _buildListContextActions();
    if (actions.isEmpty) return;
    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: _anchorRectFromContext(anchorContext),
      globalPosition: globalPosition,
    );
  }

  List<ContextMenuAction> _buildListContextActions() {
    final listSongs = _buildQueueSongs();
    final title = widget.type == SharedListType.playlist
        ? (_playlist?.title ?? context.l10n.commonPlaylist)
        : (_album?.title ?? context.l10n.commonAlbum);
    final source = widget.type == SharedListType.playlist
        ? _playlist?.source
        : _album?.source;

    final downloadSubmenu = [
      ContextMenuAction(
        id: 'download-metadata',
        label: context.l10n.artistDownloadMetadata,
        icon: Icons.description_outlined,
        onSelected: (_) => unawaited(_downloadListMetadata()),
      ),
      ContextMenuAction(
        id: 'download-cache',
        label: context.l10n.listDownloadAudio,
        icon: Icons.download_outlined,
        onSelected: (_) => _downloadAll(),
      ),
    ];

    if (widget.type == SharedListType.playlist) {
      final isLikedSongs = isLikedSongsPlaylistId(widget.id);
      final folderState = context.read<LibraryFolderState>();
      final isLocal = _localPlaylists.isLocalPlaylistId(widget.id);
      final pl = _playlist;
      final selectedCartridge = context.read<LibraryState>().selectedCartridgeId;
      final folderScopeId = (!isLocal &&
              pl != null &&
              pl.source.isNotEmpty &&
              pl.source.toLowerCase() != 'local')
          ? pl.source
          : (selectedCartridge.isNotEmpty ? selectedCartridge : 'local');
      final folders = folderState.foldersForCartridge(folderScopeId);
      final currentFolderId = folderState.folderIdForPlaylist(widget.id);
      final perms = _effectivePlaylistPermissions().applyWriteGate(
        _metadataManager.allowWriting,
      );
      final localEntry = isLocal ? _localPlaylists.getById(widget.id) : null;
      final hasCustomCover = PlaylistCoverStore.instance.hasCustomCover(
        widget.id,
      );

      final moveToFolderChildren = <ContextMenuAction>[
        ContextMenuAction(
          id: 'move-top-lib',
          label: context.l10n.menuTopOfLibrary,
          icon: Icons.vertical_align_top_rounded,
          onSelected: (_) => unawaited(
            context.read<LibraryWriteCoordinator>().execute(
              MovePlaylistToFolderMutation(
                playlistId: widget.id,
                source: source ?? _metadataManager.activeCartridgeId,
                folderId: null,
                rootlistPosition: const RootlistPosition.top(),
              ),
            ),
          ),
        ),
        ContextMenuAction(
          id: 'move-bottom-lib',
          label: context.l10n.menuBottomOfLibrary,
          icon: Icons.vertical_align_bottom_rounded,
          onSelected: (_) => unawaited(
            context.read<LibraryWriteCoordinator>().execute(
              MovePlaylistToFolderMutation(
                playlistId: widget.id,
                source: source ?? _metadataManager.activeCartridgeId,
                folderId: null,
                rootlistPosition: const RootlistPosition.bottom(),
              ),
            ),
          ),
        ),
        ContextMenuAction(
          id: 'move-no-folder',
          label: currentFolderId == null
              ? '✓ ${context.l10n.listNoFolder}'
              : context.l10n.listNoFolder,
          icon: Icons.folder_off_outlined,
          dividerBefore: true,
          onSelected: (_) => unawaited(
            context.read<LibraryWriteCoordinator>().execute(
              MovePlaylistToFolderMutation(
                playlistId: widget.id,
                source: source ?? _metadataManager.activeCartridgeId,
                folderId: null,
              ),
            ),
          ),
        ),
        for (final folder in folders)
          ContextMenuAction(
            id: 'move-folder-${folder.id}',
            label: currentFolderId == folder.id
                ? '✓ ${folder.title}'
                : folder.title,
            icon: Icons.folder,
            onSelected: (_) => unawaited(
              context.read<LibraryWriteCoordinator>().execute(
                MovePlaylistToFolderMutation(
                  playlistId: widget.id,
                  source: source ?? _metadataManager.activeCartridgeId,
                  folderId: folder.id,
                ),
              ),
            ),
          ),
      ];

      final hasEditSection =
          perms.canEditDetails ||
          (perms.canChangeVisibility && pl != null) ||
          pl != null ||
          hasCustomCover;

      return [
        // 1. Queue
        ContextMenuAction(
          id: 'play-next',
          label: context.l10n.menuPlayNext,
          icon: Icons.queue_play_next_rounded,
          onSelected: (_) async {
            if (listSongs.isEmpty) return;
            await context.read<PlaybackCoordinator>().playNext(listSongs);
            if (!mounted) return;
            context.showSuccessAlert(
              context.l10n.menuPlayingNextMultiple(listSongs.length),
            );
          },
        ),
        ContextMenuAction(
          id: 'add-queue',
          label: context.l10n.listAddToQueue,
          icon: Icons.queue_music,
          onSelected: (_) => _appendTracksToQueue(
            listSongs,
            contextType: 'playlist',
            contextName: title,
            contextSource: source,
          ),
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
            dividerBefore: true,
            onSelected: (_) => _toggleLikeList(),
          ),
        if (!isLikedSongs && perms.canMoveToFolder)
          ContextMenuAction(
            id: 'move-folder',
            label: context.l10n.listMoveToFolder,
            icon: Icons.folder_open,
            dividerBefore: !(perms.canSaveToLibrary || perms.canRemoveFromLibrary),
            children: moveToFolderChildren,
          ),
        ContextMenuAction(
          id: 'toggle-only-liked',
          label: _onlyLikedFilter
              ? '✓ ${context.l10n.menuOnlyLikedSongs}'
              : context.l10n.menuOnlyLikedSongs,
          icon: _onlyLikedFilter ? Icons.favorite : Icons.favorite_border,
          dividerBefore: !(perms.canSaveToLibrary || perms.canRemoveFromLibrary) &&
              !(!isLikedSongs && perms.canMoveToFolder),
          onSelected: (_) {
            setState(() {
              _onlyLikedFilter = !_onlyLikedFilter;
              _rebuildSortedIndices();
            });
          },
        ),
        // 3. Edit & Customize
        if (perms.canEditDetails)
          ContextMenuAction(
            id: 'edit-details',
            label: context.l10n.listEditDetails,
            icon: Icons.edit,
            dividerBefore: true,
            onSelected: (_) async => _showEditDialog(),
          ),
        if (perms.canChangeVisibility && pl != null)
          ContextMenuAction(
            id: 'toggle-public',
            label: (pl.isPublic ?? true)
                ? context.l10n.menuMakePrivate
                : context.l10n.menuMakePublic,
            icon: (pl.isPublic ?? true) ? Icons.lock_outline : Icons.public,
            dividerBefore: !perms.canEditDetails,
            onSelected: (_) async {
              final nextPublic = !(pl.isPublic ?? true);
              final res = await context.read<LibraryWriteCoordinator>().execute(
                EditPlaylistMutation(
                  playlistId: pl.id,
                  source: pl.source,
                  isPublic: nextPublic,
                  isLocal: isLocal,
                  isRemoteBacked: !isLocal || (localEntry?.isLinked ?? false),
                ),
              );
              if (!mounted) return;
              if (res.success) {
                setState(() => _playlist = pl.copyWith(isPublic: nextPublic));
                context.showSuccessAlert(
                  nextPublic
                      ? context.l10n.menuPlaylistNowPublic
                      : context.l10n.menuPlaylistNowPrivate,
                );
              } else if (res.blocked) {
                context.showWarningAlert(res.message);
              } else {
                context.showErrorAlert(res.message);
              }
            },
          ),
        if (pl != null)
          ContextMenuAction(
            id: 'custom-cover',
            label: context.l10n.menuSetCustomCover,
            icon: Icons.image_outlined,
            dividerBefore: !perms.canEditDetails && !perms.canChangeVisibility,
            onSelected: (_) =>
                PlaylistFolderModals.showCustomPlaylistCoverDialog(context, pl),
          ),
        if (hasCustomCover)
          ContextMenuAction(
            id: 'reset-cover',
            label: context.l10n.menuResetOriginalCover,
            icon: Icons.restart_alt_rounded,
            onSelected: (_) async {
              await PlaylistCoverStore.instance.clearCustomCover(widget.id);
              if (!mounted) return;
              context.showSuccessAlert(context.l10n.menuCustomCoverRemoved);
            },
          ),
        // 4. Download, Extras & Share
        ContextMenuAction(
          id: 'download',
          label: context.l10n.listDownload,
          icon: Icons.download,
          dividerBefore: hasEditSection,
          children: downloadSubmenu,
        ),
        ContextMenuAction(
          id: 'add-tastes',
          label: context.l10n.listAddToTastes,
          icon: Icons.auto_awesome,
          onSelected: (_) async {
            final tracks = listSongs.isNotEmpty ? listSongs : _buildQueueSongs();
            if (tracks.isEmpty) {
              if (!mounted) return;
              context.showWarningAlert(context.l10n.menuNoTracksInPlaylist);
              return;
            }
            await ListeningHabitsService.instance.enqueueTasteIngestion(
              tracks,
              sourceTitle: title,
            );
            if (!mounted) return;
            context.showInfoAlert(
              context.l10n.menuAddingToTastes(tracks.length),
            );
          },
        ),
        ContextMenuAction(
          id: 'share',
          label: context.l10n.artistShare,
          icon: Icons.share,
          onSelected: (_) async => _showShareDialog(),
        ),
        // 5. Destructive & Debug
        if (perms.canDelete)
          ContextMenuAction(
            id: 'delete',
            label: context.l10n.commonDelete,
            icon: Icons.delete_outline,
            destructive: true,
            dividerBefore: true,
            onSelected: (_) => unawaited(_confirmAndDeletePlaylist()),
          ),
        if (context.read<PreferencesProvider>().debugModeEnabled && _playlist != null)
          ContextMenuAction(
            id: 'inspect-element',
            label: context.l10n.artistInspectElement,
            icon: Icons.code,
            dividerBefore: !perms.canDelete,
            onSelected: (_) => InspectDialog.show(
              context,
              data: _playlist!.toJson(),
              title: context.l10n.listInspectPlaylist,
            ),
          ),
      ];
    }

    final album = _album;
    final libraryState = context.read<LibraryState>();
    final isSaved = album != null && libraryState.isAlbumSaved(album.id);
    return [
      ContextMenuAction(
        id: 'toggle-library',
        label: isSaved
            ? context.l10n.listRemoveFromLibrary
            : context.l10n.listAddToLibrary,
        icon: isSaved ? Icons.bookmark_remove : Icons.bookmark_add,
        iconColor: isSaved ? Theme.of(context).colorScheme.primary : null,
        onSelected: (_) => _toggleSaveAlbum(isSaved),
      ),
      ContextMenuAction(
        id: 'add-queue',
        label: context.l10n.listAddToQueue,
        icon: Icons.queue_music,
        onSelected: (_) => _appendTracksToQueue(
          listSongs,
          contextType: 'album',
          contextName: title,
          contextSource: source,
        ),
      ),
      ContextMenuAction(
        id: 'add-tastes',
        label: context.l10n.listAddToTastes,
        icon: Icons.auto_awesome,
        onSelected: (_) async {
          final tracks = listSongs.isNotEmpty ? listSongs : _buildQueueSongs();
          if (tracks.isEmpty) {
            if (!mounted) return;
            context.showWarningAlert(context.l10n.menuNoTracksInAlbum);
            return;
          }
          await ListeningHabitsService.instance.enqueueTasteIngestion(
            tracks,
            sourceTitle: title,
          );
          if (!mounted) return;
          context.showInfoAlert(
            context.l10n.menuAddingToTastes(tracks.length),
          );
        },
      ),
      ContextMenuAction(
        id: 'download',
        label: context.l10n.listDownload,
        icon: Icons.download,
        children: downloadSubmenu,
      ),
      ContextMenuAction(
        id: 'share',
        label: context.l10n.artistShare,
        icon: Icons.share,
        onSelected: (_) async => _showShareDialog(),
      ),
      if (context.read<PreferencesProvider>().debugModeEnabled && album != null)
        ContextMenuAction(
          id: 'inspect-element',
          label: context.l10n.artistInspectElement,
          icon: Icons.code,
          onSelected: (_) => InspectDialog.show(
            context,
            data: album.toJson(),
            title: context.l10n.listInspectAlbum,
          ),
        ),
    ];
  }

  Future<void> _showSongContextMenu(
    GenericSong song, {
    Offset? globalPosition,
    BuildContext? anchorContext,
  }) {
    final isPlaylist =
        widget.type == SharedListType.playlist && !isLikedSongsPlaylistId(widget.id);
    final perms = isPlaylist
        ? _effectivePlaylistPermissions().applyWriteGate(
            _metadataManager.allowWriting,
          )
        : null;

    final additionalActions = <ContextMenuAction>[];
    if (isPlaylist && perms != null && perms.canReorderTracks &&
        _sortMethod == ListSortMethod.position && _searchQuery.trim().isEmpty &&
        !_onlyLikedFilter) {
      final songs = _playlist?.songs ?? const <PlaylistItem>[];
      final cleanId = song.id.contains(':') ? song.id.split(':').last : song.id;
      final idx = songs.indexWhere((s) {
        final sClean = s.id.contains(':') ? s.id.split(':').last : s.id;
        return s.id == song.id || sClean == cleanId;
      });
      if (idx >= 0) {
        additionalActions.add(
          ContextMenuAction(
            id: 'reorder-submenu',
            label: context.l10n.menuMoveTrack,
            icon: Icons.swap_vert_rounded,
            children: [
              if (idx > 0) ...[
                ContextMenuAction(
                  id: 'move-top',
                  label: context.l10n.menuMoveToTop,
                  icon: Icons.vertical_align_top_rounded,
                  onSelected: (_) =>
                      _movePlaylistItem(idx, 0, const PlaylistMovePosition.top()),
                ),
                ContextMenuAction(
                  id: 'move-up',
                  label: context.l10n.menuMoveUp,
                  icon: Icons.arrow_upward_rounded,
                  onSelected: (_) {
                    final prevUid = songs[idx - 1].uid;
                    _movePlaylistItem(
                      idx,
                      idx - 1,
                      PlaylistMovePosition.beforeUid(prevUid ?? ''),
                    );
                  },
                ),
              ],
              if (idx < songs.length - 1) ...[
                ContextMenuAction(
                  id: 'move-down',
                  label: context.l10n.menuMoveDown,
                  icon: Icons.arrow_downward_rounded,
                  onSelected: (_) {
                    final nextUid = songs[idx + 1].uid;
                    _movePlaylistItem(
                      idx,
                      idx + 1,
                      PlaylistMovePosition.afterUid(nextUid ?? ''),
                    );
                  },
                ),
                ContextMenuAction(
                  id: 'move-bottom',
                  label: context.l10n.menuMoveToBottom,
                  icon: Icons.vertical_align_bottom_rounded,
                  onSelected: (_) => _movePlaylistItem(
                    idx,
                    songs.length - 1,
                    const PlaylistMovePosition.bottom(),
                  ),
                ),
              ],
            ],
          ),
        );
      }
    }
    if (isPlaylist && perms != null && perms.canRemoveTracks) {
      additionalActions.add(
        ContextMenuAction(
          id: 'remove-from-current-playlist',
          label: context.l10n.listRemoveFromPlaylist,
          icon: Icons.playlist_remove,
          destructive: true,
          onSelected: (ctx) async {
            await _removeTrackFromCurrentPlaylist(song);
          },
        ),
      );
    }

    return EntityContextMenus.showTrackMenu(
      context,
      track: song,
      globalPosition: globalPosition,
      anchorRect: _anchorRectFromContext(anchorContext),
      additionalActions: additionalActions,
    );
  }

  Future<void> _movePlaylistItem(
    int oldIndex,
    int newIndex,
    PlaylistMovePosition position,
  ) async {
    final playlist = _playlist;
    if (playlist == null || playlist.songs == null) return;
    final items = List<PlaylistItem>.from(playlist.songs!);
    if (oldIndex < 0 || oldIndex >= items.length) return;
    if (newIndex < 0 || newIndex >= items.length || oldIndex == newIndex) return;
    final moved = items[oldIndex];
    final isLocal = _localPlaylists.isLocalPlaylistId(playlist.id);

    final reordered = List<PlaylistItem>.from(items);
    final item = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, item);
    setState(() {
      _playlist = playlist.copyWith(songs: reordered);
      _rebuildIndices();
    });

    final result = await context.read<LibraryWriteCoordinator>().execute(
      ReorderPlaylistItemMutation(
        playlistId: playlist.id,
        source: playlist.source,
        itemUid: moved.uid,
        position: position,
        oldIndex: oldIndex,
        newIndex: newIndex,
        isLocal: isLocal,
      ),
    );
    if (!mounted) return;
    if (!result.success) {
      setState(() {
        _playlist = playlist;
        _rebuildIndices();
      });
      if (result.blocked) {
        context.showWarningAlert(result.message);
      } else {
        context.showErrorAlert(result.message);
      }
    }
  }

  Future<void> _removeTrackFromCurrentPlaylist(GenericSong song) async {
    final playlist = _playlist;
    if (playlist == null) return;
    final isLocal = _localPlaylists.isLocalPlaylistId(playlist.id);

    final cleanSongId =
        song.id.contains(':') ? song.id.split(':').last : song.id;
    final currentSongs = List<PlaylistItem>.from(playlist.songs ?? const []);

    PlaylistItem? targetItem;
    for (final s in currentSongs) {
      final sClean = s.id.contains(':') ? s.id.split(':').last : s.id;
      if (s.id == song.id || sClean == cleanSongId) {
        targetItem = s;
        break;
      }
    }

    currentSongs.removeWhere((s) {
      final sClean = s.id.contains(':') ? s.id.split(':').last : s.id;
      return s.id == song.id || sClean == cleanSongId;
    });

    // Optimistically update UI immediately
    setState(() {
      _playlist = playlist.copyWith(
        songs: currentSongs,
        total: (playlist.total != null && playlist.total! > 0)
            ? playlist.total! - 1
            : currentSongs.length,
        durationSecs:
            currentSongs.fold<int>(0, (acc, s) => acc + s.durationSecs),
      );
      _rebuildIndices();
    });

    final targetUid = targetItem?.uid;
    final isUid =
        targetUid != null && RegExp(r'^[0-9a-fA-F]{16}$').hasMatch(targetUid);
    final trackIdOrUid = isUid ? targetUid : song.id;

    final result = await context.read<LibraryWriteCoordinator>().execute(
      RemovePlaylistItemsMutation(
        playlistId: playlist.id,
        source: playlist.source,
        trackIds: [song.id],
        uidsOrIds: [trackIdOrUid],
        isLocal: isLocal,
      ),
    );
    if (!mounted) return;
    if (result.success) {
      context.showSuccessAlert(context.l10n.menuRemovedFrom(playlist.title));
    } else {
      setState(() {
        _playlist = playlist;
        _rebuildIndices();
      });
      if (result.blocked) {
        context.showWarningAlert(result.message);
      } else {
        context.showErrorAlert(result.message);
      }
    }
  }

  void _handleTrackTap(int rowIndex) {
    if (rowIndex < 0 || rowIndex >= _sortedIndices.length) return;
    final sourceIndex = _sortedIndices[rowIndex];
    final keyboard = HardwareKeyboard.instance;
    final isCtrlOrMeta = isApplePlatform
        ? keyboard.isMetaPressed
        : keyboard.isControlPressed;
    final isShift = keyboard.isShiftPressed;

    if (isCtrlOrMeta) {
      setState(() {
        if (!_selectedSourceIndices.add(sourceIndex)) {
          _selectedSourceIndices.remove(sourceIndex);
        }
        _lastSelectedVisualIndex = rowIndex;
      });
      return;
    }

    if (isShift) {
      final anchor = _lastSelectedVisualIndex ?? rowIndex;
      final start = min(anchor, rowIndex);
      final end = max(anchor, rowIndex);
      setState(() {
        for (var i = start; i <= end; i++) {
          if (i >= 0 && i < _sortedIndices.length) {
            _selectedSourceIndices.add(_sortedIndices[i]);
          }
        }
      });
      return;
    }

    if (_selectedSourceIndices.isNotEmpty) {
      setState(() {
        _selectedSourceIndices.clear();
        _lastSelectedVisualIndex = null;
      });
    }
    _playQueueAt(rowIndex);
  }

  Future<void> _handleTrackRowContextMenu(
    BuildContext anchorContext,
    GenericSong song,
    int rowIndex,
    Offset? globalPosition,
  ) {
    if (rowIndex < 0 || rowIndex >= _sortedIndices.length) {
      return _showSongContextMenu(
        song,
        anchorContext: anchorContext,
        globalPosition: globalPosition,
      );
    }
    final sourceIndex = _sortedIndices[rowIndex];
    if (_selectedSourceIndices.length > 1 &&
        _selectedSourceIndices.contains(sourceIndex)) {
      return _showMultiTrackContextMenu(
        anchorContext: anchorContext,
        globalPosition: globalPosition,
      );
    }
    if (_selectedSourceIndices.isNotEmpty &&
        !_selectedSourceIndices.contains(sourceIndex)) {
      setState(() {
        _selectedSourceIndices.clear();
        _lastSelectedVisualIndex = null;
      });
    }
    return _showSongContextMenu(
      song,
      anchorContext: anchorContext,
      globalPosition: globalPosition,
    );
  }

  Future<void> _showMultiTrackContextMenu({
    BuildContext? anchorContext,
    Offset? globalPosition,
  }) async {
    final selectedSongs = <GenericSong>[];
    final selectedItems = <PlaylistItem>[];
    for (final srcIdx in _sortedIndices) {
      if (!_selectedSourceIndices.contains(srcIdx)) continue;
      if (srcIdx >= 0 && srcIdx < _cachedSongsList.length) {
        selectedSongs.add(_cachedSongsList[srcIdx]);
      }
      if (srcIdx >= 0 && srcIdx < _cachedItems.length) {
        final item = _cachedItems[srcIdx];
        if (item is PlaylistItem) selectedItems.add(item);
      }
    }
    if (selectedSongs.isEmpty) return;

    final isPlaylist =
        widget.type == SharedListType.playlist && !isLikedSongsPlaylistId(widget.id);
    final perms = isPlaylist
        ? _effectivePlaylistPermissions().applyWriteGate(
            _metadataManager.allowWriting,
          )
        : null;
    final canRemove = isPlaylist && (perms?.canRemoveTracks ?? false);
    final count = selectedSongs.length;

    final actions = <ContextMenuAction>[
      // 1. Queue
      ContextMenuAction(
        id: 'multi-play-next',
        label: context.l10n.menuPlayNextCount(count),
        icon: Icons.queue_play_next_rounded,
        onSelected: (_) async {
          await context.read<PlaybackCoordinator>().playNext(selectedSongs);
          if (!mounted) return;
          context.showSuccessAlert(context.l10n.menuPlayingNextMultiple(count));
        },
      ),
      ContextMenuAction(
        id: 'multi-add-queue',
        label: context.l10n.menuAddToQueueCount(count),
        icon: Icons.queue_music,
        onSelected: (_) => _appendTracksToQueue(
          selectedSongs,
          contextType: widget.type == SharedListType.playlist
              ? 'playlist'
              : 'album',
          contextName: _playlist?.title ?? _album?.title ?? '',
          contextSource: _playlist?.source ?? _album?.source,
        ),
      ),
      // 2. Library & Downloads
      ContextMenuAction(
        id: 'multi-add-playlist',
        label: context.l10n.menuAddTracksToPlaylist(count),
        icon: Icons.playlist_add,
        dividerBefore: true,
        onSelected: (_) => PlaylistPickerDialog.show(
          context,
          tracks: selectedSongs,
          title: context.l10n.menuAddTracksToPlaylist(count),
        ),
      ),
      ContextMenuAction(
        id: 'multi-like',
        label: context.l10n.menuAddToLikesCount(count),
        icon: Icons.favorite_border,
        onSelected: (_) async {
          final coordinator = context.read<LibraryWriteCoordinator>();
          var added = 0;
          for (final song in selectedSongs) {
            if (_metadataManager.isTrackLiked(song.id, source: song.source)) {
              continue;
            }
            final res = await coordinator.execute(
              LikeTrackMutation(track: song, liked: true),
            );
            if (res.success) added++;
          }
          if (!mounted) return;
          context.showSuccessAlert(context.l10n.menuAddToLikesCount(added));
        },
      ),
      ContextMenuAction(
        id: 'multi-download',
        label: context.l10n.menuDownloadAudioCount(count),
        icon: Icons.download_outlined,
        onSelected: (_) async {
          final player =
              context.read<global_audio_player.WispAudioHandler>();
          final results = await player.downloadTracks(selectedSongs);
          if (!mounted) return;
          final queued = results[QueueDownloadResult.queued] ?? 0;
          context.showSuccessAlert(context.l10n.menuQueuedTracksForDownload(queued));
        },
      ),
      // 3. Remove & Clear Selection
      if (canRemove)
        ContextMenuAction(
          id: 'multi-remove',
          label: context.l10n.menuRemoveFromPlaylistCount(count),
          icon: Icons.playlist_remove,
          destructive: true,
          dividerBefore: true,
          onSelected: (_) async {
            final pl = _playlist;
            if (pl == null) return;
            final trackIds = selectedSongs.map((s) => s.id).toList();
            final uidsOrIds = selectedItems.length == selectedSongs.length
                ? selectedItems
                    .map((item) =>
                        (item.uid != null &&
                                RegExp(r'^[0-9a-fA-F]{16}$')
                                    .hasMatch(item.uid!))
                            ? item.uid!
                            : item.id)
                    .toList()
                : trackIds;
            final res = await context.read<LibraryWriteCoordinator>().execute(
              RemovePlaylistItemsMutation(
                playlistId: pl.id,
                source: pl.source,
                trackIds: trackIds,
                uidsOrIds: uidsOrIds,
                isLocal: _localPlaylists.isLocalPlaylistId(pl.id),
              ),
            );
            if (!mounted) return;
            if (res.success) {
              final idSet = trackIds.toSet();
              final next = List<PlaylistItem>.from(pl.songs ?? const [])
                ..removeWhere((item) => idSet.contains(item.id));
              setState(() {
                _playlist = pl.copyWith(songs: next);
                _selectedSourceIndices.clear();
                _lastSelectedVisualIndex = null;
                _rebuildIndices();
              });
              context.showSuccessAlert(res.message);
            } else {
              context.showErrorAlert(res.message);
            }
          },
        ),
      ContextMenuAction(
        id: 'multi-clear',
        label: context.l10n.menuClearSelection,
        icon: Icons.deselect_outlined,
        dividerBefore: !canRemove,
        onSelected: (_) {
          setState(() {
            _selectedSourceIndices.clear();
            _lastSelectedVisualIndex = null;
          });
        },
      ),
    ];

    await showAdaptiveContextMenu(
      context: context,
      actions: actions,
      anchorRect: _anchorRectFromContext(anchorContext),
      globalPosition: globalPosition,
    );
  }

  void _showShareDialog() {
    final effectiveSource =
        _playlist?.source ??
        _album?.source ??
        widget.source ??
        context.read<MetadataManager>().activeCartridgeId;
    final typePath = widget.type == SharedListType.playlist
        ? 'playlist'
        : 'album';
    EntityContextMenus.copyShareUrl(
      context,
      source: effectiveSource,
      type: typePath,
      id: widget.id,
    );
  }

  void _showEditDialog() {
    if (widget.type == SharedListType.playlist && _playlist != null) {
      PlaylistFolderModals.showEditPlaylistDetailsDialog(
        context,
        _playlist!,
        permissions: _effectivePlaylistPermissions(),
      );
      return;
    }
    context.showWarningAlert(context.l10n.listEditNotAvailable);
  }
}

class ListDetailView extends StatelessWidget {
  final String id;
  final String type;
  final String? source;

  const ListDetailView({
    super.key,
    required this.id,
    required this.type,
    this.source,
  });

  @override
  Widget build(BuildContext context) {
    final listType = type.toLowerCase() == 'album'
        ? SharedListType.album
        : SharedListType.playlist;

    return SharedListDetailView(
      key: ValueKey('$listType-$id'),
      id: id,
      type: listType,
      source: source,
    );
  }
}

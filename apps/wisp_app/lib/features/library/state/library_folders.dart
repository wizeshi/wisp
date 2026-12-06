// Copyright © 2026 wizeshi

/// Playlist folder state + sorting preferences
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/cache/folder_thumbnail_store.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';

enum LibrarySortMode { recent, recentlyAdded, alphabetical }

class LibraryFolderGroup {
  final PlaylistFolder folder;
  final List<GenericPlaylist> playlists;

  const LibraryFolderGroup({required this.folder, required this.playlists});
}

class LibraryPlaylistGroups {
  final List<LibraryFolderGroup> folders;
  final List<GenericPlaylist> unassigned;

  const LibraryPlaylistGroups({
    required this.folders,
    required this.unassigned,
  });
}

class LibraryFolderState extends ChangeNotifier {
  static const String _prefsFolders = 'library_folders';
  static const String _prefsAssignments = 'library_folder_assignments';
  static const String _prefsPlaylistOrder = 'library_custom_playlist_order';
  static const String _prefsFolderOrder = 'library_custom_folder_order';
  static const String _prefsLastPlayed = 'library_playlist_last_played';
  static const String _prefsSortMode = 'library_sort_mode';
  static const String _prefsCollapsedFolders = 'library_collapsed_folders';

  final List<PlaylistFolder> _folders = [];
  final Map<String, String?> _playlistFolderIds = {};
  final List<String> _customPlaylistOrder = [];
  final List<String> _customFolderOrder = [];
  final Map<String, DateTime> _playlistLastPlayed = {};
  final List<String> _originalPlaylistOrder = [];
  final List<String> _originalFolderOrder = [];
  final Set<String> _collapsedFolderIds = {};

  LibrarySortMode _sortMode = LibrarySortMode.recent;
  bool _initialized = false;

  LibraryFolderState() {
    _loadPrefs();
  }

  List<PlaylistFolder> get folders => List.unmodifiable(_folders);
  LibrarySortMode get sortMode => _sortMode;
  bool isFolderCollapsed(String folderId) =>
      _collapsedFolderIds.contains(folderId);

  bool get isCustomSort => false;

  List<GenericPlaylist> sortPlaylists(List<GenericPlaylist> playlists) {
    return _orderPlaylists(playlists);
  }

  List<PlaylistFolder> sortFolders(
    Map<String, List<GenericPlaylist>> assigned,
  ) {
    return _orderFolders(assigned);
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();

    final foldersJson = prefs.getString(_prefsFolders);
    if (foldersJson != null) {
      final list = json.decode(foldersJson) as List;
      _folders
        ..clear()
        ..addAll(
          list.map((e) => PlaylistFolder.fromJson(e as Map<String, dynamic>)),
        );
    }

    final assignmentsJson = prefs.getString(_prefsAssignments);
    if (assignmentsJson != null) {
      final map = json.decode(assignmentsJson) as Map<String, dynamic>;
      _playlistFolderIds
        ..clear()
        ..addAll(map.map((key, value) => MapEntry(key, value as String?)));
    }

    final playlistOrderJson = prefs.getString(_prefsPlaylistOrder);
    if (playlistOrderJson != null) {
      final list = json.decode(playlistOrderJson) as List;
      _customPlaylistOrder
        ..clear()
        ..addAll(list.map((e) => e.toString()));
    }

    final folderOrderJson = prefs.getString(_prefsFolderOrder);
    if (folderOrderJson != null) {
      final list = json.decode(folderOrderJson) as List;
      _customFolderOrder
        ..clear()
        ..addAll(list.map((e) => e.toString()));
    }

    final lastPlayedJson = prefs.getString(_prefsLastPlayed);
    if (lastPlayedJson != null) {
      final map = json.decode(lastPlayedJson) as Map<String, dynamic>;
      _playlistLastPlayed
        ..clear()
        ..addAll(
          map.map(
            (key, value) => MapEntry(key, DateTime.parse(value as String)),
          ),
        );
    }

    final collapsedJson = prefs.getString(_prefsCollapsedFolders);
    if (collapsedJson != null) {
      final list = json.decode(collapsedJson) as List;
      _collapsedFolderIds
        ..clear()
        ..addAll(list.map((e) => e.toString()));
    }

    final sortModeRaw = prefs.getString(_prefsSortMode);
    if (sortModeRaw != null) {
      _sortMode = LibrarySortMode.values.firstWhere(
        (e) => e.name == sortModeRaw,
        orElse: () => LibrarySortMode.recent,
      );
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> _savePrefs({Set<String>? keys}) async {
    if (!_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final dirty = keys;
    bool shouldWrite(String key) => dirty == null || dirty.contains(key);

    if (shouldWrite(_prefsFolders)) {
      await prefs.setString(
        _prefsFolders,
        json.encode(_folders.map((f) => f.toJson()).toList()),
      );
    }
    if (shouldWrite(_prefsAssignments)) {
      await prefs.setString(_prefsAssignments, json.encode(_playlistFolderIds));
    }
    if (shouldWrite(_prefsPlaylistOrder)) {
      await prefs.setString(
        _prefsPlaylistOrder,
        json.encode(_customPlaylistOrder),
      );
    }
    if (shouldWrite(_prefsFolderOrder)) {
      await prefs.setString(_prefsFolderOrder, json.encode(_customFolderOrder));
    }
    if (shouldWrite(_prefsLastPlayed)) {
      await prefs.setString(
        _prefsLastPlayed,
        json.encode(
          _playlistLastPlayed.map(
            (key, value) => MapEntry(key, value.toIso8601String()),
          ),
        ),
      );
    }
    if (shouldWrite(_prefsCollapsedFolders)) {
      await prefs.setString(
        _prefsCollapsedFolders,
        json.encode(_collapsedFolderIds.toList()),
      );
    }
    if (shouldWrite(_prefsSortMode)) {
      await prefs.setString(_prefsSortMode, _sortMode.name);
    }
  }

  void syncPlaylists(List<GenericPlaylist> playlists) {
    _originalPlaylistOrder
      ..clear()
      ..addAll(
        playlists.where((p) => !isLikedSongsPlaylistId(p.id)).map((p) => p.id),
      );

    final playlistIds = playlists
        .where((p) => !isLikedSongsPlaylistId(p.id))
        .map((p) => p.id)
        .toSet();

    _customPlaylistOrder.removeWhere((id) => !playlistIds.contains(id));
    for (final id in _originalPlaylistOrder) {
      if (!_customPlaylistOrder.contains(id)) {
        _customPlaylistOrder.add(id);
      }
    }

    _playlistFolderIds.removeWhere((key, value) => !playlistIds.contains(key));
    _playlistLastPlayed.removeWhere((key, value) => !playlistIds.contains(key));

    notifyListeners();
    _savePrefs(
      keys: const {_prefsPlaylistOrder, _prefsAssignments, _prefsLastPlayed},
    );
  }

  PlaylistFolder? getFolderById(String folderId) {
    try {
      return _folders.firstWhere((folder) => folder.id == folderId);
    } catch (_) {
      return null;
    }
  }

  PlaylistFolder? folderForPlaylist(String playlistId) {
    final folderId = _playlistFolderIds[playlistId];
    if (folderId == null) return null;
    return getFolderById(folderId);
  }

  String? folderIdForPlaylist(String playlistId) =>
      _playlistFolderIds[playlistId];

  DateTime? lastPlayedForPlaylist(String playlistId) =>
      _playlistLastPlayed[playlistId];

  Future<PlaylistFolder> createFolder({
    required String title,
    File? thumbnailFile,
  }) async {
    final id = _generateId();
    String? thumbnailPath;
    if (thumbnailFile != null) {
      thumbnailPath = await FolderThumbnailStore.instance.saveThumbnail(
        thumbnailFile,
        preferredName: id,
      );
    }

    final folder = PlaylistFolder(
      id: id,
      title: title.trim(),
      thumbnailPath: thumbnailPath,
      createdAt: DateTime.now(),
    );

    _folders.add(folder);
    if (!_customFolderOrder.contains(id)) {
      _customFolderOrder.add(id);
    }

    notifyListeners();
    await _savePrefs(keys: const {_prefsFolders, _prefsFolderOrder});
    return folder;
  }

  Future<void> renameFolder(String folderId, String title) async {
    final index = _folders.indexWhere((f) => f.id == folderId);
    if (index < 0) return;
    _folders[index] = _folders[index].copyWith(title: title.trim());
    notifyListeners();
    await _savePrefs(keys: const {_prefsFolders});
  }

  Future<void> deleteFolder(String folderId) async {
    final index = _folders.indexWhere((f) => f.id == folderId);
    if (index < 0) return;
    final folder = _folders.removeAt(index);
    _customFolderOrder.remove(folderId);
    _collapsedFolderIds.remove(folderId);

    for (final entry in _playlistFolderIds.entries.toList()) {
      if (entry.value == folderId) {
        _playlistFolderIds[entry.key] = null;
      }
    }

    await FolderThumbnailStore.instance.deleteThumbnail(folder.thumbnailPath);
    notifyListeners();
    await _savePrefs(
      keys: const {
        _prefsFolders,
        _prefsFolderOrder,
        _prefsCollapsedFolders,
        _prefsAssignments,
      },
    );
  }

  Future<void> changeFolderThumbnail(String folderId, File file) async {
    final index = _folders.indexWhere((f) => f.id == folderId);
    if (index < 0) return;
    final old = _folders[index];
    final newPath = await FolderThumbnailStore.instance.saveThumbnail(
      file,
      preferredName: folderId,
    );
    await FolderThumbnailStore.instance.deleteThumbnail(old.thumbnailPath);
    _folders[index] = old.copyWith(thumbnailPath: newPath);
    notifyListeners();
    await _savePrefs(keys: const {_prefsFolders});
  }

  Future<void> clearFolderThumbnail(String folderId) async {
    final index = _folders.indexWhere((f) => f.id == folderId);
    if (index < 0) return;
    final old = _folders[index];
    await FolderThumbnailStore.instance.deleteThumbnail(old.thumbnailPath);
    _folders[index] = old.copyWith(thumbnailPath: null);
    notifyListeners();
    await _savePrefs(keys: const {_prefsFolders});
  }

  Future<void> assignPlaylistToFolder(
    String playlistId,
    String? folderId,
  ) async {
    if (isLikedSongsPlaylistId(playlistId)) return;
    _playlistFolderIds[playlistId] = folderId;
    notifyListeners();
    await _savePrefs(keys: const {_prefsAssignments});
  }

  Future<void> batchAssignPlaylistsToFolders(
    Map<String, String> assignments,
  ) async {
    var changed = false;
    for (final entry in assignments.entries) {
      if (isLikedSongsPlaylistId(entry.key)) continue;
      if (_playlistFolderIds[entry.key] != entry.value) {
        _playlistFolderIds[entry.key] = entry.value;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      await _savePrefs(keys: const {_prefsAssignments});
    }
  }

  Future<void> syncRemoteAssignments({
    required Map<String, String> remoteAssignments,
    required Set<String> remotePlaylistIds,
  }) async {
    var changed = false;
    for (final playlistId in remotePlaylistIds) {
      if (isLikedSongsPlaylistId(playlistId)) continue;
      final targetFolderId = remoteAssignments[playlistId];
      if (_playlistFolderIds[playlistId] != targetFolderId) {
        _playlistFolderIds[playlistId] = targetFolderId;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      await _savePrefs(keys: const {_prefsAssignments});
    }
  }

  DateTime? lastPlayedForItem(String id) => _playlistLastPlayed[id];

  Future<void> markItemPlayed(String id) async {
    _playlistLastPlayed[id] = DateTime.now();
    notifyListeners();
    await _savePrefs(keys: const {_prefsLastPlayed});
  }

  Future<void> markPlaylistPlayed(String playlistId) =>
      markItemPlayed(playlistId);

  Future<void> setSortMode(LibrarySortMode mode) async {
    if (_sortMode == mode) return;
    _sortMode = mode;
    notifyListeners();
    await _savePrefs(keys: const {_prefsSortMode});
  }

  Future<void> movePlaylistBefore(String draggedId, String targetId) async {
    if (isLikedSongsPlaylistId(draggedId) || isLikedSongsPlaylistId(targetId)) {
      return;
    }
    if (draggedId == targetId) return;
    _customPlaylistOrder.remove(draggedId);
    final targetIndex = _customPlaylistOrder.indexOf(targetId);
    if (targetIndex >= 0) {
      _customPlaylistOrder.insert(targetIndex, draggedId);
    } else {
      _customPlaylistOrder.add(draggedId);
    }
    notifyListeners();
    await _savePrefs(keys: const {_prefsPlaylistOrder});
  }

  Future<void> moveFolderBefore(String draggedId, String targetId) async {
    if (draggedId == targetId) return;
    _customFolderOrder.remove(draggedId);
    final targetIndex = _customFolderOrder.indexOf(targetId);
    if (targetIndex >= 0) {
      _customFolderOrder.insert(targetIndex, draggedId);
    } else {
      _customFolderOrder.add(draggedId);
    }

    final draggedPlaylists = _customPlaylistOrder
        .where((id) => _playlistFolderIds[id] == draggedId)
        .toList();
    if (draggedPlaylists.isNotEmpty) {
      _customPlaylistOrder.removeWhere(draggedPlaylists.contains);
      final targetPlaylistIndex = _customPlaylistOrder.indexWhere(
        (id) => _playlistFolderIds[id] == targetId,
      );
      final insertIndex = targetPlaylistIndex >= 0
          ? targetPlaylistIndex
          : _customPlaylistOrder.length;
      _customPlaylistOrder.insertAll(insertIndex, draggedPlaylists);
    }
    notifyListeners();
    await _savePrefs(keys: const {_prefsFolderOrder, _prefsPlaylistOrder});
  }

  Future<void> moveFolderBeforePlaylist(
    String folderId,
    String targetPlaylistId,
  ) async {
    if (isLikedSongsPlaylistId(targetPlaylistId)) return;
    if (_playlistFolderIds[targetPlaylistId] == folderId) return;

    final folderPlaylists = _customPlaylistOrder
        .where((id) => _playlistFolderIds[id] == folderId)
        .toList();
    if (folderPlaylists.isEmpty) return;

    _customPlaylistOrder.removeWhere(folderPlaylists.contains);
    final targetIndex = _customPlaylistOrder.indexOf(targetPlaylistId);
    final insertIndex = targetIndex >= 0
        ? targetIndex
        : _customPlaylistOrder.length;
    _customPlaylistOrder.insertAll(insertIndex, folderPlaylists);
    notifyListeners();
    await _savePrefs(keys: const {_prefsPlaylistOrder});
  }

  /// Import remote folders (e.g. from Spotify). Adds any folders that don't
  /// yet exist locally. Uses the remote id as the local `PlaylistFolder.id`.
  Future<void> importRemoteFolders(List<PlaylistFolder> remoteFolders) async {
    _originalFolderOrder
      ..clear()
      ..addAll(remoteFolders.map((f) => f.id));

    var changed = false;
    for (final folder in remoteFolders) {
      final index = _folders.indexWhere((f) => f.id == folder.id);
      if (index < 0) {
        _folders.add(folder);
        if (!_customFolderOrder.contains(folder.id)) {
          _customFolderOrder.add(folder.id);
        }
        changed = true;
      } else {
        final existing = _folders[index];
        if (existing.isPinned != folder.isPinned ||
            existing.title != folder.title) {
          _folders[index] = existing.copyWith(
            title: folder.title,
            isPinned: folder.isPinned,
          );
          changed = true;
        }
      }
    }
    if (changed) {
      notifyListeners();
      await _savePrefs(keys: const {_prefsFolders, _prefsFolderOrder});
    }
  }

  /// Toggle or set folder pinned state. Optimistically updates locally and
  /// calls Spotify API if metadataManager is provided, reverting on failure.
  Future<bool> toggleFolderPin(
    String folderId, {
    bool? pinned,
    MetadataManager? metadataManager,
  }) async {
    final index = _folders.indexWhere((f) => f.id == folderId);
    if (index < 0) return false;

    final original = _folders[index];
    final targetPinned = pinned ?? !original.isPinned;
    if (targetPinned == original.isPinned) return true;

    _folders[index] = original.copyWith(isPinned: targetPinned);
    notifyListeners();
    await _savePrefs(keys: const {_prefsFolders});

    if (metadataManager != null && metadataManager.isAuthenticated) {
      try {
        final uri = folderId;
        if (targetPinned) {
          await metadataManager.pinLibraryItem(uri: uri);
        } else {
          await metadataManager.unpinLibraryItem(uri: uri);
        }
        await metadataManager.evictLibraryCache();
      } catch (_) {
        final revertIndex = _folders.indexWhere((f) => f.id == folderId);
        if (revertIndex >= 0) {
          _folders[revertIndex] = original;
          notifyListeners();
          await _savePrefs(keys: const {_prefsFolders});
        }
        return false;
      }
    }
    return true;
  }

  Future<void> movePlaylistIntoFolder(
    String playlistId,
    String? folderId,
  ) async {
    if (isLikedSongsPlaylistId(playlistId)) return;
    _playlistFolderIds[playlistId] = folderId;
    _movePlaylistToGroupEnd(playlistId, folderId);
    notifyListeners();
    await _savePrefs(keys: const {_prefsAssignments, _prefsPlaylistOrder});
  }

  Future<void> setFolderCollapsed(String folderId, bool collapsed) async {
    final currentlyCollapsed = _collapsedFolderIds.contains(folderId);
    if (currentlyCollapsed == collapsed) return;
    if (collapsed) {
      _collapsedFolderIds.add(folderId);
    } else {
      _collapsedFolderIds.remove(folderId);
    }
    notifyListeners();
    await _savePrefs(keys: const {_prefsCollapsedFolders});
  }

  Future<void> toggleFolderCollapsed(String folderId) async {
    if (_collapsedFolderIds.contains(folderId)) {
      _collapsedFolderIds.remove(folderId);
    } else {
      _collapsedFolderIds.add(folderId);
    }
    notifyListeners();
    await _savePrefs(keys: const {_prefsCollapsedFolders});
  }

  LibraryPlaylistGroups buildPlaylistGroups(List<GenericPlaylist> playlists) {
    final folderMap = <String, PlaylistFolder>{
      for (final folder in _folders) folder.id: folder,
    };
    final assigned = <String, List<GenericPlaylist>>{};
    final unassigned = <GenericPlaylist>[];

    for (final playlist in playlists) {
      if (isLikedSongsPlaylistId(playlist.id)) {
        continue;
      }
      final folderId = _playlistFolderIds[playlist.id];
      if (folderId != null && folderMap.containsKey(folderId)) {
        assigned.putIfAbsent(folderId, () => []).add(playlist);
      } else {
        unassigned.add(playlist);
      }
    }

    final orderedFolders = _orderFolders(assigned);
    final folderGroups = <LibraryFolderGroup>[];
    for (final folder in orderedFolders) {
      final list = assigned[folder.id] ?? [];
      folderGroups.add(
        LibraryFolderGroup(folder: folder, playlists: _orderPlaylists(list)),
      );
    }

    return LibraryPlaylistGroups(
      folders: folderGroups,
      unassigned: _orderPlaylists(unassigned),
    );
  }

  List<PlaylistFolder> _orderFolders(
    Map<String, List<GenericPlaylist>> assigned,
  ) {
    final folderOrderIndex = <String, int>{};
    for (var i = 0; i < _originalFolderOrder.length; i++) {
      folderOrderIndex[_originalFolderOrder[i]] = i;
    }

    final folders = List<PlaylistFolder>.from(_folders);
    folders.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      if (a.isPinned && b.isPinned) {
        final aIdx = folderOrderIndex[a.id] ?? 999999;
        final bIdx = folderOrderIndex[b.id] ?? 999999;
        return aIdx.compareTo(bIdx);
      }

      switch (_sortMode) {
        case LibrarySortMode.recent:
          final aTime = _folderLastPlayed(assigned[a.id]);
          final bTime = _folderLastPlayed(assigned[b.id]);
          if (aTime != null && bTime != null) {
            final cmp = bTime.compareTo(aTime);
            if (cmp != 0) return cmp;
          } else if (aTime != null) {
            return -1;
          } else if (bTime != null) {
            return 1;
          }
          final aIdx = folderOrderIndex[a.id] ?? 999999;
          final bIdx = folderOrderIndex[b.id] ?? 999999;
          if (aIdx != bIdx) return aIdx.compareTo(bIdx);
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());

        case LibrarySortMode.recentlyAdded:
          final aIdx = folderOrderIndex[a.id] ?? 999999;
          final bIdx = folderOrderIndex[b.id] ?? 999999;
          if (aIdx != bIdx) return aIdx.compareTo(bIdx);
          return b.createdAt.compareTo(a.createdAt);

        case LibrarySortMode.alphabetical:
          final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
          if (cmp != 0) return cmp;
          final aIdx = folderOrderIndex[a.id] ?? 999999;
          final bIdx = folderOrderIndex[b.id] ?? 999999;
          return aIdx.compareTo(bIdx);
      }
    });
    return folders;
  }

  List<GenericPlaylist> _orderPlaylists(List<GenericPlaylist> playlists) {
    switch (_sortMode) {
      case LibrarySortMode.recent:
        return _orderByRecentlyPlayed(playlists);
      case LibrarySortMode.recentlyAdded:
        return _orderByRecentlyAdded(playlists);
      case LibrarySortMode.alphabetical:
        return _orderByAlphabetical(playlists);
    }
  }

  List<GenericPlaylist> _orderByAlphabetical(List<GenericPlaylist> playlists) {
    final orderIndex = <String, int>{};
    for (var i = 0; i < _originalPlaylistOrder.length; i++) {
      orderIndex[_originalPlaylistOrder[i]] = i;
    }
    final sorted = List<GenericPlaylist>.from(playlists);
    sorted.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      if (a.isPinned && b.isPinned) {
        final aIndex = orderIndex[a.id] ?? 999999;
        final bIndex = orderIndex[b.id] ?? 999999;
        return aIndex.compareTo(bIndex);
      }
      final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      if (cmp != 0) return cmp;
      final aIndex = orderIndex[a.id] ?? 999999;
      final bIndex = orderIndex[b.id] ?? 999999;
      return aIndex.compareTo(bIndex);
    });
    return sorted;
  }

  List<GenericPlaylist> _orderByRecentlyAdded(List<GenericPlaylist> playlists) {
    return _orderByOriginal(playlists);
  }

  List<GenericPlaylist> _orderByOriginal(List<GenericPlaylist> playlists) {
    final orderIndex = <String, int>{};
    for (var i = 0; i < _originalPlaylistOrder.length; i++) {
      orderIndex[_originalPlaylistOrder[i]] = i;
    }
    final sorted = List<GenericPlaylist>.from(playlists);
    sorted.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      final aIndex = orderIndex[a.id] ?? 999999;
      final bIndex = orderIndex[b.id] ?? 999999;
      return aIndex.compareTo(bIndex);
    });
    return sorted;
  }

  List<GenericPlaylist> _orderByRecentlyPlayed(
    List<GenericPlaylist> playlists,
  ) {
    final orderIndex = <String, int>{};
    for (var i = 0; i < _originalPlaylistOrder.length; i++) {
      orderIndex[_originalPlaylistOrder[i]] = i;
    }

    final sorted = List<GenericPlaylist>.from(playlists);
    sorted.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      if (a.isPinned && b.isPinned) {
        final aIndex = orderIndex[a.id] ?? 999999;
        final bIndex = orderIndex[b.id] ?? 999999;
        return aIndex.compareTo(bIndex);
      }
      final aTime = _playlistLastPlayed[a.id];
      final bTime = _playlistLastPlayed[b.id];
      if (aTime != null && bTime != null) {
        final cmp = bTime.compareTo(aTime);
        if (cmp != 0) return cmp;
      } else if (aTime != null) {
        return -1;
      } else if (bTime != null) {
        return 1;
      }
      final aIndex = orderIndex[a.id] ?? 999999;
      final bIndex = orderIndex[b.id] ?? 999999;
      return aIndex.compareTo(bIndex);
    });
    return sorted;
  }

  DateTime? _folderLastPlayed(List<GenericPlaylist>? playlists) {
    if (playlists == null || playlists.isEmpty) return null;
    DateTime? latest;
    for (final playlist in playlists) {
      final time = _playlistLastPlayed[playlist.id];
      if (time == null) continue;
      if (latest == null || time.isAfter(latest)) {
        latest = time;
      }
    }
    return latest;
  }

  void _movePlaylistToGroupEnd(String playlistId, String? folderId) {
    _customPlaylistOrder.remove(playlistId);
    if (folderId == null) {
      _customPlaylistOrder.add(playlistId);
      return;
    }

    final playlistIdsInFolder = _playlistFolderIds.entries
        .where((entry) => entry.value == folderId)
        .map((e) => e.key)
        .toList();

    if (playlistIdsInFolder.isEmpty) {
      _customPlaylistOrder.add(playlistId);
      return;
    }

    var lastIndex = -1;
    for (final id in playlistIdsInFolder) {
      final idx = _customPlaylistOrder.indexOf(id);
      if (idx > lastIndex) lastIndex = idx;
    }

    if (lastIndex < 0 || lastIndex >= _customPlaylistOrder.length) {
      _customPlaylistOrder.add(playlistId);
    } else {
      _customPlaylistOrder.insert(lastIndex + 1, playlistId);
    }
  }

  String _generateId() {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return 'folder_$stamp';
  }
}

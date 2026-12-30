// Copyright © 2026 wizeshi

/// Local/mixed playlist store
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wisp/core/utils/json.dart';
import 'package:wisp/data/models/local_playlist.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/cache/folder_thumbnail_store.dart';

class LocalPlaylistState extends ChangeNotifier {
  static const String _prefsKey = 'local_playlists';
  static const String _prefsTrashKey = 'local_playlists_trash';
  static const String _prefsHiddenKey = 'local_hidden_cartridge_playlists';

  final Directory? _testingStorageDir;
  final List<LocalPlaylist> _playlists = [];
  final List<LocalPlaylist> _trashed = [];
  final Set<String> _hiddenCartridgePlaylistIds = {};
  LocalPlaylist? _lastDeleted;
  bool _initialized = false;
  File? _playlistsFile;
  File? _trashFile;
  bool _usePrefsFallback = false;
  Future<void>? _activeSave;
  bool _pendingSavePlaylists = false;
  bool _pendingSaveTrash = false;
  bool _pendingSaveHidden = false;

  LocalPlaylistState({Directory? storageDirectory})
      : _testingStorageDir = storageDirectory {
    _loadPrefs();
  }

  List<LocalPlaylist> get playlists => List.unmodifiable(_playlists);
  Set<String> get hiddenCartridgePlaylistIds =>
      Set.unmodifiable(_hiddenCartridgePlaylistIds);

  List<GenericPlaylist>? _cachedGenericPlaylists;

  @override
  void notifyListeners() {
    _cachedGenericPlaylists = null;
    super.notifyListeners();
  }

  List<GenericPlaylist> get genericPlaylists => _cachedGenericPlaylists ??=
      List<GenericPlaylist>.unmodifiable(_playlists.map(_toGenericPlaylist));

  bool isLocalPlaylistId(String id) => _playlists.any((p) => p.id == id);

  LocalPlaylist? getById(String id) {
    try {
      return _playlists.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  GenericPlaylist? getGenericPlaylist(String id) {
    final playlist = getById(id);
    if (playlist == null) return null;
    return _toGenericPlaylist(playlist);
  }

  Future<Directory?> _resolveStorageDirectory() async {
    if (_testingStorageDir != null) return _testingStorageDir;
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final dir = await _resolveStorageDirectory();
    if (dir != null) {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _playlistsFile = File('${dir.path}/local_playlists.json');
      _trashFile = File('${dir.path}/local_playlists_trash.json');
    } else {
      _usePrefsFallback = true;
    }

    var migratedPlaylists = false;
    var migratedTrash = false;

    Future<bool> rebasePlaylistList(List<LocalPlaylist> target) async {
      var migrated = false;
      for (var i = 0; i < target.length; i++) {
        final rawPath = target[i].thumbnailPath;
        if (rawPath != null && rawPath.isNotEmpty) {
          final portable = FolderThumbnailStore.instance.toPortableThumbnailPath(
            rawPath,
          );
          if (portable != rawPath) {
            migrated = true;
          }
          final resolved = await FolderThumbnailStore.instance
              .resolveThumbnailPath(rawPath);
          if (resolved != rawPath) {
            target[i] = target[i].copyWith(thumbnailPath: resolved);
          }
        }
      }
      return migrated;
    }

    if (!_usePrefsFallback && _playlistsFile != null && await _playlistsFile!.exists()) {
      final raw = await _playlistsFile!.readAsString();
      if (raw.trim().isNotEmpty) {
        final list = await JsonUtils.decode(raw) as List;
        _playlists
          ..clear()
          ..addAll(
            list.map((e) => LocalPlaylist.fromJson(e as Map<String, dynamic>)),
          );
      }
    } else {
      final raw = prefs.getString(_prefsKey);
      if (raw != null) {
        final list = await JsonUtils.decode(raw) as List;
        _playlists
          ..clear()
          ..addAll(
            list.map((e) => LocalPlaylist.fromJson(e as Map<String, dynamic>)),
          );
        if (!_usePrefsFallback) {
          migratedPlaylists = true;
          await prefs.remove(_prefsKey);
        }
      }
    }
    if (await rebasePlaylistList(_playlists)) {
      migratedPlaylists = true;
    }

    if (!_usePrefsFallback && _trashFile != null && await _trashFile!.exists()) {
      final trashRaw = await _trashFile!.readAsString();
      if (trashRaw.trim().isNotEmpty) {
        final list = await JsonUtils.decode(trashRaw) as List;
        _trashed
          ..clear()
          ..addAll(
            list.map((e) => LocalPlaylist.fromJson(e as Map<String, dynamic>)),
          );
      }
    } else {
      final trashRaw = prefs.getString(_prefsTrashKey);
      if (trashRaw != null) {
        final list = await JsonUtils.decode(trashRaw) as List;
        _trashed
          ..clear()
          ..addAll(
            list.map((e) => LocalPlaylist.fromJson(e as Map<String, dynamic>)),
          );
        if (!_usePrefsFallback) {
          migratedTrash = true;
          await prefs.remove(_prefsTrashKey);
        }
      }
    }
    if (await rebasePlaylistList(_trashed)) {
      migratedTrash = true;
    }

    final hiddenRaw = prefs.getString(_prefsHiddenKey);
    if (hiddenRaw != null) {
      final list = json.decode(hiddenRaw) as List;
      _hiddenCartridgePlaylistIds
        ..clear()
        ..addAll(list.map((e) => e.toString()));
    }
    _initialized = true;
    if (migratedPlaylists || migratedTrash) {
      await _savePrefs(
        savePlaylists: migratedPlaylists,
        saveTrash: migratedTrash,
        saveHidden: false,
      );
    }
    notifyListeners();
  }

  Future<void> _savePrefs({
    bool savePlaylists = true,
    bool saveTrash = true,
    bool saveHidden = true,
  }) async {
    if (!_initialized) return;
    _pendingSavePlaylists = _pendingSavePlaylists || savePlaylists;
    _pendingSaveTrash = _pendingSaveTrash || saveTrash;
    _pendingSaveHidden = _pendingSaveHidden || saveHidden;

    if (_activeSave != null) {
      await _activeSave;
      return;
    }

    Future<void> runSaves() async {
      final prefs = await SharedPreferences.getInstance();
      while (_pendingSavePlaylists || _pendingSaveTrash || _pendingSaveHidden) {
        final doPlaylists = _pendingSavePlaylists;
        final doTrash = _pendingSaveTrash;
        final doHidden = _pendingSaveHidden;
        _pendingSavePlaylists = false;
        _pendingSaveTrash = false;
        _pendingSaveHidden = false;

        if (doPlaylists) {
          final snapshot = _playlists.map((p) {
            final map = p.toJson();
            map['thumbnail_path'] = FolderThumbnailStore.instance
                .toPortableThumbnailPath(p.thumbnailPath);
            return map;
          }).toList(growable: false);
          final encoded = await JsonUtils.encode(
            snapshot,
            itemCountHint: snapshot.length,
          );
          if (!_usePrefsFallback && _playlistsFile != null) {
            await _playlistsFile!.writeAsString(encoded, flush: true);
          } else {
            await prefs.setString(_prefsKey, encoded);
          }
        }
        if (doTrash) {
          final snapshot = _trashed.map((p) {
            final map = p.toJson();
            map['thumbnail_path'] = FolderThumbnailStore.instance
                .toPortableThumbnailPath(p.thumbnailPath);
            return map;
          }).toList(growable: false);
          final encoded = await JsonUtils.encode(
            snapshot,
            itemCountHint: snapshot.length,
          );
          if (!_usePrefsFallback && _trashFile != null) {
            await _trashFile!.writeAsString(encoded, flush: true);
          } else {
            await prefs.setString(_prefsTrashKey, encoded);
          }
        }
        if (doHidden) {
          await prefs.setString(
            _prefsHiddenKey,
            json.encode(_hiddenCartridgePlaylistIds.toList()),
          );
        }
      }
    }

    final future = runSaves();
    _activeSave = future;
    try {
      await future;
    } finally {
      if (identical(_activeSave, future)) {
        _activeSave = null;
      }
    }
  }

  GenericPlaylist _toGenericPlaylist(LocalPlaylist playlist) {
    final durationSecs = playlist.tracks.fold<int>(
      0,
      (sum, item) => sum + item.durationSecs,
    );
    final thumbnailUrl = playlist.tracks.isNotEmpty
        ? playlist.tracks.first.thumbnailUrl
        : '';
    return GenericPlaylist(
      id: playlist.id,
      source: playlist.linkedSource ?? 'local',
      title: playlist.title,
      thumbnailUrl: playlist.thumbnailPath ?? thumbnailUrl,
      author: GenericSimpleUser(
        id: playlist.authorName.toLowerCase().replaceAll(' ', '_'),
        source: playlist.linkedSource ?? 'local',
        displayName: playlist.authorName,
      ),
      songs: playlist.tracks,
      durationSecs: durationSecs,
      total: playlist.tracks.length,
      hasMore: false,
    );
  }

  Future<LocalPlaylist> createPlaylist({
    required String title,
    String authorName = 'You',
    File? thumbnailFile,
  }) async {
    final now = DateTime.now();
    final id = 'local_${now.millisecondsSinceEpoch}';
    String? thumbnailPath;
    if (thumbnailFile != null) {
      thumbnailPath = await FolderThumbnailStore.instance.saveThumbnail(
        thumbnailFile,
        preferredName: id,
      );
    }
    final playlist = LocalPlaylist(
      id: id,
      title: title,
      authorName: authorName,
      tracks: const [],
      createdAt: now,
      updatedAt: now,
      thumbnailPath: thumbnailPath,
    );
    _playlists.add(playlist);
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String id, String title) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final updated = _playlists[index].copyWith(
      title: title,
      updatedAt: DateTime.now(),
    );
    _playlists[index] = updated;
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final hidCartridge =
        playlist.linkedId != null &&
        playlist.linkedId!.isNotEmpty &&
        _hiddenCartridgePlaylistIds.add(playlist.linkedId!);
    // Soft-delete: move to trash so it can be restored.
    _lastDeleted = playlist;
    _trashed.add(playlist);
    _playlists.removeAt(index);
    await _savePrefs(
      savePlaylists: true,
      saveTrash: true,
      saveHidden: hidCartridge,
    );
    notifyListeners();
  }

  /// Permanently delete a playlist that is currently in the trash.
  Future<void> permanentlyDeletePlaylist(String id) async {
    final index = _trashed.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _trashed[index];
    await FolderThumbnailStore.instance.deleteThumbnail(playlist.thumbnailPath);
    _trashed.removeAt(index);
    await _savePrefs(savePlaylists: false, saveTrash: true, saveHidden: false);
    notifyListeners();
  }

  /// Restore a trashed playlist back into the active playlists.
  Future<void> restorePlaylist(String id) async {
    final index = _trashed.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _trashed.removeAt(index);
    // If it was linked to a cartridge, make sure it's not hidden anymore.
    var unhid = false;
    if (playlist.linkedId != null && playlist.linkedId!.isNotEmpty) {
      unhid = _hiddenCartridgePlaylistIds.remove(playlist.linkedId!);
    }
    _playlists.add(playlist);
    // If the restored playlist was the last deleted, clear the marker.
    if (_lastDeleted?.id == id) _lastDeleted = null;
    await _savePrefs(savePlaylists: true, saveTrash: true, saveHidden: unhid);
    notifyListeners();
  }

  /// Undo the most recent delete operation (if available).
  Future<void> undoLastDelete() async {
    final playlist = _lastDeleted;
    if (playlist == null) return;
    final index = _trashed.indexWhere((p) => p.id == playlist.id);
    if (index < 0) {
      _lastDeleted = null;
      return;
    }
    _trashed.removeAt(index);
    var unhid = false;
    if (playlist.linkedId != null && playlist.linkedId!.isNotEmpty) {
      unhid = _hiddenCartridgePlaylistIds.remove(playlist.linkedId!);
    }
    _playlists.add(playlist);
    _lastDeleted = null;
    await _savePrefs(savePlaylists: true, saveTrash: true, saveHidden: unhid);
    notifyListeners();
  }

  /// Un-hide a cartridge playlist id that was previously hidden when deleting.
  /// Call this with the cartridge's playlist id (e.g. a Spotify playlist id).
  Future<void> unhideCartridgePlaylist(String cartridgeId) async {
    if (cartridgeId.isEmpty) return;
    final removed = _hiddenCartridgePlaylistIds.remove(cartridgeId);
    if (!removed) return;
    await _savePrefs(savePlaylists: false, saveTrash: false, saveHidden: true);
    notifyListeners();
  }

  List<LocalPlaylist> get trashedPlaylists => List.unmodifiable(_trashed);

  Future<LocalPlaylist> ensureLinkedFromCartridge(
    GenericPlaylist playlist,
  ) async {
    final existing = getById(playlist.id);
    if (existing != null) return existing;
    final unhid = _hiddenCartridgePlaylistIds.remove(playlist.id);
    final now = DateTime.now();
    final local = LocalPlaylist(
      id: playlist.id,
      title: playlist.title,
      authorName: playlist.author.displayName,
      tracks: List<PlaylistItem>.from(playlist.songs ?? const []),
      createdAt: now,
      updatedAt: now,
      linkedId: playlist.id,
      linkedSource: playlist.source,
    );
    _playlists.add(local);
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: unhid);
    notifyListeners();
    return local;
  }

  Future<void> linkToCartridge({
    required String id,
    required String cartridge,
    required String cartridgeId,
  }) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    _playlists[index] = _playlists[index].copyWith(
      linkedId: cartridgeId,
      linkedSource: cartridge,
      updatedAt: DateTime.now(),
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  Future<void> detachFromCartridge(String id) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    _playlists[index] = _playlists[index].copyWith(
      linkedId: null,
      linkedSource: null,
      updatedAt: DateTime.now(),
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  Future<void> updateThumbnail(String id, File imageFile) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final savedPath = await FolderThumbnailStore.instance.saveThumbnail(
      imageFile,
      preferredName: 'playlist_${playlist.id}',
    );
    if (savedPath == null) return;
    if (playlist.thumbnailPath != null && playlist.thumbnailPath!.isNotEmpty) {
      await FolderThumbnailStore.instance.deleteThumbnail(
        playlist.thumbnailPath,
      );
    }
    _playlists[index] = playlist.copyWith(
      thumbnailPath: savedPath,
      updatedAt: DateTime.now(),
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  bool hasTrack(String id, String trackId) {
    final playlist = getById(id);
    if (playlist == null) return false;
    final clean = trackId.contains(':') ? trackId.split(':').last : trackId;
    return playlist.tracks.any((t) {
      final tClean = t.id.contains(':') ? t.id.split(':').last : t.id;
      return t.id == trackId || tClean == clean;
    });
  }

  Future<void> addTrackFromSong(String id, GenericSong song) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final now = DateTime.now();
    final trackNumber = playlist.tracks.length + 1;
    final item = PlaylistItem(
      id: song.id,
      source: song.source,
      title: song.title,
      artists: song.artists,
      thumbnailUrl: song.thumbnailUrl,
      explicit: song.explicit,
      album: song.album,
      durationSecs: song.durationSecs,
      addedAt: now,
      trackNumber: trackNumber,
    );
    final updatedTracks = [...playlist.tracks, item];
    _playlists[index] = playlist.copyWith(
      tracks: updatedTracks,
      updatedAt: now,
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  Future<void> removeTrack(String id, String trackId) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final clean = trackId.contains(':') ? trackId.split(':').last : trackId;
    final updatedTracks = playlist.tracks.where((t) {
      final tClean = t.id.contains(':') ? t.id.split(':').last : t.id;
      return t.id != trackId && tClean != clean;
    }).toList();
    _playlists[index] = playlist.copyWith(
      tracks: updatedTracks,
      updatedAt: DateTime.now(),
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  Future<void> reorderTrack(String id, int oldIndex, int newIndex) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final tracks = List<PlaylistItem>.from(playlist.tracks);
    if (oldIndex < 0 ||
        oldIndex >= tracks.length ||
        newIndex < 0 ||
        newIndex >= tracks.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = tracks.removeAt(oldIndex);
    tracks.insert(newIndex, moved);
    _playlists[index] = playlist.copyWith(
      tracks: tracks,
      updatedAt: DateTime.now(),
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }

  Future<void> syncFromCartridge({
    required String id,
    required List<PlaylistItem> cartridgeTracks,
  }) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index < 0) return;
    final playlist = _playlists[index];
    final existingKeys = playlist.tracks
        .map((item) => '${item.source}:${item.id}')
        .toSet();
    final newTracks = <PlaylistItem>[];
    for (final item in cartridgeTracks) {
      final key = '${item.source}:${item.id}';
      if (!existingKeys.contains(key)) {
        newTracks.add(item);
      }
    }
    if (newTracks.isEmpty) return;
    final updatedTracks = [...playlist.tracks, ...newTracks];
    _playlists[index] = playlist.copyWith(
      tracks: updatedTracks,
      updatedAt: DateTime.now(),
    );
    await _savePrefs(savePlaylists: true, saveTrash: false, saveHidden: false);
    notifyListeners();
  }
}

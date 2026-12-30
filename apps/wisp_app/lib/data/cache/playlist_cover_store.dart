// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/folder_thumbnail_store.dart';

/// Manages local custom cover image overrides for ANY playlist (including
/// Liked Songs and non-owned playlists that cannot be edited remotely).
/// Reuses [FolderThumbnailStore] for safe local PNG storage.
class PlaylistCoverStore extends ChangeNotifier {
  PlaylistCoverStore._();
  static final PlaylistCoverStore instance = PlaylistCoverStore._();

  static const String _prefsKey = 'playlist_custom_covers_v1';

  final Map<String, String> _overrides = {};
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final resolved = await FolderThumbnailStore.instance
              .resolveThumbnailPath(entry.value?.toString());
          if (resolved != null && resolved.isNotEmpty) {
            _overrides[entry.key] = resolved;
          }
        }
      }
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final portable = <String, String>{};
      for (final entry in _overrides.entries) {
        final path =
            FolderThumbnailStore.instance.toPortableThumbnailPath(entry.value);
        if (path != null && path.isNotEmpty) {
          portable[entry.key] = path;
        }
      }
      await prefs.setString(_prefsKey, jsonEncode(portable));
    } catch (_) {}
  }

  String _cleanKey(String playlistId) =>
      playlistId.contains(':') ? playlistId.split(':').last : playlistId;

  String? getCustomCoverPath(String playlistId) {
    if (playlistId.isEmpty) return null;
    final exact = _overrides[playlistId];
    if (exact != null && exact.isNotEmpty) return exact;
    final clean = _cleanKey(playlistId);
    final byClean = _overrides[clean];
    if (byClean != null && byClean.isNotEmpty) return byClean;
    return null;
  }

  bool hasCustomCover(String playlistId) => getCustomCoverPath(playlistId) != null;

  /// Resolves the effective cover URL/path: custom local cover when set,
  /// otherwise [fallback].
  String resolveCover(String playlistId, String fallback) {
    final custom = getCustomCoverPath(playlistId);
    if (custom != null && custom.isNotEmpty) return custom;
    return fallback;
  }

  Future<String?> setCustomCover(
    String playlistId,
    File sourceFile, {
    Directory? baseDirectory,
  }) async {
    final key = _cleanKey(playlistId);
    final saved = await FolderThumbnailStore.instance.saveThumbnail(
      sourceFile,
      preferredName: 'pl_cover_${key}_${DateTime.now().millisecondsSinceEpoch}',
      baseDirectory: baseDirectory,
    );
    if (saved == null || saved.isEmpty) return null;
    final previous = _overrides[key];
    _overrides[key] = saved;
    await _save();
    notifyListeners();
    if (previous != null && previous != saved && p.basename(previous) != p.basename(saved)) {
      await FolderThumbnailStore.instance.deleteThumbnail(
        previous,
        baseDirectory: baseDirectory,
      );
    }
    return saved;
  }

  Future<void> clearCustomCover(
    String playlistId, {
    Directory? baseDirectory,
  }) async {
    final key = _cleanKey(playlistId);
    final previous = _overrides.remove(key) ?? _overrides.remove(playlistId);
    if (previous == null) return;
    await _save();
    notifyListeners();
    await FolderThumbnailStore.instance.deleteThumbnail(
      previous,
      baseDirectory: baseDirectory,
    );
  }
}

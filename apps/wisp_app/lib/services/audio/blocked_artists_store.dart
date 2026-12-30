// Copyright © 2026 wizeshi

library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/metadata_models.dart';

/// Persisted local artist blocklist ("Don't play this artist").
/// Enforced by [PlaybackCoordinator] when building or advancing queues.
class BlockedArtistsStore extends ChangeNotifier {
  BlockedArtistsStore._();
  static final BlockedArtistsStore instance = BlockedArtistsStore._();

  static const String _prefsKey = 'blocked_artists_v1';

  final Map<String, String> _blocked = {}; // cleanId -> displayName
  bool _initialized = false;

  bool get isInitialized => _initialized;
  Map<String, String> get blockedArtists => Map.unmodifiable(_blocked);

  String _clean(String id) => id.contains(':') ? id.split(':').last : id;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _blocked
          ..clear()
          ..addAll(decoded.map((k, v) => MapEntry(k, v.toString())));
      }
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_blocked));
    } catch (_) {}
  }

  bool isArtistBlocked(String artistId) {
    final clean = _clean(artistId.trim());
    return clean.isNotEmpty && _blocked.containsKey(clean);
  }

  bool isTrackBlocked(GenericSong track) {
    if (_blocked.isEmpty) return false;
    for (final artist in track.artists) {
      if (isArtistBlocked(artist.id)) return true;
    }
    return false;
  }

  Future<void> blockArtist(String artistId, {String name = ''}) async {
    final clean = _clean(artistId.trim());
    if (clean.isEmpty) return;
    _blocked[clean] = name;
    await _save();
    notifyListeners();
  }

  Future<void> unblockArtist(String artistId) async {
    final clean = _clean(artistId.trim());
    if (_blocked.remove(clean) != null) {
      await _save();
      notifyListeners();
    }
  }

  Future<void> toggleArtistBlocked(String artistId, {String name = ''}) async {
    if (isArtistBlocked(artistId)) {
      await unblockArtist(artistId);
    } else {
      await blockArtist(artistId, name: name);
    }
  }
}

// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/logger.dart';

/// Persisted playback progress record for a single podcast/audiobook episode.
class EpisodeProgressEntry {
  final int ms;
  final bool done;
  final int toldMs;
  final bool toldDone;
  final int updatedAt;

  const EpisodeProgressEntry({
    required this.ms,
    required this.done,
    required this.toldMs,
    required this.toldDone,
    required this.updatedAt,
  });

  EpisodeProgressEntry copyWith({
    int? ms,
    bool? done,
    int? toldMs,
    bool? toldDone,
    int? updatedAt,
  }) {
    return EpisodeProgressEntry(
      ms: ms ?? this.ms,
      done: done ?? this.done,
      toldMs: toldMs ?? this.toldMs,
      toldDone: toldDone ?? this.toldDone,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'ms': ms,
    'done': done,
    'toldMs': toldMs,
    'toldDone': toldDone,
    'updatedAt': updatedAt,
  };

  factory EpisodeProgressEntry.fromJson(Map<String, dynamic> json) {
    return EpisodeProgressEntry(
      ms: (json['ms'] as num?)?.toInt() ?? 0,
      done: json['done'] == true,
      toldMs: (json['toldMs'] as num?)?.toInt() ?? 0,
      toldDone: json['toldDone'] == true,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// LRU-bounded local episode playback progress store modeled on rustify's `Heard`.
///
/// Tracks playback offset and completion state per episode, reconciles server
/// `playedState` without clobbering newer local updates, and debounces writes.
class EpisodeProgressStore extends ChangeNotifier {
  static final EpisodeProgressStore instance = EpisodeProgressStore._();

  static const String _storageKey = 'wisp_episode_progress_v1';
  static const int maxEntries = 500;
  static const int kEpisodeBegunMs = 5000;
  static const int kEpisodeOverMs = 15000;
  static const Duration _saveDebounce = Duration(seconds: 2);

  final LinkedHashMap<String, EpisodeProgressEntry> _entries = LinkedHashMap();
  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _dirty = false;
  Timer? _saveTimer;

  EpisodeProgressStore._();

  @visibleForTesting
  factory EpisodeProgressStore.forTesting({SharedPreferences? prefs}) {
    final store = EpisodeProgressStore._();
    store._prefs = prefs;
    return store;
  }

  int get length => _entries.length;

  /// Loads persisted entries from [SharedPreferences].
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        if (value is Map) {
          final id = key.toString().trim();
          if (id.isNotEmpty) {
            _entries[id] = EpisodeProgressEntry.fromJson(
              value.cast<String, dynamic>(),
            );
          }
        }
      });
      _trimLru();
    } catch (e) {
      logger.w('[EpisodeProgressStore] Failed to load progress store: $e');
    }
  }

  /// Returns the current entry for [episodeId], if tracked.
  EpisodeProgressEntry? getEntry(String episodeId) {
    final key = _normalizeId(episodeId);
    if (key.isEmpty) return null;
    return _entries[key];
  }

  /// Returns the offset in milliseconds to auto-resume [episodeId] from, or `0`.
  ///
  /// Returns `0` when the episode is finished or has less than [kEpisodeBegunMs]
  /// of progress recorded.
  int resumeOffsetMs(String episodeId) {
    final entry = getEntry(episodeId);
    if (entry == null || entry.done || entry.ms < kEpisodeBegunMs) return 0;
    return entry.ms;
  }

  /// Returns normalized progress fraction in `[0.0, 1.0]`.
  double progressFraction(
    String episodeId, {
    required int durationMs,
    int fallbackPlayedMs = 0,
    bool fallbackFinished = false,
  }) {
    final entry = getEntry(episodeId);
    final done = entry?.done ?? fallbackFinished;
    if (done) return 1.0;
    final ms = entry?.ms ?? fallbackPlayedMs;
    if (durationMs <= 0 || ms <= 0) return 0.0;
    return (ms / durationMs).clamp(0.0, 1.0);
  }

  /// Reconciles server `playedState` into the local store.
  ///
  /// Adopts the server state when no local entry exists or when the local entry
  /// has no unsynced local changes relative to its last known server values.
  bool learnFromServer(
    String episodeId, {
    required int ms,
    required bool done,
  }) {
    final key = _normalizeId(episodeId);
    if (key.isEmpty) return false;
    final safeMs = ms < 0 ? 0 : ms;
    final now = DateTime.now().millisecondsSinceEpoch;

    final existing = _entries[key];
    if (existing == null) {
      if (safeMs == 0 && !done) return false;
      _putEntry(
        key,
        EpisodeProgressEntry(
          ms: safeMs,
          done: done,
          toldMs: safeMs,
          toldDone: done,
          updatedAt: now,
        ),
      );
      _scheduleSave();
      notifyListeners();
      return true;
    }

    final hasUnsyncedLocal =
        existing.ms != existing.toldMs || existing.done != existing.toldDone;
    if (hasUnsyncedLocal) {
      return false;
    }

    if (existing.ms == safeMs && existing.done == done) {
      return false;
    }

    _putEntry(
      key,
      existing.copyWith(
        ms: safeMs,
        done: done,
        toldMs: safeMs,
        toldDone: done,
        updatedAt: now,
      ),
    );
    _scheduleSave();
    notifyListeners();
    return true;
  }

  /// Records live playback position for [episodeId].
  ///
  /// Automatically marks the episode finished when within [kEpisodeOverMs] of
  /// [durationMs].
  void recordProgress(String episodeId, int ms, int durationMs) {
    final key = _normalizeId(episodeId);
    if (key.isEmpty) return;
    final safeMs = ms < 0 ? 0 : ms;
    final reachedEnd =
        durationMs > 0 && safeMs >= durationMs - kEpisodeOverMs;
    final now = DateTime.now().millisecondsSinceEpoch;

    final existing = _entries[key];
    final nextDone = reachedEnd;
    final nextMs = reachedEnd ? durationMs : safeMs;

    if (existing != null &&
        existing.ms == nextMs &&
        existing.done == nextDone) {
      return;
    }

    final entry = EpisodeProgressEntry(
      ms: nextMs,
      done: nextDone,
      toldMs: existing?.toldMs ?? 0,
      toldDone: existing?.toldDone ?? false,
      updatedAt: now,
    );
    _putEntry(key, entry);

    final doneChanged = existing == null
        ? nextDone
        : existing.done != nextDone;
    if (doneChanged) {
      unawaited(flush());
    } else {
      _scheduleSave();
    }
    notifyListeners();
  }

  /// Explicitly marks [episodeId] as played or unplayed.
  Future<void> markDone(
    String episodeId,
    bool done, {
    int? durationMs,
  }) async {
    final key = _normalizeId(episodeId);
    if (key.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _entries[key];
    final nextMs = done ? (durationMs ?? existing?.ms ?? 0) : 0;

    _putEntry(
      key,
      EpisodeProgressEntry(
        ms: nextMs,
        done: done,
        toldMs: existing?.toldMs ?? 0,
        toldDone: existing?.toldDone ?? false,
        updatedAt: now,
      ),
    );
    notifyListeners();
    await flush();
  }

  /// Records that the server has acknowledged `(ms, done)` for [episodeId].
  void markServerSynced(
    String episodeId, {
    required int ms,
    required bool done,
  }) {
    final key = _normalizeId(episodeId);
    final existing = _entries[key];
    if (existing == null) return;
    _putEntry(
      key,
      existing.copyWith(toldMs: ms < 0 ? 0 : ms, toldDone: done),
    );
    _scheduleSave();
  }

  /// Immediately writes pending progress updates to [SharedPreferences].
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _dirty = false;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      final payload = _entries.map((k, v) => MapEntry(k, v.toJson()));
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (e) {
      logger.w('[EpisodeProgressStore] Failed to persist progress store: $e');
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _saveTimer = null;
    super.dispose();
  }

  void _scheduleSave() {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDebounce, () {
      if (_dirty) {
        unawaited(flush());
      }
    });
  }

  void _putEntry(String key, EpisodeProgressEntry entry) {
    _entries.remove(key);
    _entries[key] = entry;
    _trimLru();
  }

  void _trimLru() {
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  static String _normalizeId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.contains(':') ? trimmed.split(':').last : trimmed;
  }
}

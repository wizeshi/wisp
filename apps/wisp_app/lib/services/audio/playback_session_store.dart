// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:convert';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

/// Snapshot of the player session state persisted across app restarts.
class PlaybackSession {
  final List<GenericSong> queue;
  final List<GenericSong> originalQueue;
  final int currentIndex;
  final int positionMs;
  final bool shuffleEnabled;
  final RepeatMode repeatMode;
  final PlaybackContext? playbackContext;
  final DateTime savedAt;

  PlaybackSession({
    this.queue = const [],
    this.originalQueue = const [],
    this.currentIndex = -1,
    this.positionMs = 0,
    this.shuffleEnabled = false,
    this.repeatMode = RepeatMode.off,
    this.playbackContext,
    DateTime? savedAt,
  }) : savedAt = savedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'queue': queue.map((s) => s.toJson()).toList(),
    'originalQueue': originalQueue.map((s) => s.toJson()).toList(),
    'currentIndex': currentIndex,
    'positionMs': positionMs,
    'shuffleEnabled': shuffleEnabled,
    'repeatMode': repeatMode.toString(),
    'playbackContext': playbackContext?.toJson(),
    'savedAt': savedAt.toIso8601String(),
  };

  factory PlaybackSession.fromJson(Map<String, dynamic> json) {
    List<GenericSong> q = [];
    if (json['queue'] is List) {
      q = (json['queue'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => GenericSong.fromJson(item))
          .toList();
    }

    List<GenericSong> origQ = [];
    if (json['originalQueueOrder'] is List && q.isNotEmpty) {
      final order = json['originalQueueOrder'] as List;
      origQ = <GenericSong>[];
      var valid = true;
      for (final rawIdx in order) {
        if (rawIdx is int && rawIdx >= 0 && rawIdx < q.length) {
          origQ.add(q[rawIdx]);
        } else {
          valid = false;
          break;
        }
      }
      if (!valid) {
        origQ = [];
      }
    }
    if (origQ.isEmpty && json['originalQueue'] is List) {
      origQ = (json['originalQueue'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => GenericSong.fromJson(item))
          .toList();
    }

    final repStr = json['repeatMode'] as String?;
    final repMode = RepeatMode.values.firstWhere(
      (e) => e.toString() == repStr || e.name == repStr,
      orElse: () => RepeatMode.off,
    );

    PlaybackContext? ctx;
    if (json['playbackContext'] is Map<String, dynamic>) {
      ctx = PlaybackContext.fromJson(
        json['playbackContext'] as Map<String, dynamic>,
      );
    }

    return PlaybackSession(
      queue: q,
      originalQueue: origQ,
      currentIndex: json['currentIndex'] as int? ?? -1,
      positionMs: json['positionMs'] as int? ?? 0,
      shuffleEnabled: json['shuffleEnabled'] as bool? ?? false,
      repeatMode: repMode,
      playbackContext: ctx,
      savedAt: json['savedAt'] != null
          ? DateTime.tryParse(json['savedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

/// Top-level helper for encoding heavy queue payloads inside an isolate so
/// `GenericSong.toJson()` itself runs off the main isolate without copying an
/// intermediate nested `Map`/`List` tree across the isolate boundary.
String _encodeQueuePayloadInIsolate(
  int queueVersion,
  List<GenericSong> queue,
  List<GenericSong> originalQueue,
) {
  return _encodeQueuePayload(queueVersion, queue, originalQueue);
}

Future<String> _encodeQueuePayloadOffMain(
  int queueVersion,
  List<GenericSong> queue,
  List<GenericSong> originalQueue,
) {
  return Isolate.run(
    () => _encodeQueuePayloadInIsolate(queueVersion, queue, originalQueue),
  );
}

String _encodeQueuePayload(
  int queueVersion,
  List<GenericSong> queue,
  List<GenericSong> originalQueue,
) {
  final payload = <String, dynamic>{
    'queueVersion': queueVersion,
    'queue': queue.map((s) => s.toJson()).toList(growable: false),
  };

  if (originalQueue.isNotEmpty) {
    // Store compact index mapping into `queue` (preserving duplicate IDs) so
    // shuffled sessions do not serialize the full song list twice.
    final indicesById = <String, List<int>>{};
    for (var i = 0; i < queue.length; i++) {
      final id = queue[i].id;
      (indicesById[id] ??= <int>[]).add(i);
    }
    final nextCursorById = <String, int>{};
    final order = List<int>.filled(originalQueue.length, -1);
    var allMatched = true;
    for (var i = 0; i < originalQueue.length; i++) {
      final id = originalQueue[i].id;
      final list = indicesById[id];
      final cursor = nextCursorById[id] ?? 0;
      if (list == null || cursor >= list.length) {
        allMatched = false;
        break;
      }
      order[i] = list[cursor];
      nextCursorById[id] = cursor + 1;
    }

    if (allMatched && originalQueue.length == queue.length) {
      payload['originalQueueOrder'] = order;
    } else if (allMatched) {
      payload['originalQueueOrder'] = order;
    } else {
      payload['originalQueue'] = originalQueue
          .map((s) => s.toJson())
          .toList(growable: false);
    }
  } else {
    payload['originalQueueOrder'] = const <int>[];
  }

  return jsonEncode(payload);
}

/// Standalone persistent store for player queue and session state.
///
/// Splits tiny volatile playback metadata (`playback_state.json`) from the
/// potentially large track queue (`playback_queue.json`) so periodic position
/// updates and pause/track switches never re-serialize or fsync the full queue.
/// Still reads legacy `playback_session.json` and SharedPreferences transparently.
class PlaybackSessionStore {
  static final PlaybackSessionStore instance = PlaybackSessionStore._();
  PlaybackSessionStore._();

  static const Duration _debounceDuration = Duration(milliseconds: 500);
  static const int _isolateQueueThreshold = 200;

  File? _stateFile;
  File? _queueFile;
  File? _legacyFile;
  bool _initialized = false;
  bool _stateDirty = false;
  bool _queueDirty = false;
  bool _queuePersistedToDisk = false;
  bool _forceSyncFlush = false;
  int _queueVersion = 0;
  Future<void>? _activeFlush;
  PlaybackSession? _currentSession;
  List<GenericSong> _snapshotQueue = const [];
  List<GenericSong> _snapshotOriginalQueue = const [];
  Timer? _debounceTimer;

  bool get isInitialized => _initialized;
  PlaybackSession? get currentSession => _currentSession;

  /// Loads the persisted playback session, falling back to legacy single-file
  /// `playback_session.json` or SharedPreferences if needed.
  Future<PlaybackSession?> loadSession({Directory? supportDirectory}) async {
    try {
      await _activeFlush;
      _queuePersistedToDisk = false;
      final dir = supportDirectory ?? await getApplicationSupportDirectory();
      _stateFile = File('${dir.path}/playback_state.json');
      _queueFile = File('${dir.path}/playback_queue.json');
      _legacyFile = File('${dir.path}/playback_session.json');

      if (await _stateFile!.exists()) {
        try {
          final stateContent = await _stateFile!.readAsString();
          if (stateContent.trim().isNotEmpty) {
            final stateMap =
                (await JsonUtils.decode(stateContent)) as Map<String, dynamic>;
            final merged = <String, dynamic>{...stateMap};
            final version = stateMap['queueVersion'];
            if (version is int && version > _queueVersion) {
              _queueVersion = version;
            }
            var loadedQueueFromSplitFile = false;
            if (await _queueFile!.exists()) {
              final queueContent = await _queueFile!.readAsString();
              if (queueContent.trim().isNotEmpty) {
                final queueMap =
                    (await JsonUtils.decode(queueContent))
                        as Map<String, dynamic>;
                if (queueMap['queue'] != null) {
                  merged['queue'] = queueMap['queue'];
                }
                if (queueMap['originalQueueOrder'] != null) {
                  merged['originalQueueOrder'] = queueMap['originalQueueOrder'];
                }
                if (queueMap['originalQueue'] != null) {
                  merged['originalQueue'] = queueMap['originalQueue'];
                }
                loadedQueueFromSplitFile = true;
              }
            }
            if (!loadedQueueFromSplitFile && await _legacyFile!.exists()) {
              try {
                final legacyContent = await _legacyFile!.readAsString();
                if (legacyContent.trim().isNotEmpty) {
                  final legacyMap =
                      (await JsonUtils.decode(legacyContent))
                          as Map<String, dynamic>;
                  if (legacyMap['queue'] != null) {
                    merged['queue'] = legacyMap['queue'];
                  }
                  if (legacyMap['originalQueueOrder'] != null) {
                    merged['originalQueueOrder'] =
                        legacyMap['originalQueueOrder'];
                  }
                  if (legacyMap['originalQueue'] != null) {
                    merged['originalQueue'] = legacyMap['originalQueue'];
                  }
                }
              } catch (e) {
                logger.w(
                  '[PlaybackSessionStore] Failed reading legacy session fallback',
                  error: e,
                );
              }
            }
            _currentSession = PlaybackSession.fromJson(merged);
            _snapshotQueue = List<GenericSong>.unmodifiable(
              _currentSession!.queue,
            );
            _snapshotOriginalQueue = List<GenericSong>.unmodifiable(
              _currentSession!.originalQueue,
            );
            _queuePersistedToDisk = loadedQueueFromSplitFile;
            _initialized = true;
            logger.i(
              '[PlaybackSessionStore] Loaded session with ${_currentSession!.queue.length} tracks (index ${_currentSession!.currentIndex})',
            );
            return _currentSession;
          }
        } catch (e) {
          logger.e(
            '[PlaybackSessionStore] Failed parsing split session files',
            error: e,
          );
        }
      }

      if (await _legacyFile!.exists()) {
        try {
          final content = await _legacyFile!.readAsString();
          if (content.trim().isNotEmpty) {
            final jsonMap =
                (await JsonUtils.decode(content)) as Map<String, dynamic>;
            _currentSession = PlaybackSession.fromJson(jsonMap);
            _snapshotQueue = List<GenericSong>.unmodifiable(
              _currentSession!.queue,
            );
            _snapshotOriginalQueue = List<GenericSong>.unmodifiable(
              _currentSession!.originalQueue,
            );
            _queuePersistedToDisk = false;
            _initialized = true;
            logger.i(
              '[PlaybackSessionStore] Loaded legacy session with ${_currentSession!.queue.length} tracks (index ${_currentSession!.currentIndex})',
            );
            return _currentSession;
          }
        } catch (e) {
          logger.e(
            '[PlaybackSessionStore] Failed parsing session file',
            error: e,
          );
        }
      }

      // Check legacy SharedPreferences migration
      final migrated = await _migrateFromLegacyPrefs();
      if (migrated != null) {
        _currentSession = migrated;
        _initialized = true;
        return _currentSession;
      }

      _currentSession = null;
      _snapshotQueue = const [];
      _snapshotOriginalQueue = const [];
      _queuePersistedToDisk = false;
      _initialized = true;
      return null;
    } catch (e) {
      logger.e(
        '[PlaybackSessionStore] Error initializing session store',
        error: e,
      );
      _initialized = true;
      return null;
    }
  }

  Future<PlaybackSession?> _migrateFromLegacyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queueJson = prefs.getString('audio_queue');
      if (queueJson == null) return null;

      final list = (await JsonUtils.decode(queueJson)) as List;
      final queue = list
          .whereType<Map<String, dynamic>>()
          .map((item) => GenericSong.fromJson(item))
          .toList();

      List<GenericSong> originalQueue = [];
      final originalQueueJson = prefs.getString('audio_original_queue');
      if (originalQueueJson != null) {
        final origList = (await JsonUtils.decode(originalQueueJson)) as List;
        originalQueue = origList
            .whereType<Map<String, dynamic>>()
            .map((item) => GenericSong.fromJson(item))
            .toList();
      }

      final currentIndex = prefs.getInt('current_index') ?? -1;
      final shuffleEnabled = prefs.getBool('shuffle_enabled') ?? false;

      final repeatStr = prefs.getString('repeat_mode');
      final repeatMode = RepeatMode.values.firstWhere(
        (e) => e.toString() == repeatStr,
        orElse: () => RepeatMode.off,
      );

      final contextType = PlaybackContextType.values.firstWhere(
        (e) => e.toString() == prefs.getString('playback_context_type'),
        orElse: () => PlaybackContextType.unknown,
      );
      final contextId = prefs.getString('playback_context_id');
      final contextName = prefs.getString('playback_context_name');
      final rawSource = prefs.getString('playback_context_source');
      final contextSource = normalizeSource(rawSource);

      PlaybackContext? context;
      if (contextId != null &&
          contextId.isNotEmpty &&
          contextName != null &&
          contextName.isNotEmpty) {
        context = PlaybackContext(
          id: contextId,
          name: contextName,
          type: contextType,
          source: contextSource,
        );
      }

      final session = PlaybackSession(
        queue: queue,
        originalQueue: originalQueue,
        currentIndex: currentIndex,
        positionMs: 0,
        shuffleEnabled: shuffleEnabled,
        repeatMode: repeatMode,
        playbackContext: context,
      );

      // Clean up legacy keys
      await prefs.remove('audio_queue');
      await prefs.remove('audio_original_queue');
      await prefs.remove('current_index');
      await prefs.remove('shuffle_enabled');
      await prefs.remove('repeat_mode');
      await prefs.remove('playback_context_type');
      await prefs.remove('playback_context_name');
      await prefs.remove('playback_context_id');
      await prefs.remove('playback_context_source');

      saveSession(session, immediate: true, queueChanged: true);
      logger.i(
        '[PlaybackSessionStore] Migrated legacy player state (${queue.length} tracks) to split session files and cleaned SharedPreferences',
      );
      return session;
    } catch (e) {
      logger.w('[PlaybackSessionStore] Legacy player migration failed', error: e);
      return null;
    }
  }

  /// Saves the playback session.
  ///
  /// When [queueChanged] is `false`, only the tiny volatile state file
  /// (`playback_state.json`) is rewritten, skipping queue serialization entirely.
  /// When [immediate] is `false`, writes are debounced by 500ms.
  void saveSession(
    PlaybackSession session, {
    bool immediate = false,
    bool queueChanged = true,
  }) {
    final needsQueueWrite =
        queueChanged ||
        !_queuePersistedToDisk ||
        session.queue.length != _snapshotQueue.length ||
        session.originalQueue.length != _snapshotOriginalQueue.length ||
        (session.queue.isNotEmpty &&
            _snapshotQueue.isNotEmpty &&
            (session.queue.first.id != _snapshotQueue.first.id ||
                session.queue.last.id != _snapshotQueue.last.id));
    if (needsQueueWrite) {
      _queueVersion++;
      _snapshotQueue = List<GenericSong>.unmodifiable(session.queue);
      _snapshotOriginalQueue = List<GenericSong>.unmodifiable(
        session.originalQueue,
      );
      _queueDirty = true;
    }
    _currentSession = PlaybackSession(
      queue: _snapshotQueue,
      originalQueue: _snapshotOriginalQueue,
      currentIndex: session.currentIndex,
      positionMs: session.positionMs,
      shuffleEnabled: session.shuffleEnabled,
      repeatMode: session.repeatMode,
      playbackContext: session.playbackContext,
      savedAt: session.savedAt,
    );
    _stateDirty = true;
    if (immediate) {
      _debounceTimer?.cancel();
      unawaited(flush(syncToDisk: true));
    } else {
      _debounceTimer?.cancel();
      _debounceTimer = Timer(_debounceDuration, () {
        unawaited(flush(syncToDisk: false));
      });
    }
  }

  /// Flushes dirty session files to disk atomically.
  Future<void> flush({bool syncToDisk = true}) {
    _debounceTimer?.cancel();
    if (syncToDisk) {
      _forceSyncFlush = true;
    }
    if (!_stateDirty && !_queueDirty && _activeFlush == null) {
      _forceSyncFlush = false;
      return Future<void>.value();
    }
    final existing = _activeFlush;
    if (existing != null) return existing;

    late final Future<void> run;
    run = () async {
      try {
        while (_stateDirty || _queueDirty) {
          final shouldSync = _forceSyncFlush;
          _forceSyncFlush = false;
          await _flushToDisk(syncToDisk: shouldSync);
        }
      } finally {
        if (identical(_activeFlush, run)) {
          _activeFlush = null;
        }
      }
    }();
    _activeFlush = run;
    return run;
  }

  Future<void> _flushToDisk({required bool syncToDisk}) async {
    final writeQueue = _queueDirty;
    final writeState = _stateDirty;
    _queueDirty = false;
    _stateDirty = false;

    final session = _currentSession;
    final stateFile = _stateFile;
    final queueFile = _queueFile;
    if (session == null || stateFile == null || queueFile == null) return;

    final version = _queueVersion;

    if (writeQueue) {
      try {
        final q = _snapshotQueue;
        final origQ = _snapshotOriginalQueue;
        final totalCount = q.length + origQ.length;
        final queueJson = totalCount >= _isolateQueueThreshold
            ? await _encodeQueuePayloadOffMain(version, q, origQ)
            : _encodeQueuePayload(version, q, origQ);
        final tempQueue = File('${queueFile.path}.tmp');
        await tempQueue.writeAsString(queueJson, flush: syncToDisk);
        await tempQueue.rename(queueFile.path);
        _queuePersistedToDisk = true;
      } catch (e) {
        _queuePersistedToDisk = false;
        logger.e('[PlaybackSessionStore] Error writing queue to disk', error: e);
      }
    }

    if (writeState) {
      try {
        final statePayload = <String, dynamic>{
          'queueVersion': version,
          'currentIndex': session.currentIndex,
          'positionMs': session.positionMs,
          'shuffleEnabled': session.shuffleEnabled,
          'repeatMode': session.repeatMode.toString(),
          'playbackContext': session.playbackContext?.toJson(),
          'savedAt': session.savedAt.toIso8601String(),
        };
        final stateJson = jsonEncode(statePayload);
        final tempState = File('${stateFile.path}.tmp');
        await tempState.writeAsString(stateJson, flush: syncToDisk);
        await tempState.rename(stateFile.path);
      } catch (e) {
        logger.e('[PlaybackSessionStore] Error writing state to disk', error: e);
      }
    }
  }

  /// Clears all persisted session files.
  Future<void> clearSession() async {
    _debounceTimer?.cancel();
    _stateDirty = false;
    _queueDirty = false;
    _queuePersistedToDisk = false;
    _queueVersion = 0;
    _forceSyncFlush = false;
    _currentSession = null;
    _snapshotQueue = const [];
    _snapshotOriginalQueue = const [];
    for (final file in [_stateFile, _queueFile, _legacyFile]) {
      try {
        if (file != null && await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        logger.e(
          '[PlaybackSessionStore] Error deleting session file ${file?.path}',
          error: e,
        );
      }
    }
  }
}

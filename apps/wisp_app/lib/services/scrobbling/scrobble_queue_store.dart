// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/scrobble_models.dart';

/// Persisted retry item for a failed retryable scrobble.
class QueuedScrobble {
  final String cartridgeId;
  final ScrobblePayload payload;
  final int enqueuedAtMs;
  final int attempts;
  final int nextRetryAtMs;

  const QueuedScrobble({
    required this.cartridgeId,
    required this.payload,
    required this.enqueuedAtMs,
    this.attempts = 1,
    required this.nextRetryAtMs,
  });

  String get dedupeKey => payload.dedupeKey;

  QueuedScrobble copyWith({
    int? attempts,
    int? nextRetryAtMs,
  }) {
    return QueuedScrobble(
      cartridgeId: cartridgeId,
      payload: payload,
      enqueuedAtMs: enqueuedAtMs,
      attempts: attempts ?? this.attempts,
      nextRetryAtMs: nextRetryAtMs ?? this.nextRetryAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
    'cartridgeId': cartridgeId,
    'payload': payload.toJson(),
    'enqueuedAtMs': enqueuedAtMs,
    'attempts': attempts,
    'nextRetryAtMs': nextRetryAtMs,
  };

  factory QueuedScrobble.fromJson(Map<String, dynamic> json) {
    final payloadJson = (json['payload'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    return QueuedScrobble(
      cartridgeId: (json['cartridgeId'] ?? '').toString(),
      payload: ScrobblePayload.fromJson(payloadJson),
      enqueuedAtMs: (json['enqueuedAtMs'] as num?)?.toInt() ?? 0,
      attempts: (json['attempts'] as num?)?.toInt() ?? 1,
      nextRetryAtMs: (json['nextRetryAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persistent offline retry queue for scrobbling cartridges.
class ScrobbleQueueStore {
  static const int maxPerCartridge = 500;
  static const Duration maxAge = Duration(days: 14);
  static const String _fileName = 'scrobble_queue.json';

  final Directory? directoryOverride;
  final Map<String, List<QueuedScrobble>> _queues = {};
  bool _initialized = false;
  bool _dirty = false;
  Future<void>? _writeFuture;

  ScrobbleQueueStore({this.directoryOverride});

  Future<File> _resolveFile() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, _fileName));
  }

  Future<void> initialize({DateTime? now}) async {
    if (_initialized) return;
    _initialized = true;
    try {
      final file = await _resolveFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        final rawQueues = decoded['queues'];
        if (rawQueues is Map) {
          for (final entry in rawQueues.entries) {
            final cid = entry.key.toString();
            final list = entry.value;
            if (list is! List) continue;
            final items = <QueuedScrobble>[];
            for (final rawItem in list) {
              if (rawItem is! Map) continue;
              final parsed = QueuedScrobble.fromJson(
                rawItem.cast<String, dynamic>(),
              );
              if (parsed.cartridgeId.isNotEmpty &&
                  parsed.payload.trackId.isNotEmpty) {
                items.add(parsed);
              }
            }
            if (items.isNotEmpty) {
              _queues[cid] = items;
            }
          }
        }
      }
      pruneExpired(now: now);
    } catch (e) {
      logger.w('[ScrobbleQueueStore] Failed to load queue: $e');
    }
  }

  int get totalPendingCount {
    var total = 0;
    for (final list in _queues.values) {
      total += list.length;
    }
    return total;
  }

  int pendingCountFor(String cartridgeId) =>
      _queues[cartridgeId]?.length ?? 0;

  List<String> get cartridgeIds => _queues.keys.toList(growable: false);

  List<QueuedScrobble> pendingForCartridge(
    String cartridgeId, {
    DateTime? now,
  }) {
    pruneExpired(now: now);
    return List.unmodifiable(_queues[cartridgeId] ?? const <QueuedScrobble>[]);
  }

  List<QueuedScrobble> dueForCartridge(
    String cartridgeId, {
    DateTime? now,
  }) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    pruneExpired(now: now);
    final list = _queues[cartridgeId];
    if (list == null || list.isEmpty) return const <QueuedScrobble>[];
    return list
        .where((item) => item.nextRetryAtMs <= nowMs)
        .toList(growable: false);
  }

  static Duration backoffForAttempt(int attempts) {
    final clamped = max(0, min(attempts - 1, 8));
    final secs = min(3600, 30 * (1 << clamped));
    return Duration(seconds: secs);
  }

  void enqueue(
    String cartridgeId,
    ScrobblePayload payload, {
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    final nowMs = currentNow.millisecondsSinceEpoch;
    final list = _queues.putIfAbsent(cartridgeId, () => <QueuedScrobble>[]);
    final key = payload.dedupeKey;
    final existingIdx = list.indexWhere((item) => item.dedupeKey == key);
    if (existingIdx >= 0) {
      final existing = list[existingIdx];
      final nextAttempts = existing.attempts + 1;
      list[existingIdx] = existing.copyWith(
        attempts: nextAttempts,
        nextRetryAtMs: nowMs + backoffForAttempt(nextAttempts).inMilliseconds,
      );
    } else {
      list.add(
        QueuedScrobble(
          cartridgeId: cartridgeId,
          payload: payload,
          enqueuedAtMs: nowMs,
          attempts: 1,
          nextRetryAtMs: nowMs + backoffForAttempt(1).inMilliseconds,
        ),
      );
      if (list.length > maxPerCartridge) {
        list.removeRange(0, list.length - maxPerCartridge);
      }
    }
    _dirty = true;
  }

  void markSucceeded(String cartridgeId, String dedupeKey) {
    final list = _queues[cartridgeId];
    if (list == null) return;
    final before = list.length;
    list.removeWhere((item) => item.dedupeKey == dedupeKey);
    if (list.isEmpty) {
      _queues.remove(cartridgeId);
    }
    if ((_queues[cartridgeId]?.length ?? 0) != before) {
      _dirty = true;
    }
  }

  void markFailed(
    String cartridgeId,
    String dedupeKey, {
    required bool retryable,
    DateTime? now,
  }) {
    final list = _queues[cartridgeId];
    if (list == null) return;
    if (!retryable) {
      markSucceeded(cartridgeId, dedupeKey);
      return;
    }
    final currentNow = now ?? DateTime.now();
    final nowMs = currentNow.millisecondsSinceEpoch;
    final idx = list.indexWhere((item) => item.dedupeKey == dedupeKey);
    if (idx < 0) return;
    final item = list[idx];
    if (nowMs - item.enqueuedAtMs > maxAge.inMilliseconds) {
      list.removeAt(idx);
      if (list.isEmpty) _queues.remove(cartridgeId);
      _dirty = true;
      return;
    }
    final nextAttempts = item.attempts + 1;
    list[idx] = item.copyWith(
      attempts: nextAttempts,
      nextRetryAtMs: nowMs + backoffForAttempt(nextAttempts).inMilliseconds,
    );
    _dirty = true;
  }

  bool pruneExpired({DateTime? now}) {
    final cutoffMs =
        (now ?? DateTime.now()).millisecondsSinceEpoch - maxAge.inMilliseconds;
    var removed = false;
    final emptyIds = <String>[];
    for (final entry in _queues.entries) {
      final before = entry.value.length;
      entry.value.removeWhere((item) => item.enqueuedAtMs < cutoffMs);
      if (entry.value.length != before) removed = true;
      if (entry.value.isEmpty) emptyIds.add(entry.key);
    }
    for (final id in emptyIds) {
      _queues.remove(id);
    }
    if (removed) _dirty = true;
    return removed;
  }

  Future<void> flushToDisk() async {
    if (!_dirty) return;
    if (_writeFuture != null) {
      await _writeFuture;
      if (!_dirty) return;
    }
    final completer = Completer<void>();
    _writeFuture = completer.future;
    _dirty = false;
    try {
      final file = await _resolveFile();
      final payload = jsonEncode({
        'version': 1,
        'queues': {
          for (final entry in _queues.entries)
            entry.key: entry.value.map((e) => e.toJson()).toList(),
        },
      });
      await file.writeAsString(payload, flush: true);
    } catch (e) {
      _dirty = true;
      logger.w('[ScrobbleQueueStore] Failed to persist queue: $e');
    } finally {
      _writeFuture = null;
      completer.complete();
    }
  }

  Future<void> clear() async {
    _queues.clear();
    _dirty = true;
    await flushToDisk();
  }
}

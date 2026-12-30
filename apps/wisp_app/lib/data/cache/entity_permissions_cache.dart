// Copyright © 2026 wizeshi

library;

import 'package:flutter/foundation.dart';

class _PermissionCacheEntry {
  final Object value;
  final DateTime expiresAt;

  const _PermissionCacheEntry(this.value, this.expiresAt);

  bool isExpired(DateTime now) => now.isAfter(expiresAt);
}

/// Short-TTL L1 in-memory cache for resolved entity permissions.
/// Keyed by `<cartridgeId>:<type>:<cleanId>[:<subKey>]`.
class EntityPermissionsCache extends ChangeNotifier {
  final Duration defaultTtl;
  final DateTime Function() _clock;
  final Map<String, _PermissionCacheEntry> _entries = {};

  EntityPermissionsCache({
    this.defaultTtl = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static String _cleanId(String id) =>
      id.contains(':') ? id.split(':').last : id;

  static String buildKey({
    required String cartridgeId,
    required String type,
    required String id,
    String? subKey,
  }) {
    final c = cartridgeId.trim().toLowerCase();
    final t = type.trim().toLowerCase();
    final clean = _cleanId(id.trim());
    if (subKey != null && subKey.trim().isNotEmpty) {
      return '$c:$t:$clean:${_cleanId(subKey.trim())}';
    }
    return '$c:$t:$clean';
  }

  T? get<T extends Object>({
    required String cartridgeId,
    required String type,
    required String id,
    String? subKey,
  }) {
    final key = buildKey(
      cartridgeId: cartridgeId,
      type: type,
      id: id,
      subKey: subKey,
    );
    final entry = _entries[key];
    if (entry == null) return null;
    if (entry.isExpired(_clock())) {
      _entries.remove(key);
      return null;
    }
    final value = entry.value;
    return value is T ? value : null;
  }

  void put<T extends Object>({
    required String cartridgeId,
    required String type,
    required String id,
    String? subKey,
    required T value,
    Duration? ttl,
  }) {
    final key = buildKey(
      cartridgeId: cartridgeId,
      type: type,
      id: id,
      subKey: subKey,
    );
    _entries[key] = _PermissionCacheEntry(value, _clock().add(ttl ?? defaultTtl));
    notifyListeners();
  }

  void invalidate({
    required String cartridgeId,
    required String type,
    required String id,
    String? subKey,
  }) {
    final prefix = buildKey(
      cartridgeId: cartridgeId,
      type: type,
      id: id,
      subKey: subKey,
    );
    final removedExact = _entries.remove(prefix) != null;
    var removedSub = false;
    if (subKey == null) {
      final subPrefix = '$prefix:';
      final before = _entries.length;
      _entries.removeWhere((k, _) => k.startsWith(subPrefix));
      removedSub = _entries.length != before;
    }
    if (removedExact || removedSub) {
      notifyListeners();
    }
  }

  void invalidateType({required String cartridgeId, required String type}) {
    final prefix = '${cartridgeId.trim().toLowerCase()}:${type.trim().toLowerCase()}:';
    final before = _entries.length;
    _entries.removeWhere((k, _) => k.startsWith(prefix));
    if (_entries.length != before) {
      notifyListeners();
    }
  }

  void invalidateCartridge(String cartridgeId) {
    final prefix = '${cartridgeId.trim().toLowerCase()}:';
    final before = _entries.length;
    _entries.removeWhere((k, _) => k.startsWith(prefix));
    if (_entries.length != before) {
      notifyListeners();
    }
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  int get length => _entries.length;
}

// Copyright © 2026 wizeshi

library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists locally hidden entries in the desktop left library sidebar.
/// Hiding an item never unfollows, deletes, or modifies the remote account.
class SidebarHiddenStore extends ChangeNotifier {
  SidebarHiddenStore._();
  static final SidebarHiddenStore instance = SidebarHiddenStore._();

  static const String _prefsKey = 'sidebar_hidden_items_v1';

  final Map<String, String> _hidden = {}; // key -> displayLabel
  bool _initialized = false;

  Map<String, String> get hiddenItems => Map.unmodifiable(_hidden);
  int get count => _hidden.length;
  bool get hasHiddenItems => _hidden.isNotEmpty;

  static String itemKey({required String type, required String id}) =>
      '${type.toLowerCase()}:$id';

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _hidden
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
      await prefs.setString(_prefsKey, jsonEncode(_hidden));
    } catch (_) {}
  }

  bool isHidden({required String type, required String id}) =>
      _hidden.containsKey(itemKey(type: type, id: id));

  Future<void> hide({
    required String type,
    required String id,
    required String label,
  }) async {
    final key = itemKey(type: type, id: id);
    _hidden[key] = label;
    await _save();
    notifyListeners();
  }

  Future<void> unhide(String key) async {
    if (_hidden.remove(key) != null) {
      await _save();
      notifyListeners();
    }
  }

  Future<void> unhideItem({required String type, required String id}) =>
      unhide(itemKey(type: type, id: id));

  Future<void> unhideAll() async {
    if (_hidden.isEmpty) return;
    _hidden.clear();
    await _save();
    notifyListeners();
  }
}

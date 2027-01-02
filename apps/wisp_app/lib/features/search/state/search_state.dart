// Copyright © 2026 wizeshi

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';

class SearchState extends ChangeNotifier {
  final TextEditingController controller = TextEditingController();
  int _submitSignal = 0;
  String? _selectedSource;

  // ---------------------------------------------------------------------------
  // History
  // ---------------------------------------------------------------------------

  /// Maximum number of history entries kept on disk and shown in the UI.
  /// Exposed as a constant so callers that render a subset (e.g. the desktop
  /// dropdown, which may show fewer) can reference the overall cap easily.
  static const int maxHistoryItems = 20;

  static const String _keyHistory = 'search_history';
  static const String _keyRecentItems = 'search_recent_items_v1';
  static const String _keySelectedSource = 'selected_cartridge_search';

  List<String> _history = [];
  List<RecentSearchItem> _recentItems = [];

  /// The full stored history list, newest first. Read-only; mutate via
  /// [addToHistory], [removeFromHistory], or [clearHistory].
  List<String> get history => List.unmodifiable(_history);

  /// Rich recent search entries (queries and entities), newest first.
  List<RecentSearchItem> get recentItems => List.unmodifiable(_recentItems);

  SearchState() {
    _loadHistory();
  }

  // ---------------------------------------------------------------------------
  // History helpers
  // ---------------------------------------------------------------------------

  Future<void> _loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedSource = prefs.getString(_keySelectedSource);
      if (savedSource != null && savedSource.trim().isNotEmpty) {
        _selectedSource = savedSource.trim().toLowerCase();
      }
      _history = prefs.getStringList(_keyHistory) ?? [];
      final rawItems = prefs.getString(_keyRecentItems);
      if (rawItems != null && rawItems.isNotEmpty) {
        final decoded = jsonDecode(rawItems);
        if (decoded is List) {
          _recentItems = decoded
              .whereType<Map<String, dynamic>>()
              .map(RecentSearchItem.fromJson)
              .toList();
        }
      }
      notifyListeners();
    } catch (_) {
      // Ignore; keep the default empty list.
    }
  }

  Future<void> _saveHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyHistory, _history);
      await prefs.setString(
        _keyRecentItems,
        jsonEncode(_recentItems.map((e) => e.toJson()).toList()),
      );
    } catch (_) {
      // Best-effort; a save failure is non-fatal.
    }
  }

  void addRecentItem(
    RecentSearchItem item, {
    MetadataManager? metadataManager,
  }) {
    final key = '${item.type}:${item.id}';
    _recentItems.removeWhere((e) => '${e.type}:${e.id}' == key);
    _recentItems.insert(0, item);
    if (_recentItems.length > maxHistoryItems) {
      _recentItems = _recentItems.sublist(0, maxHistoryItems);
    }
    if (item.isQuery) {
      final trimmed = item.title.trim();
      if (trimmed.isNotEmpty) {
        _history.remove(trimmed);
        _history.insert(0, trimmed);
        if (_history.length > maxHistoryItems) {
          _history = _history.sublist(0, maxHistoryItems);
        }
      }
    }
    _saveHistory();
    notifyListeners();
    if (metadataManager != null && item.id.isNotEmpty) {
      metadataManager
          .saveRecentSearch(item, source: item.source)
          .catchError((_) {});
    }
  }

  void removeRecentItem(
    RecentSearchItem item, {
    MetadataManager? metadataManager,
  }) {
    final key = '${item.type}:${item.id}';
    final before = _recentItems.length;
    _recentItems.removeWhere((e) => '${e.type}:${e.id}' == key);
    if (item.isQuery) {
      _history.remove(item.title);
    }
    if (_recentItems.length != before) {
      _saveHistory();
      notifyListeners();
    }
    if (metadataManager != null && item.id.isNotEmpty) {
      metadataManager
          .removeRecentSearch(item, source: item.source)
          .catchError((_) {});
    }
  }

  Future<void> syncFromCartridge(MetadataManager metadataManager) async {
    try {
      final remote = await metadataManager.getRecentSearches(
        source: _selectedSource,
      );
      if (remote.isEmpty) return;
      final seen = <String>{};
      final merged = <RecentSearchItem>[];
      for (final item in [...remote, ..._recentItems]) {
        final key = '${item.type}:${item.id}';
        if (seen.add(key)) merged.add(item);
        if (merged.length >= maxHistoryItems) break;
      }
      _recentItems = merged;
      await _saveHistory();
      notifyListeners();
    } catch (_) {}
  }

  Future<List<RecentSearchItem>> fetchSuggestions(
    MetadataManager metadataManager,
    String query,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      return await metadataManager.getSearchSuggestions(
        trimmed,
        source: _selectedSource,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Adds [query] to the top of the history, deduplicating and capping at
  /// [maxHistoryItems]. Blank queries are silently ignored.
  void addToHistory(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _history.remove(trimmed);
    _history.insert(0, trimmed);
    if (_history.length > maxHistoryItems) {
      _history = _history.sublist(0, maxHistoryItems);
    }
    _saveHistory();
    notifyListeners();
  }

  /// Removes [query] from the history list (no-op if not present).
  void removeFromHistory(String query) {
    if (_history.remove(query)) {
      _saveHistory();
      notifyListeners();
    }
  }

  /// Wipes the entire history.
  void clearHistory() {
    if (_history.isEmpty) return;
    _history = [];
    _saveHistory();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Core search state
  // ---------------------------------------------------------------------------

  int get submitSignal => _submitSignal;
  String? get explicitSelectedSource => _selectedSource;
  String get selectedSource =>
      _selectedSource ??
      MetadataSourceManager.instance.sources.keys.firstOrNull ??
      '';

  void setSelectedSource(String source) {
    final clean = source.trim().toLowerCase();
    if (_selectedSource == clean) return;
    _selectedSource = clean;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_keySelectedSource, clean))
        .catchError((_) => false);
    notifyListeners();
  }

  void submit() {
    _submitSignal += 1;
    notifyListeners();
  }

  void clear() {
    controller.clear();
    _submitSignal += 1;
    notifyListeners();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}

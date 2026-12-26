// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/js_lyrics_source.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

/// Central manager that discovers, loads, and coordinates modular lyrics sources.
class LyricsSourceManager extends ChangeNotifier {
  static final LyricsSourceManager instance = LyricsSourceManager._();

  LyricsSourceManager._();

  final Map<String, LyricsSource> _sources = {};
  final Map<String, String?> _cartridgeMinAppVersions = {};
  final Map<String, List<CartridgeDependency>> _cartridgeDependencies = {};
  bool _disposed = false;
  final Set<String> _explicitlyUninstalled = {};

  bool _initialized = false;
  Future<void>? _initFuture;

  bool get isInitialized => _initialized;

  /// All registered lyrics sources mapped by id.
  Map<String, LyricsSource> get sources => Map.unmodifiable(_sources);

  /// All registered lyrics sources.
  List<LyricsSource> get allSources => _sources.values.toList();

  /// Unregister a cartridge in memory and mark it as explicitly uninstalled
  void unregisterSource(String id) {
    _explicitlyUninstalled.add(id);
    final removed = _sources.remove(id);
    _cartridgeMinAppVersions.remove(id);
    _cartridgeDependencies.remove(id);
    removed?.dispose();
    logger.i('[LyricsSourceManager] Unregistered lyrics cartridge: $id');
    notifyListeners();
  }

  /// Clear the uninstalled flag (e.g. when reinstalling)
  void clearUninstalled(String id) {
    _explicitlyUninstalled.remove(id);
  }

  /// Register an in-memory [LyricsSource] for unit testing.
  @visibleForTesting
  void registerSourceForTesting(LyricsSource source) {
    _sources[source.id] = source;
    _initialized = true;
    notifyListeners();
  }

  /// Reset in-memory state between unit tests without disposing the singleton.
  @visibleForTesting
  void resetForTesting() {
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
    _cartridgeDependencies.clear();
    _explicitlyUninstalled.clear();
    _initialized = false;
    _initFuture = null;
  }

  /// Initialize sources and scan local cartridge directory.
  Future<void> initialize() {
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    logger.i('[LyricsSourceManager] Initializing lyrics sources...');
    // Discover user drop-in / downloaded cartridges from disk
    try {
      await _loadDiskCartridges();
    } catch (e, stack) {
      logger.e(
        '[LyricsSourceManager] Error loading external cartridges: $e',
        error: e,
        stackTrace: stack,
      );
    }
    _initialized = true;
    logger.i(
      '[LyricsSourceManager] Initialized with ${_sources.length} sources: ${_sources.keys.isEmpty ? "(none)" : _sources.keys.join(", ")}',
    );
    notifyListeners();
  }

  /// Returns all registered sources that support [mode], ordered by capability and priority.
  List<LyricsSource> getSourcesForMode(LyricsSyncMode mode) {
    return getOrderedSourcesForMode(mode);
  }

  /// Get all available sources supporting [requestedMode], ordered by user priority override (if set),
  /// otherwise by capability rank (word > line > unsynced), tie-broken by manifest priority.
  List<LyricsSource> getOrderedSourcesForMode(
    LyricsSyncMode requestedMode, [
    PreferencesProvider? prefs,
    List<String>? customOrderOverride,
  ]) {
    final list = _sources.values.where((s) {
      if (!s.supportedSyncModes.contains(requestedMode)) return false;
      if (prefs != null && !prefs.isCartridgeEnabled(s.id, type: 'lyrics')) {
        return false;
      }
      return true;
    }).toList();

    final rawOrder =
        customOrderOverride ?? prefs?.getCartridgeOrder('lyrics') ?? const <String>[];
    final customOrder = rawOrder.map((e) => e.toLowerCase()).toList();

    list.sort((a, b) {
      if (customOrder.isNotEmpty) {
        final aIdx = customOrder.indexOf(a.id.toLowerCase());
        final bIdx = customOrder.indexOf(b.id.toLowerCase());
        if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
        if (aIdx != -1) return -1;
        if (bIdx != -1) return 1;
      }

      // 1. Prioritize capability (word = 3 > line = 2 > unsynced = 1)
      final rankDiff = b.capabilityRank.compareTo(a.capabilityRank);
      if (rankDiff != 0) return rankDiff;

      // 2. Tie-break using manifest priority
      return b.priority.compareTo(a.priority);
    });
    return list;
  }

  /// Get the directory where custom lyrics cartridges are stored.
  Future<Directory> getCartridgesDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'cartridges', 'lyrics'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Scan the cartridges directories and load custom JS extensions.
  Future<void> _loadDiskCartridges({
    List<Directory>? directoriesOverride,
  }) async {
    final List<Directory> searchDirs;
    if (directoriesOverride != null) {
      searchDirs = directoriesOverride;
    } else {
      final userDir = await getCartridgesDirectory();

      searchDirs = <Directory>[userDir];

      // Only scan local repo/workspace cartridges if automatic registration is enabled in debug preferences
      await PreferencesProvider.isBypassCartridgeMinVersionEnabledStatic();
      final autoRegisterDev =
          await PreferencesProvider.isAutoRegisterLocalCartridgesEnabledStatic();
      logger.i(
        '[LyricsSourceManager] Scanning for cartridges. userDir: ${userDir.path}, autoRegisterDev: $autoRegisterDev',
      );
      if (autoRegisterDev) {
        final potentialDevPaths = [
          p.join(Directory.current.path, 'cartridges', 'lyrics'),
          p.join(Directory.current.path, '..', '..', 'cartridges', 'lyrics'),
          p.join(Directory.current.path, '..', 'cartridges', 'lyrics'),
        ];

        for (final devPath in potentialDevPaths) {
          final devDir = Directory(devPath);
          if (await devDir.exists() &&
              !searchDirs.any((d) => p.equals(d.path, devDir.path))) {
            searchDirs.add(devDir);
          }
        }
      }
    }

    logger.i(
      '[LyricsSourceManager] Cartridge search directories (${searchDirs.length}): ${searchDirs.map((d) => d.path).join(", ")}',
    );

    for (final baseDir in searchDirs) {
      if (!await baseDir.exists()) {
        logger.d(
          '[LyricsSourceManager] Directory does not exist: ${baseDir.path}',
        );
        continue;
      }
      await for (final folder in baseDir.list()) {
        if (folder is! Directory) continue;
        final manifestFile = File(p.join(folder.path, 'manifest.json'));
        if (!await manifestFile.exists()) {
          logger.d(
            '[LyricsSourceManager] Skipping directory (no manifest.json): ${folder.path}',
          );
          continue;
        }

        try {
          final manifestJson =
              jsonDecode(await manifestFile.readAsString())
                  as Map<String, dynamic>;
          final id = manifestJson['id'] as String? ?? p.basename(folder.path);
          if (_explicitlyUninstalled.contains(id)) {
            logger.d(
              '[LyricsSourceManager] Skipping uninstalled cartridge: $id',
            );
            continue;
          }
          final minAppVer =
              (manifestJson['minAppVersion'] ??
                      manifestJson['min_app_version'])
                  ?.toString();
          if (!AppVersionUtils.isAppVersionCompatible(minAppVer)) {
            logger.w(
              '[LyricsSourceManager] Skipping lyrics cartridge "$id": requires wisp v$minAppVer',
            );
            continue;
          }
          final name = manifestJson['name'] as String? ?? id;
          final description = manifestJson['description'] as String?;
          final entryName = manifestJson['entry'] as String? ?? 'index.js';

          // Parse supportedSyncModes (e.g. ["word", "line", "unsynced"])
          final modesList = (manifestJson['supportedSyncModes'] as List?)
              ?.cast<String>();
          final supportedModes = modesList != null
              ? modesList
                    .map(
                      (m) => LyricsSyncMode.values.firstWhere(
                        (v) => v.name.toLowerCase() == m.toLowerCase(),
                        orElse: () => LyricsSyncMode.line,
                      ),
                    )
                    .toSet()
              : const {LyricsSyncMode.line, LyricsSyncMode.unsynced};

          final priority = manifestJson['priority'] as int? ?? 0;
          final service = manifestJson['service'] as String?;

          final deps = CartridgeDependency.parseList(
            manifestJson['dependencies'],
          );
          if (deps.isNotEmpty) {
            final unsatisfied =
                await CartridgeDependencyValidator.checkDependenciesAsync(deps);
            if (unsatisfied.isNotEmpty) {
              logger.w(
                '[LyricsSourceManager] Skipping lyrics cartridge "$id" due to unsatisfied dependencies: '
                '${unsatisfied.map((u) => u.message).join('; ')}',
              );
              continue;
            }
          }
          final allowedServices =
              CartridgeDependencyValidator.resolveAllowedServices(
                id: id,
                service: service,
                dependencies: deps,
              );
          final permissions = CartridgeDependencyValidator.parsePermissions(
            manifestJson['permissions'],
          );

          final scriptFile = File(p.join(folder.path, entryName));
          if (!await scriptFile.exists()) {
            logger.w(
              '[LyricsSourceManager] Entry script $entryName not found in ${folder.path}',
            );
            continue;
          }

          if (_sources.containsKey(id)) {
            logger.d(
              '[LyricsSourceManager] Cartridge $id already registered from higher-priority directory, skipping',
            );
            continue;
          }

          final script = await scriptFile.readAsString();
          final source = JsLyricsSource(
            id: id,
            name: name,
            description: description,
            isBuiltIn: false,
            supportedSyncModes: supportedModes,
            priority: priority,
            serviceId: service,
            allowedServices: allowedServices,
            permissions: permissions,
            script: script,
          );
          await source.initialize();
          _sources[id] = source;
          _cartridgeMinAppVersions[id] = minAppVer;
          _cartridgeDependencies[id] = deps;
          logger.i(
            '[LyricsSourceManager] Registered cartridge: $name ($id) [priority: $priority, modes: ${supportedModes.map((m) => m.name).join(",")}]',
          );
        } catch (e, stack) {
          logger.e(
            '[LyricsSourceManager] Failed to load cartridge in ${folder.path}: $e',
            error: e,
            stackTrace: stack,
          );
        }
      }
    }

    logger.i(
      '[LyricsSourceManager] Cartridge loading complete. Total registered sources: ${_sources.length} (${_sources.keys.join(", ")})',
    );
  }

  /// Fetch lyrics using a specific source id.
  Future<LyricsResult?> fetchWithSource({
    required String sourceId,
    required GenericSong song,
    required LyricsSyncMode mode,
  }) async {
    final source = _sources[sourceId];
    if (source == null) {
      logger.w(
        '[LyricsSourceManager] Cartridge "$sourceId" not found in registered sources (${_sources.keys.join(", ")})',
      );
      return null;
    }

    try {
      final result = await source.getLyrics(song, mode);
      if (result != null) return result;
    } catch (e, stack) {
      logger.e(
        '[LyricsSourceManager] Source $sourceId threw exception: $e',
        error: e,
        stackTrace: stack,
      );
    }

    return null;
  }

  /// Reload all sources and re-scan the cartridges directories.
  Future<void> reload() async {
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
    _cartridgeDependencies.clear();
    _initialized = false;
    _initFuture = null;
    await initialize();
    notifyListeners();
  }

  /// Incrementally loads newly-compatible cartridges or unloads incompatible ones
  /// without disposing/reloading already-compatible cartridges.
  Future<void> syncMinVersionBypass({
    @visibleForTesting List<Directory>? directoriesOverride,
  }) async {
    if (AppVersionUtils.bypassMinAppVersion) {
      final beforeKeys = _sources.keys.toSet();
      try {
        await _loadDiskCartridges(directoriesOverride: directoriesOverride);
      } catch (e, stack) {
        logger.e(
          '[LyricsSourceManager] Error scanning lyrics cartridges during bypass sync: $e',
          error: e,
          stackTrace: stack,
        );
      }
      final changed =
          _sources.length != beforeKeys.length ||
          !_sources.keys.every(beforeKeys.contains);
      if (changed) {
        notifyListeners();
      }
      return;
    }

    final toRemove = <String>{};
    for (final entry in _cartridgeMinAppVersions.entries) {
      if (!AppVersionUtils.isAppVersionCompatible(entry.value)) {
        toRemove.add(entry.key);
      }
    }
    for (final entry in _cartridgeDependencies.entries) {
      if (toRemove.contains(entry.key) || entry.value.isEmpty) continue;
      final unsatisfied =
          await CartridgeDependencyValidator.checkDependenciesAsync(
            entry.value,
          );
      if (unsatisfied.isNotEmpty) {
        toRemove.add(entry.key);
      }
    }
    if (toRemove.isEmpty) return;

    for (final id in toRemove) {
      _cartridgeMinAppVersions.remove(id);
      _cartridgeDependencies.remove(id);
      final source = _sources.remove(id);
      source?.dispose();
      logger.i('[LyricsSourceManager] Unloaded incompatible lyrics cartridge: $id');
    }
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
    _cartridgeDependencies.clear();
    _initialized = false;
    super.dispose();
  }
}

// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/js_audio_source.dart';
import 'package:wisp/data/sources/audio/sources/youtube_audio_source.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

/// Central manager that discovers, loads, and coordinates modular audio streaming sources.
class AudioSourceManager extends ChangeNotifier {
  static final AudioSourceManager instance = AudioSourceManager._();
  AudioSourceManager._();

  final Map<String, AudioSource> _sources = {};
  final Map<String, String?> _cartridgeMinAppVersions = {};
  final Map<String, List<CartridgeDependency>> _cartridgeDependencies = {};
  final Map<String, String> _cartridgeDirectories = {};
  final Set<String> _explicitlyUninstalled = {};
  bool _initialized = false;
  Future<void>? _initFuture;
  bool _disposed = false;

  bool get isInitialized => _initialized;

  Map<String, AudioSource> get sources => Map.unmodifiable(_sources);

  List<AudioSource> get allSources => _sources.values.toList();

  AudioSource? getSource(String id) => _sources[id];

  /// Returns the disk directory path for a loaded cartridge, if known.
  String? getCartridgeDirectory(String id) => _cartridgeDirectories[id];

  /// Unregister and dispose a cartridge in memory and mark it as explicitly uninstalled
  void unregisterSource(String id) {
    _explicitlyUninstalled.add(id);
    final source = _sources.remove(id);
    _cartridgeMinAppVersions.remove(id);
    _cartridgeDependencies.remove(id);
    _cartridgeDirectories.remove(id);
    source?.dispose();
    logger.i('[AudioSourceManager] Unregistered and disposed audio cartridge: $id');
    notifyListeners();
  }

  @visibleForTesting
  Future<void> loadDiskCartridgesForTesting(List<Directory> dirs) =>
      _loadDiskCartridges(directoriesOverride: dirs);

  @visibleForTesting
  void registerSourceForTesting(AudioSource source) {
    _sources[source.id] = source;
    _initialized = true;
    notifyListeners();
  }

  @visibleForTesting
  void registerCartridgeDirectoryForTesting(String id, String directoryPath) {
    _cartridgeDirectories[id] = directoryPath;
  }

  @visibleForTesting
  void resetForTesting() {
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
    _cartridgeDependencies.clear();
    _cartridgeDirectories.clear();
    _explicitlyUninstalled.clear();
    _initialized = false;
    _initFuture = null;
  }

  /// Clear the uninstalled flag (e.g. when reinstalling)
  void clearUninstalled(String id) {
    _explicitlyUninstalled.remove(id);
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initFuture ??= _doInitialize();
    await _initFuture;
  }

  Future<Directory> getCartridgesDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'cartridges', 'audio'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _doInitialize() async {
    logger.i('[AudioSourceManager] Initializing audio sources...');

    // Ensure AuthSourceManager is initialized first so dependency validation (e.g. auth/spotify) succeeds
    await AuthSourceManager.instance.initialize();

    // 1. Register built-in YouTube source
    if (!_explicitlyUninstalled.contains('youtube') && !_sources.containsKey('youtube')) {
      final ytSource = YouTubeAudioSource();
      await ytSource.initialize();
      _sources['youtube'] = ytSource;
    }

    // 2. Discover disk cartridges
    try {
      await _loadDiskCartridges();
    } catch (e, stack) {
      logger.e('[AudioSourceManager] Error scanning audio cartridges: $e', error: e, stackTrace: stack);
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> _loadDiskCartridges({
    List<Directory>? directoriesOverride,
  }) async {
    final List<Directory> searchDirs;
    if (directoriesOverride != null) {
      searchDirs = directoriesOverride;
    } else {
      final userDir = await getCartridgesDirectory();
      searchDirs = <Directory>[userDir];

      await PreferencesProvider.isBypassCartridgeMinVersionEnabledStatic();
      final autoRegisterDev =
          await PreferencesProvider.isAutoRegisterLocalCartridgesEnabledStatic();
      if (autoRegisterDev) {
        final devPaths = [
          p.join(Directory.current.path, 'cartridges', 'audio'),
          p.join(Directory.current.path, '..', '..', 'cartridges', 'audio'),
          p.join(Directory.current.path, '..', 'cartridges', 'audio'),
        ];
        for (final devPath in devPaths) {
          final devDir = Directory(devPath);
          if (await devDir.exists() &&
              !searchDirs.any((d) => p.equals(d.path, devDir.path))) {
            searchDirs.add(devDir);
          }
        }
      }
    }

    for (final baseDir in searchDirs) {
      if (!await baseDir.exists()) continue;
      await for (final folder in baseDir.list()) {
        if (folder is! Directory) continue;
        final manifestFile = File(p.join(folder.path, 'manifest.json'));
        if (!await manifestFile.exists()) continue;

        try {
          final manifestJson =
              jsonDecode(await manifestFile.readAsString())
                  as Map<String, dynamic>;
          final id = manifestJson['id'] as String? ?? p.basename(folder.path);
          if (_explicitlyUninstalled.contains(id)) {
            logger.d('[AudioSourceManager] Skipping uninstalled cartridge: $id');
            continue;
          }

          final minAppVer =
              (manifestJson['minAppVersion'] ??
                      manifestJson['min_app_version'])
                  ?.toString();
          if (!AppVersionUtils.isAppVersionCompatible(minAppVer)) {
            logger.w(
              '[AudioSourceManager] Skipping cartridge "$id": requires wisp v$minAppVer',
            );
            continue;
          }

          final entryName =
              manifestJson['entry'] as String? ?? 'index.js';
          final service = manifestJson['service'] as String? ?? id;
          final name = manifestJson['name'] as String? ?? id;
          final description = manifestJson['description'] as String? ?? '';
          final priority = (manifestJson['priority'] as num?)?.toInt() ?? 0;
          final supportsIsrcSearch = manifestJson['supportsIsrcSearch'] is bool
              ? manifestJson['supportsIsrcSearch'] as bool
              : true;
          final supportsEpisodes = manifestJson['supportsEpisodes'] is bool
              ? manifestJson['supportsEpisodes'] as bool
              : false;

          final scriptFile = File(p.join(folder.path, entryName));
          if (!await scriptFile.exists()) continue;
          final script = await scriptFile.readAsString();

          final deps = CartridgeDependency.parseList(
            manifestJson['dependencies'],
          );
          if (deps.isNotEmpty) {
            final unsatisfied =
                await CartridgeDependencyValidator.checkDependenciesAsync(deps);
            if (unsatisfied.isNotEmpty) {
              logger.w(
                '[AudioSourceManager] Skipping cartridge "$id" due to unsatisfied dependencies: '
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

          final rawQualities =
              (manifestJson['supportedQualities'] as List?)?.cast<String>() ??
                  ['standard', 'high'];
          final qualities = rawQualities
              .map((q) => AudioQuality.fromString(q))
              .toSet();

          if (_sources.containsKey(id)) {
            logger.d(
              '[AudioSourceManager] Cartridge $id already registered, skipping duplicate',
            );
            continue;
          }

          final source = JsAudioSource(
            id: id,
            name: name,
            description: description,
            priority: priority,
            supportsIsrcSearch: supportsIsrcSearch,
            supportsEpisodes: supportsEpisodes,
            supportedQualities: qualities,
            serviceId: service,
            allowedServices: allowedServices,
            permissions: permissions,
            script: script,
          );
          await source.initialize();
          _sources[id] = source;
          _cartridgeMinAppVersions[id] = minAppVer;
          _cartridgeDependencies[id] = deps;
          _cartridgeDirectories[id] = folder.path;
          logger.i('[AudioSourceManager] Registered audio cartridge: $id');
        } catch (e) {
          logger.w(
            '[AudioSourceManager] Failed loading audio cartridge in ${folder.path}: $e',
          );
        }
      }
    }
  }

  /// Returns enabled audio sources ordered by user priority preferences.
  List<AudioSource> getOrderedSources(
    PreferencesProvider? prefs, {
    List<String>? customOrderOverride,
    Set<String>? disabledIdsOverride,
  }) {
    final rawOrder =
        customOrderOverride ??
        prefs?.getCartridgeOrder('audio') ??
        const <String>[];
    final customOrder = rawOrder.map((e) => e.toLowerCase()).toList();
    final disabled =
        disabledIdsOverride?.map((e) => e.toLowerCase()).toSet();

    final active = _sources.values.where((source) {
      if (prefs != null) {
        return prefs.isCartridgeEnabled(source.id, type: 'audio');
      }
      if (disabled != null) {
        final lower = source.id.toLowerCase();
        if (disabled.contains('audio:$lower') || disabled.contains(lower)) {
          return false;
        }
      }
      return true;
    }).toList();

    active.sort((a, b) {
      final aIdx = customOrder.indexOf(a.id.toLowerCase());
      final bIdx = customOrder.indexOf(b.id.toLowerCase());
      if (aIdx >= 0 && bIdx >= 0) return aIdx.compareTo(bIdx);
      if (aIdx >= 0) return -1;
      if (bIdx >= 0) return 1;
      return b.priority.compareTo(a.priority);
    });

    return active;
  }

  /// Asynchronous variant that reads persisted priority order and disabled
  /// cartridge IDs from [SharedPreferences] when [prefs] is null.
  Future<List<AudioSource>> getOrderedSourcesAsync([
    PreferencesProvider? prefs,
  ]) async {
    if (prefs != null) {
      return getOrderedSources(prefs);
    }
    final customOrder = await PreferencesProvider.getCartridgeOrderStatic('audio');
    final disabledIds =
        await PreferencesProvider.getDisabledCartridgeIdsStatic();
    return getOrderedSources(
      null,
      customOrderOverride: customOrder,
      disabledIdsOverride: disabledIds.toSet(),
    );
  }

  Future<void> reload() async {
    for (final source in _sources.values) {
      if (!source.isBuiltIn) {
        source.dispose();
      }
    }
    _sources.removeWhere((id, source) => !source.isBuiltIn);
    _cartridgeMinAppVersions.clear();
    _cartridgeDependencies.clear();
    _cartridgeDirectories.clear();
    _initialized = false;
    _initFuture = null;
    await initialize();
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
          '[AudioSourceManager] Error scanning audio cartridges during bypass sync: $e',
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
      final unsatisfied = await CartridgeDependencyValidator.checkDependenciesAsync(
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
      _cartridgeDirectories.remove(id);
      final source = _sources.remove(id);
      source?.dispose();
      logger.i('[AudioSourceManager] Unloaded incompatible audio cartridge: $id');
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
    _cartridgeDirectories.clear();
    super.dispose();
  }
}


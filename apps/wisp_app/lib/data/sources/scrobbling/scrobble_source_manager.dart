// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/scrobble_models.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/scrobbling/js_scrobble_source.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

/// Central manager that discovers, loads, and coordinates modular scrobbling cartridges.
///
/// Unlike metadata/audio/lyrics managers (which pick a winner by priority),
/// scrobbling uses a fan-out model where every enabled cartridge receives events.
class ScrobbleSourceManager extends ChangeNotifier {
  static final ScrobbleSourceManager instance = ScrobbleSourceManager._();

  ScrobbleSourceManager._();

  final Map<String, ScrobbleSource> _sources = {};
  final Map<String, String?> _cartridgeMinAppVersions = {};
  final Map<String, List<CartridgeDependency>> _cartridgeDependencies = {};
  final Set<String> _explicitlyUninstalled = {};
  bool _initialized = false;
  Future<void>? _initFuture;
  bool _disposed = false;

  bool get isInitialized => _initialized;

  Map<String, ScrobbleSource> get sources => Map.unmodifiable(_sources);

  List<ScrobbleSource> get allSources => _sources.values.toList();

  List<ScrobbleSource> getEnabledSources(PreferencesProvider? prefs) {
    final list = _sources.values.where((s) {
      if (prefs != null &&
          !prefs.isCartridgeEnabled(s.id, type: 'scrobbling')) {
        return false;
      }
      return true;
    }).toList();
    list.sort((a, b) {
      final prioDiff = b.priority.compareTo(a.priority);
      if (prioDiff != 0) return prioDiff;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  void unregisterSource(String id) {
    _explicitlyUninstalled.add(id);
    final removed = _sources.remove(id);
    _cartridgeMinAppVersions.remove(id);
    _cartridgeDependencies.remove(id);
    removed?.dispose();
    logger.i('[ScrobbleSourceManager] Unregistered scrobbling cartridge: $id');
    _safeNotify();
  }

  void clearUninstalled(String id) {
    _explicitlyUninstalled.remove(id);
  }

  @visibleForTesting
  void registerSourceForTesting(ScrobbleSource source) {
    _sources[source.id] = source;
    _initialized = true;
    _safeNotify();
  }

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

  @visibleForTesting
  Future<void> loadDiskCartridgesForTesting(
    List<Directory> directories, {
    PreferencesProvider? preferences,
  }) {
    return _loadDiskCartridges(
      directoriesOverride: directories,
      preferencesOverride: preferences,
    );
  }

  Future<void> initialize() {
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    logger.i('[ScrobbleSourceManager] Initializing scrobbling sources...');
    try {
      await _loadDiskCartridges();
    } catch (e, stack) {
      logger.e(
        '[ScrobbleSourceManager] Error loading external cartridges: $e',
        error: e,
        stackTrace: stack,
      );
    }
    _initialized = true;
    logger.i(
      '[ScrobbleSourceManager] Initialized with ${_sources.length} sources: '
      '${_sources.keys.isEmpty ? "(none)" : _sources.keys.join(", ")}',
    );
    _safeNotify();
  }

  Future<void> reload() async {
    logger.i('[ScrobbleSourceManager] Reloading scrobbling cartridges...');
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
    _cartridgeDependencies.clear();
    _initFuture = null;
    _initialized = false;
    await initialize();
  }

  Future<Directory> getCartridgesDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'cartridges', 'scrobbling'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _loadDiskCartridges({
    List<Directory>? directoriesOverride,
    PreferencesProvider? preferencesOverride,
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
        final potentialDevPaths = [
          p.join(Directory.current.path, 'cartridges', 'scrobbling'),
          p.join(
            Directory.current.path,
            '..',
            '..',
            'cartridges',
            'scrobbling',
          ),
          p.join(Directory.current.path, '..', 'cartridges', 'scrobbling'),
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
          final declaredType = (manifestJson['type'] as String? ?? '')
              .trim()
              .toLowerCase();
          if (declaredType.isNotEmpty && declaredType != 'scrobbling') {
            continue;
          }

          final id = manifestJson['id'] as String? ?? p.basename(folder.path);
          if (_explicitlyUninstalled.contains(id)) continue;

          final minAppVer =
              (manifestJson['minAppVersion'] ??
                      manifestJson['min_app_version'])
                  ?.toString();
          if (!AppVersionUtils.isAppVersionCompatible(minAppVer)) {
            logger.w(
              '[ScrobbleSourceManager] Skipping scrobbling cartridge "$id": requires wisp v$minAppVer',
            );
            continue;
          }

          final name = manifestJson['name'] as String? ?? id;
          final description = manifestJson['description'] as String?;
          final entryName = manifestJson['entry'] as String? ?? 'index.js';
          final priority = (manifestJson['priority'] as num?)?.toInt() ?? 0;
          final service = manifestJson['service'] as String?;
          final capabilities = ScrobbleCapability.parseList(
            manifestJson['capabilities'],
          );
          final supportedSources =
              (manifestJson['supportedSources'] as List?)
                  ?.map((e) => e.toString().trim().toLowerCase())
                  .where((s) => s.isNotEmpty)
                  .toSet() ??
              const <String>{};

          final deps = CartridgeDependency.parseList(
            manifestJson['dependencies'],
          );
          if (deps.isNotEmpty) {
            final unsatisfied =
                await CartridgeDependencyValidator.checkDependenciesAsync(
                  deps,
                  preferences: preferencesOverride,
                );
            if (unsatisfied.isNotEmpty) {
              logger.w(
                '[ScrobbleSourceManager] Skipping scrobbling cartridge "$id" due to unsatisfied dependencies: '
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
              '[ScrobbleSourceManager] Entry script $entryName not found in ${folder.path}',
            );
            continue;
          }

          if (_sources.containsKey(id)) continue;

          final script = await scriptFile.readAsString();
          final source = JsScrobbleSource(
            id: id,
            name: name,
            description: description,
            serviceId: service,
            capabilities: capabilities,
            supportedSources: supportedSources,
            priority: priority,
            allowedServices: allowedServices,
            permissions: permissions,
            script: script,
          );
          await source.initialize();
          _sources[id] = source;
          _cartridgeMinAppVersions[id] = minAppVer;
          _cartridgeDependencies[id] = deps;
          logger.i(
            '[ScrobbleSourceManager] Registered cartridge: $name ($id) '
            '[caps: ${capabilities.map((c) => c.value).join(",")}, '
            'sources: ${supportedSources.isEmpty ? "*" : supportedSources.join(",")}]',
          );
        } catch (e, stack) {
          logger.e(
            '[ScrobbleSourceManager] Failed to load cartridge in ${folder.path}: $e',
            error: e,
            stackTrace: stack,
          );
        }
      }
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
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
    super.dispose();
  }
}

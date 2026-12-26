// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

/// Central manager that discovers, loads, and coordinates modular authentication sources.
class AuthSourceManager extends ChangeNotifier {
  static final AuthSourceManager instance = AuthSourceManager._();
  AuthSourceManager._();

  final Map<String, JsAuthSource> _sources = {};
  final Map<String, String?> _cartridgeMinAppVersions = {};
  final Set<String> _explicitlyUninstalled = {};
  bool _initialized = false;
  Future<void>? _initFuture;
  bool _disposed = false;

  bool get isInitialized => _initialized;
  Map<String, JsAuthSource> get sources => Map.unmodifiable(_sources);

  void unregisterSource(String id) {
    final key = id.trim().toLowerCase();
    _explicitlyUninstalled.add(key);
    final source = _sources.remove(key);
    _cartridgeMinAppVersions.remove(key);
    source?.dispose();
    logger.i('[AuthSourceManager] Unregistered auth cartridge: $key');
    notifyListeners();
  }

  void clearUninstalled(String id) {
    _explicitlyUninstalled.remove(id.trim().toLowerCase());
  }

  @visibleForTesting
  Future<void> loadDirectoryForTesting(Directory dir) => _loadDirectory(dir);

  @visibleForTesting
  void resetForTesting() {
    for (final s in _sources.values) {
      s.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
    _explicitlyUninstalled.clear();
    _initialized = false;
    _initFuture = null;
  }

  JsAuthSource? getAuthSource(String serviceOrId) {
    final key = serviceOrId.trim().toLowerCase();
    if (_sources.containsKey(key)) return _sources[key];
    for (final s in _sources.values) {
      if (s.serviceId.toLowerCase() == key || s.id.toLowerCase() == key) {
        return s;
      }
    }
    return null;
  }

  Future<void> login(String serviceOrId) async {
    final auth = getAuthSource(serviceOrId);
    if (auth != null) {
      await auth.login();
    } else {
      logger.w('[AuthSourceManager] No auth cartridge found for $serviceOrId');
    }
  }

  Future<void> logout(String serviceOrId) async {
    final auth = getAuthSource(serviceOrId);
    if (auth != null) {
      await auth.logout();
    }
  }

  Future<Map<String, dynamic>?> getTokens(
    String serviceOrId, {
    bool forceRefresh = false,
  }) async {
    final auth = getAuthSource(serviceOrId);
    if (auth != null) {
      return await auth.getTokens(forceRefresh: forceRefresh);
    }
    return null;
  }

  Future<void> initialize() {
    return _initFuture ??= _doInitialize();
  }

  Future<void> reload() async {
    for (final s in _sources.values) {
      s.dispose();
    }
    _sources.clear();
    _cartridgeMinAppVersions.clear();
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
      await _loadDiskCartridges(directoriesOverride: directoriesOverride);
      final changed =
          _sources.length != beforeKeys.length ||
          !_sources.keys.every(beforeKeys.contains);
      if (changed) {
        notifyListeners();
      }
      return;
    }

    final toRemove = <String>[];
    for (final entry in _cartridgeMinAppVersions.entries) {
      if (!AppVersionUtils.isAppVersionCompatible(entry.value)) {
        toRemove.add(entry.key);
      }
    }
    if (toRemove.isEmpty) return;

    for (final key in toRemove) {
      _cartridgeMinAppVersions.remove(key);
      final source = _sources.remove(key);
      source?.dispose();
      logger.i('[AuthSourceManager] Unloaded incompatible auth cartridge: $key');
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
    super.dispose();
  }

  Future<Directory> getCartridgesDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'cartridges', 'auth'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _doInitialize() async {
    logger.i('[AuthSourceManager] Initializing auth cartridges...');
    try {
      await _loadDiskCartridges();
    } catch (e, stack) {
      logger.e(
        '[AuthSourceManager] Error initializing: $e',
        error: e,
        stackTrace: stack,
      );
    }
    _initialized = true;
    logger.i('[AuthSourceManager] Initialized with ${_sources.length} sources');
    notifyListeners();
  }

  Future<void> _loadDiskCartridges({
    List<Directory>? directoriesOverride,
  }) async {
    if (directoriesOverride != null) {
      for (final d in directoriesOverride) {
        await _loadDirectory(d);
      }
      return;
    }

    final userDir = await getCartridgesDirectory();
    await _loadDirectory(userDir);

    await PreferencesProvider.isBypassCartridgeMinVersionEnabledStatic();
    final autoRegisterDev =
        await PreferencesProvider.isAutoRegisterLocalCartridgesEnabledStatic();
    if (autoRegisterDev) {
      final devPaths = [
        p.join(Directory.current.path, 'cartridges', 'auth'),
        p.join(Directory.current.path, '..', '..', 'cartridges', 'auth'),
        p.join(Directory.current.path, '..', 'cartridges', 'auth'),
      ];
      for (final dp in devPaths) {
        final d = Directory(dp);
        if (await d.exists() && !p.equals(d.path, userDir.path)) {
          await _loadDirectory(d);
          break;
        }
      }
    }
  }

  Future<void> _loadDirectory(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is Directory) {
        final manifestFile = File(p.join(entity.path, 'manifest.json'));
        if (!await manifestFile.exists()) continue;
        try {
          final manifest =
              jsonDecode(await manifestFile.readAsString())
                  as Map<String, dynamic>;
          final id = manifest['id'] as String? ?? p.basename(entity.path);
          final key = id.trim().toLowerCase();
          if (_explicitlyUninstalled.contains(key)) continue;
          if (_sources.containsKey(key)) {
            logger.d(
              '[AuthSourceManager] Cartridge $key already registered from higher-priority directory, skipping',
            );
            continue;
          }

          final minAppVer =
              (manifest['minAppVersion'] ?? manifest['min_app_version'])
                  ?.toString();
          if (!AppVersionUtils.isAppVersionCompatible(minAppVer)) {
            logger.w(
              '[AuthSourceManager] Skipping cartridge "$id": requires wisp v$minAppVer',
            );
            continue;
          }

          final manifestEntry = (manifest['entry'] as String?)?.trim();
          final entryFile = (manifestEntry != null && manifestEntry.isNotEmpty)
              ? manifestEntry
              : 'index.js';
          final scriptFile = File(p.join(entity.path, entryFile));
          if (!await scriptFile.exists()) continue;

          final name = manifest['name'] as String? ?? id;
          final serviceId = manifest['service'] as String? ?? id;
          final deps = CartridgeDependency.parseList(manifest['dependencies']);
          final allowedServices =
              CartridgeDependencyValidator.resolveAllowedServices(
                id: id,
                service: serviceId,
                dependencies: deps,
              );
          final permissions = CartridgeDependencyValidator.parsePermissions(
            manifest['permissions'],
          );
          final script = await scriptFile.readAsString();

          final source = JsAuthSource(
            id: id,
            name: name,
            serviceId: serviceId,
            allowedServices: allowedServices,
            permissions: permissions,
            script: script,
          );
          await source.initialize();
          _sources[key] = source;
          _cartridgeMinAppVersions[key] = minAppVer;
        } catch (e) {
          logger.e(
            '[AuthSourceManager] Failed loading auth cartridge at ${entity.path}: $e',
          );
        }
      }
    }
  }
}

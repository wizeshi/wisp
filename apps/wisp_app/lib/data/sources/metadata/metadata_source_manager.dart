// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_capability.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'js_metadata_source.dart';

/// Manages modular metadata sources discovered from user storage and repo packages.
class MetadataSourceManager extends ChangeNotifier {
  static final MetadataSourceManager instance = MetadataSourceManager._();
  MetadataSourceManager._();

  final Map<String, JsMetadataSource> _sources = {};
  final Map<String, String?> _cartridgeMinAppVersions = {};
  final Map<String, List<CartridgeDependency>> _cartridgeDependencies = {};
  final Set<String> _explicitlyUninstalled = {};
  bool _initialized = false;
  Future<void>? _initFuture;
  bool _disposed = false;

  bool get isInitialized => _initialized;

  Map<String, JsMetadataSource> get sources => Map.unmodifiable(_sources);

  JsMetadataSource? get defaultSource =>
      _sources['spotify'] ??
      (_sources.isNotEmpty ? _sources.values.first : null);

  /// Unregister and dispose a cartridge in memory and mark it as explicitly uninstalled
  void unregisterSource(String id) {
    _explicitlyUninstalled.add(id);
    final source = _sources.remove(id);
    _cartridgeMinAppVersions.remove(id);
    _cartridgeDependencies.remove(id);
    source?.dispose();
    logger.i(
      '[MetadataSourceManager] Unregistered and disposed metadata cartridge: $id',
    );
    notifyListeners();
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
    final dir = Directory(p.join(supportDir.path, 'cartridges', 'metadata'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _doInitialize() async {
    try {
      await _loadDiskCartridges();
    } catch (e, stack) {
      logger.e(
        '[MetadataSourceManager] Error scanning metadata cartridges: $e',
        error: e,
        stackTrace: stack,
      );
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
          p.join(Directory.current.path, 'cartridges', 'metadata'),
          p.join(Directory.current.path, '..', '..', 'cartridges', 'metadata'),
          p.join(Directory.current.path, '..', 'cartridges', 'metadata'),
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
            logger.d(
              '[MetadataSourceManager] Skipping uninstalled cartridge: $id',
            );
            continue;
          }
          final minAppVer =
              (manifestJson['minAppVersion'] ??
                      manifestJson['min_app_version'])
                  ?.toString();
          if (!AppVersionUtils.isAppVersionCompatible(minAppVer)) {
            logger.w(
              '[MetadataSourceManager] Skipping cartridge "$id": requires wisp v$minAppVer',
            );
            continue;
          }
          final entryName = manifestJson['entry'] as String? ?? 'index.js';
          final service = manifestJson['service'] as String? ?? id;
          final name = manifestJson['name'] as String? ?? id;
          final displayName = manifestJson['displayName'] as String? ?? name;
          final description = manifestJson['description'] as String? ?? '';
          final iconURL = manifestJson['iconURL'] as String? ?? '';
          final logoURL = manifestJson['logoURL'] as String? ?? '';

          final scriptFile = File(p.join(folder.path, entryName));
          if (!await scriptFile.exists()) continue;
          final script = await scriptFile.readAsString();
          final deps = CartridgeDependency.parseList(
            manifestJson['dependencies'],
          );
          if (deps.isNotEmpty) {
            final unsatisfied =
                await CartridgeDependencyValidator.checkDependenciesAsync(
                  deps,
                );
            if (unsatisfied.isNotEmpty) {
              logger.w(
                '[MetadataSourceManager] Skipping cartridge "$id" due to unsatisfied dependencies: '
                '${unsatisfied.map((u) => u.message).join('; ')}',
              );
              continue;
            }
          }
          final hasAuthDep = deps.any((d) => d.type == 'auth');
          final supportsAuth =
              manifestJson['auth'] as bool? ??
              hasAuthDep || (manifestJson['service'] != null);
          final allowedServices =
              CartridgeDependencyValidator.resolveAllowedServices(
                id: id,
                service: service,
                dependencies: deps,
              );
          final permissions = CartridgeDependencyValidator.parsePermissions(
            manifestJson['permissions'],
          );

          final rawCaps =
              (manifestJson['capabilities'] as List?)?.cast<String>() ?? [];
          final Set<MetadataCapability>? parsedCaps = rawCaps.isNotEmpty
              ? rawCaps
                    .map((c) => MetadataCapability.fromString(c))
                    .whereType<MetadataCapability>()
                    .toSet()
              : null;

          // Installed cartridges (user support dir) are added first in searchDirs.
          // Don't let a dev-workspace dir override an already-registered source,
          // so that a freshly installed update isn't silently rolled back.
          if (_sources.containsKey(id)) {
            logger.d(
              '[MetadataSourceManager] Cartridge $id already registered from higher-priority directory, skipping',
            );
            continue;
          }

          final source = JsMetadataSource(
            cartridgeId: id,
            serviceId: service,
            allowedServices: allowedServices,
            permissions: permissions,
            name: name,
            displayName: displayName,
            description: description,
            iconURL: iconURL,
            logoURL: logoURL,
            supportsAuth: supportsAuth,
            capabilities: parsedCaps,
            customScript: script,
            scriptPath: scriptFile.path,
          );
          await source.initialize();
          _sources[id] = source;
          _cartridgeMinAppVersions[id] = minAppVer;
          _cartridgeDependencies[id] = deps;
          logger.i(
            '[MetadataSourceManager] Registered metadata cartridge: $id',
          );
        } catch (e) {
          logger.w(
            '[MetadataSourceManager] Failed loading cartridge in ${folder.path}: $e',
          );
        }
      }
    }
  }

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
          '[MetadataSourceManager] Error scanning metadata cartridges during bypass sync: $e',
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
      logger.i(
        '[MetadataSourceManager] Unloaded incompatible metadata cartridge: $id',
      );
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
    super.dispose();
  }
}

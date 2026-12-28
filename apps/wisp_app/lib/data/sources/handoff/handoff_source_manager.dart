// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';
import 'package:wisp/data/sources/handoff/js_handoff_source.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

/// Central manager that discovers, loads, and coordinates modular `"handoff"`
/// cartridges (e.g. Spotify Connect) alongside wisp's built-in LAN Handoff.
class HandoffSourceManager extends ChangeNotifier {
  static final HandoffSourceManager instance = HandoffSourceManager._();

  HandoffSourceManager._();

  final Map<String, HandoffSource> _sources = {};
  final Map<String, List<StreamSubscription<dynamic>>> _sourceSubs = {};
  final Map<String, HandoffClusterSnapshot> _latestClusters = {};
  final Map<String, HandoffConnectionStatus> _latestStatuses = {};
  final Set<String> _explicitlyUninstalled = {};

  final StreamController<HandoffClusterSnapshot> _clusterController =
      StreamController<HandoffClusterSnapshot>.broadcast();
  final StreamController<HandoffConnectionStatus> _statusController =
      StreamController<HandoffConnectionStatus>.broadcast();
  final StreamController<HandoffIncomingCommand> _commandController =
      StreamController<HandoffIncomingCommand>.broadcast();
  final StreamController<({String cartridgeId, String reason})>
  _yieldController =
      StreamController<({String cartridgeId, String reason})>.broadcast();

  bool _initialized = false;
  Future<void>? _initFuture;
  bool _disposed = false;

  bool get isInitialized => _initialized;

  Map<String, HandoffSource> get sources => Map.unmodifiable(_sources);

  List<HandoffSource> get allSources => _sources.values.toList();

  Map<String, HandoffClusterSnapshot> get latestClusters =>
      Map.unmodifiable(_latestClusters);

  Map<String, HandoffConnectionStatus> get latestStatuses =>
      Map.unmodifiable(_latestStatuses);

  Stream<HandoffClusterSnapshot> get onCluster => _clusterController.stream;
  Stream<HandoffConnectionStatus> get onStatus => _statusController.stream;
  Stream<HandoffIncomingCommand> get onCommand => _commandController.stream;
  Stream<({String cartridgeId, String reason})> get onYield =>
      _yieldController.stream;

  HandoffSource? getSource(String id) => _sources[id];

  List<HandoffSource> getEnabledSources(PreferencesProvider? prefs) {
    final list = _sources.values.where((s) {
      if (prefs != null && !prefs.isCartridgeEnabled(s.id, type: 'handoff')) {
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

  void _attachSource(HandoffSource source) {
    _detachSource(source.id);
    _latestStatuses[source.id] = source.status;
    final existingCluster = source.latestCluster;
    if (existingCluster != null) {
      _latestClusters[source.id] = existingCluster;
    }
    _sourceSubs[source.id] = [
      source.clusterStream.listen((cluster) {
        _latestClusters[source.id] = cluster;
        if (!_clusterController.isClosed) {
          _clusterController.add(cluster);
        }
        _safeNotify();
      }),
      source.statusStream.listen((status) {
        _latestStatuses[source.id] = status;
        if (!_statusController.isClosed) {
          _statusController.add(status);
        }
        _safeNotify();
      }),
      source.commandStream.listen((cmd) {
        if (!_commandController.isClosed) {
          _commandController.add(cmd);
        }
      }),
      source.yieldStream.listen((reason) {
        if (!_yieldController.isClosed) {
          _yieldController.add((cartridgeId: source.id, reason: reason));
        }
      }),
    ];
  }

  void _detachSource(String id) {
    final subs = _sourceSubs.remove(id);
    if (subs != null) {
      for (final sub in subs) {
        unawaited(sub.cancel());
      }
    }
  }

  void unregisterSource(String id) {
    _explicitlyUninstalled.add(id);
    _detachSource(id);
    _latestClusters.remove(id);
    _latestStatuses.remove(id);
    final removed = _sources.remove(id);
    removed?.dispose();
    logger.i('[HandoffSourceManager] Unregistered handoff cartridge: $id');
    _safeNotify();
  }

  void clearUninstalled(String id) {
    _explicitlyUninstalled.remove(id);
  }

  @visibleForTesting
  void registerSourceForTesting(HandoffSource source) {
    _sources[source.id] = source;
    _attachSource(source);
    _initialized = true;
    _safeNotify();
  }

  @visibleForTesting
  void resetForTesting() {
    for (final id in _sources.keys.toList()) {
      _detachSource(id);
    }
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _latestClusters.clear();
    _latestStatuses.clear();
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
    logger.i('[HandoffSourceManager] Initializing handoff sources...');
    try {
      await _loadDiskCartridges();
    } catch (e, stack) {
      logger.e(
        '[HandoffSourceManager] Error loading external cartridges: $e',
        error: e,
        stackTrace: stack,
      );
    }
    _initialized = true;
    logger.i(
      '[HandoffSourceManager] Initialized with ${_sources.length} sources: '
      '${_sources.keys.isEmpty ? "(none)" : _sources.keys.join(", ")}',
    );
    _safeNotify();
  }

  Future<void> reload() async {
    logger.i('[HandoffSourceManager] Reloading handoff cartridges...');
    for (final id in _sources.keys.toList()) {
      _detachSource(id);
    }
    for (final source in _sources.values) {
      try {
        await source.stop();
      } catch (_) {}
      source.dispose();
    }
    _sources.clear();
    _latestClusters.clear();
    _latestStatuses.clear();
    _initFuture = null;
    _initialized = false;
    await initialize();
  }

  Future<Directory> getCartridgesDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'cartridges', 'handoff'));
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
          p.join(Directory.current.path, 'cartridges', 'handoff'),
          p.join(Directory.current.path, '..', '..', 'cartridges', 'handoff'),
          p.join(Directory.current.path, '..', 'cartridges', 'handoff'),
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
          if (declaredType.isNotEmpty && declaredType != 'handoff') {
            continue;
          }

          final id = manifestJson['id'] as String? ?? p.basename(folder.path);
          if (_explicitlyUninstalled.contains(id)) continue;

          final minAppVer =
              (manifestJson['minAppVersion'] ?? manifestJson['min_app_version'])
                  ?.toString();
          if (!AppVersionUtils.isAppVersionCompatible(minAppVer)) {
            logger.w(
              '[HandoffSourceManager] Skipping handoff cartridge "$id": requires wisp v$minAppVer',
            );
            continue;
          }

          final name = manifestJson['name'] as String? ?? id;
          final description = manifestJson['description'] as String?;
          final entryName = manifestJson['entry'] as String? ?? 'index.js';
          final priority = (manifestJson['priority'] as num?)?.toInt() ?? 0;
          final service = manifestJson['service'] as String?;
          final capabilities = HandoffCapability.parseList(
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
                '[HandoffSourceManager] Skipping handoff cartridge "$id" due to unsatisfied dependencies: '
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
              '[HandoffSourceManager] Entry script $entryName not found in ${folder.path}',
            );
            continue;
          }

          if (_sources.containsKey(id)) continue;

          final script = await scriptFile.readAsString();
          final source = JsHandoffSource(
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
          _attachSource(source);
          logger.i(
            '[HandoffSourceManager] Registered cartridge: $name ($id) '
            '[caps: ${capabilities.map((c) => c.value).join(",")}, '
            'perms: ${permissions.join(",")}]',
          );
        } catch (e, stack) {
          logger.e(
            '[HandoffSourceManager] Failed to load cartridge in ${folder.path}: $e',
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
    for (final id in _sources.keys.toList()) {
      _detachSource(id);
    }
    for (final source in _sources.values) {
      source.dispose();
    }
    _sources.clear();
    _latestClusters.clear();
    _latestStatuses.clear();
    unawaited(_clusterController.close());
    unawaited(_statusController.close());
    unawaited(_commandController.close());
    unawaited(_yieldController.close());
    super.dispose();
  }
}

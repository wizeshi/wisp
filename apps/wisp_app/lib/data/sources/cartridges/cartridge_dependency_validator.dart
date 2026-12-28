// Copyright © 2026 wizeshi

library;

import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

enum DependencyStatus {
  satisfied,
  missing,
  disabled,
  versionMismatch,
}

class DependencyCheckResult {
  final String rawDependency; // e.g. "auth/spotify"
  final String type; // e.g. "auth"
  final String id; // e.g. "spotify"
  final DependencyStatus status;
  final String message;

  const DependencyCheckResult({
    required this.rawDependency,
    required this.type,
    required this.id,
    required this.status,
    required this.message,
  });

  bool get isSatisfied => status == DependencyStatus.satisfied;
}

class DependentCartridgeInfo {
  final String type; // 'metadata', 'lyrics', 'auth', 'audio'
  final String id;
  final String name;

  const DependentCartridgeInfo({
    required this.type,
    required this.id,
    required this.name,
  });

  @override
  String toString() => '$name ($type/$id)';
}

class CartridgeDependencyValidator {
  CartridgeDependencyValidator._();

  /// Computes the set of service IDs a cartridge is authorized to access based on
  /// its own `id`/`service` and any declared `auth/*` dependencies.
  static Set<String> resolveAllowedServices({
    required String id,
    String? service,
    List<CartridgeDependency> dependencies = const [],
  }) {
    final allowed = <String>{
      id.trim().toLowerCase(),
      if (service != null && service.trim().isNotEmpty)
        service.trim().toLowerCase(),
    };
    for (final dep in dependencies) {
      if (dep.type == 'auth') {
        allowed.add(dep.shortId);
        final authSource = AuthSourceManager.instance.getAuthSource(dep.shortId);
        if (authSource != null && authSource.serviceId.trim().isNotEmpty) {
          allowed.add(authSource.serviceId.trim().toLowerCase());
        }
      }
    }
    allowed.removeWhere((s) => s.isEmpty);
    return allowed;
  }

  /// Normalizes a cartridge manifest's optional `permissions` list.
  static Set<String> parsePermissions(dynamic raw) {
    if (raw is! List) return const <String>{};
    return raw
        .map((e) => e?.toString().trim().toLowerCase() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet();
  }

  /// Parse a dependency string like "auth/spotify" into (type, id).
  /// If no type prefix is specified, defaults to (null, id).
  static (String?, String) parseDependency(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      return (parts.first, parts.sublist(1).join('/'));
    }
    return (null, trimmed);
  }

  static bool _isAvailableInMemory(String effectiveType, String id) {
    switch (effectiveType) {
      case 'auth':
        return AuthSourceManager.instance.getAuthSource(id) != null;
      case 'metadata':
        return MetadataSourceManager.instance.sources.containsKey(id);
      case 'audio':
        return AudioSourceManager.instance.sources.containsKey(id);
      case 'lyrics':
        return LyricsSourceManager.instance.sources.containsKey(id);
      case 'scrobbling':
        return ScrobbleSourceManager.instance.sources.containsKey(id);
      case 'handoff':
        return HandoffSourceManager.instance.sources.containsKey(id);
      default:
        return false;
    }
  }

  /// Check whether a single dependency is satisfied synchronously.
  static DependencyCheckResult checkDependency(
    dynamic rawDependency, {
    PreferencesProvider? preferences,
  }) {
    final dep = rawDependency is CartridgeDependency
        ? rawDependency
        : CartridgeDependency.tryParse(rawDependency);
    final rawLabel = dep?.id ?? rawDependency.toString();
    final (type, id) = parseDependency(rawLabel);
    final effectiveType = type ?? 'auth';

    if (!_isAvailableInMemory(effectiveType, id)) {
      return DependencyCheckResult(
        rawDependency: rawLabel,
        type: effectiveType,
        id: id,
        status: DependencyStatus.missing,
        message: 'Required cartridge $rawLabel is not installed or available.',
      );
    }

    if (preferences != null) {
      final isEnabled = preferences.isCartridgeEnabled(id, type: effectiveType);
      if (!isEnabled) {
        return DependencyCheckResult(
          rawDependency: rawLabel,
          type: effectiveType,
          id: id,
          status: DependencyStatus.disabled,
          message: 'Required cartridge $rawLabel is disabled.',
        );
      }
    }

    return DependencyCheckResult(
      rawDependency: rawLabel,
      type: effectiveType,
      id: id,
      status: DependencyStatus.satisfied,
      message: 'Dependency $rawLabel is satisfied.',
    );
  }

  /// Check whether a single dependency is satisfied asynchronously (including `minVersion`).
  static Future<DependencyCheckResult> checkDependencyAsync(
    dynamic rawDependency, {
    PreferencesProvider? preferences,
  }) async {
    final dep = rawDependency is CartridgeDependency
        ? rawDependency
        : CartridgeDependency.tryParse(rawDependency);
    final rawLabel = dep?.id ?? rawDependency.toString();
    final (type, id) = parseDependency(rawLabel);
    final effectiveType = type ?? 'auth';

    if (!_isAvailableInMemory(effectiveType, id)) {
      return DependencyCheckResult(
        rawDependency: rawLabel,
        type: effectiveType,
        id: id,
        status: DependencyStatus.missing,
        message: 'Required cartridge $rawLabel is not installed or available.',
      );
    }

    final isEnabled = preferences != null
        ? preferences.isCartridgeEnabled(id, type: effectiveType)
        : await PreferencesProvider.isCartridgeEnabledStatic(
            id,
            type: effectiveType,
          );

    if (!isEnabled) {
      return DependencyCheckResult(
        rawDependency: rawLabel,
        type: effectiveType,
        id: id,
        status: DependencyStatus.disabled,
        message: 'Required cartridge $rawLabel is disabled.',
      );
    }

    if (dep?.minVersion != null) {
      final installedVersion = await _readInstalledVersion(effectiveType, id);
      if (installedVersion != null &&
          !AppVersionUtils.meetsMinVersion(installedVersion, dep!.minVersion)) {
        return DependencyCheckResult(
          rawDependency: rawLabel,
          type: effectiveType,
          id: id,
          status: DependencyStatus.versionMismatch,
          message:
              'Cartridge $rawLabel version $installedVersion does not meet minimum ${dep.minVersion}.',
        );
      }
    }

    return DependencyCheckResult(
      rawDependency: rawLabel,
      type: effectiveType,
      id: id,
      status: DependencyStatus.satisfied,
      message: 'Dependency $rawLabel is satisfied.',
    );
  }

  static Future<String?> _readInstalledVersion(String type, String id) async {
    try {
      final baseDir =
          await CartridgesRepositoryService.instance.getBaseCartridgesDirectory();
      final candidateDirs = <Directory>[
        Directory(p.join(baseDir.path, type, id)),
      ];
      final autoRegisterDev =
          await PreferencesProvider.isAutoRegisterLocalCartridgesEnabledStatic();
      if (autoRegisterDev) {
        candidateDirs.addAll([
          Directory(p.join(Directory.current.path, 'cartridges', type, id)),
          Directory(
            p.join(Directory.current.path, '..', '..', 'cartridges', type, id),
          ),
          Directory(p.join(Directory.current.path, '..', 'cartridges', type, id)),
        ]);
      }
      for (final dir in candidateDirs) {
        final mf = File(p.join(dir.path, 'manifest.json'));
        if (await mf.exists()) {
          final json =
              jsonDecode(await mf.readAsString()) as Map<String, dynamic>;
          return json['version']?.toString();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Check a list of dependencies. Returns only unsatisfied results.
  static List<DependencyCheckResult> checkDependencies(
    List<dynamic> dependencies, {
    PreferencesProvider? preferences,
  }) {
    final results = <DependencyCheckResult>[];
    for (final dep in dependencies) {
      final res = checkDependency(dep, preferences: preferences);
      if (!res.isSatisfied) {
        results.add(res);
      }
    }
    return results;
  }

  /// Check a list of dependencies asynchronously. Returns only unsatisfied results.
  static Future<List<DependencyCheckResult>> checkDependenciesAsync(
    List<dynamic> dependencies, {
    PreferencesProvider? preferences,
  }) async {
    final results = <DependencyCheckResult>[];
    for (final dep in dependencies) {
      final res = await checkDependencyAsync(dep, preferences: preferences);
      if (!res.isSatisfied) {
        results.add(res);
      }
    }
    return results;
  }

  /// Returns true if all dependencies are satisfied.
  static bool areDependenciesSatisfied(
    List<dynamic> dependencies, {
    PreferencesProvider? preferences,
  }) {
    return checkDependencies(dependencies, preferences: preferences).isEmpty;
  }

  /// Returns true if all dependencies are satisfied asynchronously.
  static Future<bool> areDependenciesSatisfiedAsync(
    List<dynamic> dependencies, {
    PreferencesProvider? preferences,
  }) async {
    final results = await checkDependenciesAsync(
      dependencies,
      preferences: preferences,
    );
    return results.isEmpty;
  }

  /// Find all installed and active cartridges that declare a dependency on `(type, id)`.
  static Future<List<DependentCartridgeInfo>> getActiveDependentsOf({
    required String type,
    required String id,
    PreferencesProvider? preferences,
  }) async {
    final targetDep = '${type.toLowerCase()}/${id.toLowerCase()}';
    final targetId = id.toLowerCase();
    final dependents = <DependentCartridgeInfo>[];

    try {
      final baseDir =
          await CartridgesRepositoryService.instance.getBaseCartridgesDirectory();
      final dirsToScan = <Directory>[baseDir];

      final autoRegisterDev =
          await PreferencesProvider.isAutoRegisterLocalCartridgesEnabledStatic();
      if (autoRegisterDev) {
        final devPaths = [
          p.join(Directory.current.path, 'cartridges'),
          p.join(Directory.current.path, '..', '..', 'cartridges'),
          p.join(Directory.current.path, '..', 'cartridges'),
        ];
        for (final dp in devPaths) {
          final d = Directory(dp);
          if (await d.exists() &&
              !dirsToScan.any((existing) => p.equals(existing.path, d.path))) {
            dirsToScan.add(d);
          }
        }
      }

      final seen = <String>{};

      for (final root in dirsToScan) {
        if (!await root.exists()) continue;
        final manifestFiles = <File>[];
        await for (final entity in root.list(recursive: true)) {
          if (entity is File && p.basename(entity.path) == 'manifest.json') {
            manifestFiles.add(entity);
          }
        }

        for (final mf in manifestFiles) {
          try {
            final json =
                jsonDecode(await mf.readAsString()) as Map<String, dynamic>;
            final pkgId = (json['id'] as String? ?? '').toLowerCase();
            final pkgType = (json['type'] as String? ?? '').toLowerCase();
            final pkgName = json['name'] as String? ?? pkgId;
            final key = '$pkgType/$pkgId';

            if (seen.contains(key)) continue;
            seen.add(key);

            if (pkgType == type.toLowerCase() && pkgId == targetId) continue;

            final deps = CartridgeDependency.parseList(json['dependencies']);
            final dependsOnTarget = deps.any(
              (d) => d.id == targetDep || d.shortId == targetId,
            );

            if (dependsOnTarget) {
              final isEnabled =
                  preferences?.isCartridgeEnabled(pkgId, type: pkgType) ?? true;
              if (isEnabled) {
                dependents.add(
                  DependentCartridgeInfo(
                    type: pkgType,
                    id: pkgId,
                    name: pkgName,
                  ),
                );
              }
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      logger.w('[CartridgeDependencyValidator] Error checking dependents: $e');
    }

    return dependents;
  }
}

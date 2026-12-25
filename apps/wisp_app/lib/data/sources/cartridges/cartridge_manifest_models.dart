// Copyright © 2026 wizeshi

library;

import 'package:wisp_assets/wisp_assets.dart';

/// Utilities for comparing semantic and calendar version strings.
class AppVersionUtils {
  AppVersionUtils._();

  static final RegExp _leadingPrefix = RegExp(r'^[^0-9]+');
  static final RegExp _separator = RegExp(r'[-+.]');
  static final RegExp _leadingDigits = RegExp(r'^(\d+)');

  /// Extracts numeric version parts after stripping non-numeric prefixes (e.g. `pre-`, `v`).
  static List<int> parseNumericParts(String version) {
    final cleaned = version.trim().replaceFirst(_leadingPrefix, '');
    if (cleaned.isEmpty) return const [];
    final rawParts = cleaned.split(_separator);
    final parts = <int>[];
    for (final part in rawParts) {
      final match = _leadingDigits.firstMatch(part.trim());
      if (match != null) {
        parts.add(int.tryParse(match.group(1)!) ?? 0);
      }
    }
    return parts;
  }

  /// Compares [a] and [b]. Returns > 0 if a > b, < 0 if a < b, 0 if equal.
  static int compareVersions(String a, String b) {
    final aParts = parseNumericParts(a);
    final bParts = parseNumericParts(b);
    if (aParts.isEmpty && bParts.isEmpty) {
      return a.trim().compareTo(b.trim());
    }
    final maxLen = aParts.length > bParts.length ? aParts.length : bParts.length;
    for (var i = 0; i < maxLen; i++) {
      final aVal = i < aParts.length ? aParts[i] : 0;
      final bVal = i < bParts.length ? bParts[i] : 0;
      if (aVal != bVal) return aVal.compareTo(bVal);
    }
    return 0;
  }

  /// Returns true if [remote] is strictly newer than [local].
  static bool isNewerVersion(String remote, String? local) {
    if (local == null || local.trim().isEmpty) return false;
    final rClean = remote.trim();
    final lClean = local.trim();
    if (rClean == lClean) return false;
    final cmp = compareVersions(rClean, lClean);
    if (cmp != 0) return cmp > 0;
    return rClean != lClean;
  }

  /// Returns true if [actualVersion] satisfies [minVersion] (>=).
  static bool meetsMinVersion(String? actualVersion, String? minVersion) {
    if (minVersion == null || minVersion.trim().isEmpty) return true;
    if (actualVersion == null || actualVersion.trim().isEmpty) return false;
    return compareVersions(actualVersion, minVersion) >= 0;
  }

  /// Developer override allowing cartridges with newer [minAppVersion] to load/install.
  static bool bypassMinAppVersion = false;

  /// Returns true if [currentAppVersion] satisfies [minAppVersion].
  static bool isAppVersionCompatible(
    String? minAppVersion, {
    String currentAppVersion = WispInfo.version,
    bool respectBypass = true,
  }) {
    if (respectBypass && bypassMinAppVersion) return true;
    return meetsMinVersion(currentAppVersion, minAppVersion);
  }
}

/// Represents a declared dependency in a cartridge `manifest.json`.
///
/// Supports both string shorthand (`"auth/spotify"` or `"spotify"`) and
/// structured objects (`{"id": "auth/apple-music", "repo": "owner/repo@main", "minVersion": "1.0.0"}`).
class CartridgeDependency {
  /// Normalized `"type/id"` string (defaults to `"auth/<id>"` when no slash).
  final String id;

  /// Optional remote repository specification (`owner/repo[@branch]` or HTTPS index URL).
  final String? repo;

  /// Optional minimum required version for this dependency.
  final String? minVersion;

  const CartridgeDependency({
    required this.id,
    this.repo,
    this.minVersion,
  });

  String get type {
    final idx = id.indexOf('/');
    if (idx <= 0) return 'auth';
    return id.substring(0, idx).toLowerCase();
  }

  String get shortId {
    final idx = id.indexOf('/');
    if (idx < 0) return id.toLowerCase();
    return id.substring(idx + 1).toLowerCase();
  }

  static String normalizeId(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      return '${parts.first}/${parts.sublist(1).join('/')}';
    }
    return 'auth/$trimmed';
  }

  static CartridgeDependency? tryParse(dynamic raw) {
    if (raw is String) {
      final normalized = normalizeId(raw);
      if (normalized.isEmpty) return null;
      return CartridgeDependency(id: normalized);
    }
    if (raw is Map) {
      final map = raw.cast<String, dynamic>();
      final rawId = (map['id'] ?? map['cartridge'] ?? map['package'])?.toString();
      if (rawId == null || rawId.trim().isEmpty) return null;
      final normalized = normalizeId(rawId);
      if (normalized.isEmpty) return null;
      final rawRepo = map['repo']?.toString().trim();
      final rawMin = (map['minVersion'] ?? map['min_version'])?.toString().trim();
      return CartridgeDependency(
        id: normalized,
        repo: (rawRepo != null && rawRepo.isNotEmpty) ? rawRepo : null,
        minVersion: (rawMin != null && rawMin.isNotEmpty) ? rawMin : null,
      );
    }
    return null;
  }

  static List<CartridgeDependency> parseList(dynamic raw) {
    if (raw is! List) return const [];
    final result = <CartridgeDependency>[];
    for (final entry in raw) {
      final parsed = tryParse(entry);
      if (parsed != null) {
        result.add(parsed);
      }
    }
    return List.unmodifiable(result);
  }

  Map<String, dynamic> toJson() {
    if (repo == null && minVersion == null) {
      return {'id': id};
    }
    return {
      'id': id,
      if (repo != null) 'repo': repo,
      if (minVersion != null) 'minVersion': minVersion,
    };
  }

  dynamic toManifestEntry() {
    if (repo == null && minVersion == null) return id;
    return toJson();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CartridgeDependency &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          repo == other.repo &&
          minVersion == other.minVersion;

  @override
  int get hashCode => Object.hash(id, repo, minVersion);

  @override
  String toString() => repo != null ? '$id (from $repo)' : id;
}

/// On-disk provenance record saved at `<cartridgeDir>/.source.json`.
class CartridgeProvenance {
  final String repoId;
  final String repoName;
  final String sourceUrl;
  final String version;
  final DateTime? installedAt;

  const CartridgeProvenance({
    required this.repoId,
    required this.repoName,
    required this.sourceUrl,
    required this.version,
    this.installedAt,
  });

  factory CartridgeProvenance.fromJson(Map<String, dynamic> json) {
    return CartridgeProvenance(
      repoId: json['repoId'] as String? ?? 'official',
      repoName: json['repoName'] as String? ?? 'Official',
      sourceUrl: json['sourceUrl'] as String? ?? '',
      version: json['version'] as String? ?? '1.0.0',
      installedAt: DateTime.tryParse(json['installedAt'] as String? ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
    'repoId': repoId,
    'repoName': repoName,
    'sourceUrl': sourceUrl,
    'version': version,
    'installedAt': (installedAt ?? DateTime.now().toUtc()).toIso8601String(),
  };
}

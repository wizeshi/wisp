// Copyright © 2026 wizeshi

library;

import 'cartridge_manifest_models.dart';
import 'cartridge_repository_model.dart';

/// Represents a downloadable or installed modular cartridge package.
class CartridgePackage {
  final String id;
  final String name;
  final String version;
  final String type;
  final String author;
  final String description;
  final List<String> supportedSyncModes;
  final List<String> supportedQualities;
  final List<String> supportedSources;
  final List<String> capabilities;
  final int priority;
  final String? service;
  final String? homepage;
  final String path;
  final List<String> files;
  final String entry;
  final List<CartridgeDependency> dependencies;
  final int? capabilityTier;
  final String? minAppVersion;
  final bool _isCompatible;

  bool get isCompatible => AppVersionUtils.bypassMinAppVersion || _isCompatible;

  /// Repository provenance
  final String repoId;
  final String repoName;
  final bool isOfficial;
  final String? rawBaseUrl;
  final String? iconFile;
  final String? remoteIconUrl;

  /// Runtime / installation state
  final bool isInstalled;
  final String? installedVersion;
  final String? installedRepoId;
  final String? installedRepoName;
  final bool isEnabled;

  /// Compares semantic version strings (e.g. 1.0.1 vs 1.0.0).
  /// Returns true if [remote] is strictly newer than [local].
  static bool isNewerVersion(String remote, String? local) {
    return AppVersionUtils.isNewerVersion(remote, local);
  }

  /// True when this cartridge is currently installed from the same repo as this entry.
  bool get isInstalledFromThisRepo {
    if (!isInstalled) return false;
    if (installedRepoId == null || installedRepoId!.isEmpty) {
      return isOfficial;
    }
    return installedRepoId == repoId;
  }

  /// True when this `type/id` is installed on disk, but from a different repository.
  bool get isInstalledFromDifferentRepo =>
      isInstalled && !isInstalledFromThisRepo;

  /// Updates are only flagged against the repository this cartridge was installed from.
  bool get hasUpdate =>
      isInstalledFromThisRepo && isNewerVersion(version, installedVersion);

  /// On-disk package key (`type/id`).
  String get packageKey => path.isNotEmpty ? path : '$type/$id';

  /// Unique marketplace catalog key distinguishing entries across multiple repos.
  String get catalogKey => '$repoId::$packageKey';

  int get effectiveCapabilityTier {
    if (capabilityTier != null) return capabilityTier!;
    if (type == 'lyrics') {
      if (supportedSyncModes.contains('word')) return 3;
      if (supportedSyncModes.contains('line')) return 2;
      if (supportedSyncModes.contains('unsynced')) return 1;
      return 0;
    }
    if (type == 'audio') {
      final qLower = supportedQualities.map((q) => q.toLowerCase()).toList();
      if (qLower.contains('hi-res') ||
          qLower.contains('hires') ||
          qLower.contains('lossless')) {
        return 3;
      }
      if (qLower.contains('high')) return 2;
      return 1;
    }
    if (type == 'metadata') {
      if (priority >= 100) return 3;
      if (priority >= 50) return 2;
      return 1;
    }
    if (type == 'auth') {
      return 3;
    }
    if (type == 'scrobbling') {
      final cLower = capabilities.map((c) => c.toLowerCase()).toSet();
      if (cLower.contains('scrobble') &&
          (cLower.contains('presence') || cLower.contains('now_playing'))) {
        return 3;
      }
      if (cLower.contains('scrobble')) return 2;
      return 1;
    }
    if (type == 'handoff') {
      final cLower = capabilities.map((c) => c.toLowerCase()).toSet();
      if (cLower.contains('two_way_control') && cLower.contains('transfer')) {
        return 3;
      }
      if (cLower.contains('transfer') || cLower.contains('two_way_control')) {
        return 2;
      }
      return 1;
    }
    return 1;
  }

  /// Sorts by type (metadata -> audio -> lyrics -> auth -> scrobbling -> handoff), then official status,
  /// then capability tier descending, then priority descending.
  static int comparePackages(CartridgePackage a, CartridgePackage b) {
    const typeOrder = {
      'metadata': 1,
      'audio': 2,
      'lyrics': 3,
      'auth': 4,
      'scrobbling': 5,
      'handoff': 6,
    };
    final aTypeRank = typeOrder[a.type.toLowerCase()] ?? 99;
    final bTypeRank = typeOrder[b.type.toLowerCase()] ?? 99;
    if (aTypeRank != bTypeRank) return aTypeRank.compareTo(bTypeRank);

    if (a.isOfficial != b.isOfficial) {
      return a.isOfficial ? -1 : 1;
    }

    final tierDiff = b.effectiveCapabilityTier.compareTo(a.effectiveCapabilityTier);
    if (tierDiff != 0) return tierDiff;

    final prioDiff = b.priority.compareTo(a.priority);
    if (prioDiff != 0) return prioDiff;

    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  const CartridgePackage({
    required this.id,
    required this.name,
    required this.version,
    required this.type,
    this.service,
    this.author = 'wisp',
    this.description = '',
    this.supportedSyncModes = const [],
    this.supportedQualities = const [],
    this.supportedSources = const [],
    this.capabilities = const [],
    this.priority = 0,
    this.dependencies = const [],
    this.capabilityTier,
    this.homepage,
    required this.path,
    this.files = const ['manifest.json', 'index.js'],
    this.entry = 'index.js',
    this.minAppVersion,
    this._isCompatible = true,
    this.repoId = CartridgeRepository.officialRepoId,
    this.repoName = 'Official',
    this.isOfficial = true,
    this.rawBaseUrl,
    this.iconFile,
    this.remoteIconUrl,
    this.isInstalled = false,
    this.installedVersion,
    this.installedRepoId,
    this.installedRepoName,
    this.isEnabled = true,
  });

  factory CartridgePackage.fromJson(
    Map<String, dynamic> json, {
    bool isInstalled = false,
    String? installedVersion,
    String? installedRepoId,
    String? installedRepoName,
    bool isEnabled = true,
    CartridgeRepository? repository,
    String? rawBaseUrl,
  }) {
    final modes =
        (json['supportedSyncModes'] as List?)?.map((e) => e.toString()).toList() ??
        const [];
    final qualities =
        (json['supportedQualities'] as List?)?.map((e) => e.toString()).toList() ??
        const [];
    final sources =
        (json['supportedSources'] as List?)?.map((e) => e.toString()).toList() ??
        const [];
    final caps =
        (json['capabilities'] as List?)?.map((e) => e.toString()).toList() ??
        const [];
    final deps = CartridgeDependency.parseList(json['dependencies']);
    final entry = (json['entry'] as String?)?.trim();
    final effectiveEntry = (entry != null && entry.isNotEmpty) ? entry : 'index.js';
    final filesList =
        (json['files'] as List?)?.map((e) => e.toString()).toList() ??
        ['manifest.json', effectiveEntry];

    final id = json['id'] as String? ?? '';
    final type = (json['type'] as String? ?? 'lyrics').toLowerCase();
    final relPath = json['path'] as String? ?? '$type/$id';

    String? detectedIcon = json['icon'] as String? ?? json['iconFile'] as String?;
    if (detectedIcon == null) {
      for (final file in filesList) {
        final lower = file.toLowerCase();
        if (lower == 'icon.svg' || lower == 'icon.png' || lower == 'icon.jpg') {
          detectedIcon = file;
          break;
        }
      }
    }

    final minAppVer = (json['minAppVersion'] ?? json['min_app_version'])
        ?.toString()
        .trim();
    final compatible = AppVersionUtils.isAppVersionCompatible(
      (minAppVer != null && minAppVer.isNotEmpty) ? minAppVer : null,
    );

    final effectiveRepoId =
        repository?.id ??
        (json['repoId'] as String? ?? CartridgeRepository.officialRepoId);
    final effectiveRepoName =
        repository?.displayLabel ?? (json['repoName'] as String? ?? 'Official');
    final effectiveOfficial =
        repository?.isOfficial ??
        (json['isOfficial'] as bool? ??
            (effectiveRepoId == CartridgeRepository.officialRepoId));
    final effectiveBaseUrl = rawBaseUrl ?? json['rawBaseUrl'] as String?;
    final iconUrl =
        json['remoteIconUrl'] as String? ??
        ((effectiveBaseUrl != null && detectedIcon != null)
            ? '${effectiveBaseUrl.replaceAll(RegExp(r'/+$'), '')}/$relPath/$detectedIcon'
            : null);

    return CartridgePackage(
      id: id,
      name: json['name'] as String? ?? id,
      version: json['version'] as String? ?? '1.0.0',
      type: type,
      service: json['service'] as String?,
      author: json['author'] as String? ?? 'wisp',
      description: json['description'] as String? ?? '',
      supportedSyncModes: modes,
      supportedQualities: qualities,
      supportedSources: sources,
      capabilities: caps,
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      dependencies: deps,
      capabilityTier: (json['capabilityTier'] as num?)?.toInt(),
      homepage: json['homepage'] as String?,
      path: relPath,
      files: filesList,
      entry: effectiveEntry,
      minAppVersion: (minAppVer != null && minAppVer.isNotEmpty) ? minAppVer : null,
      isCompatible: compatible,
      repoId: effectiveRepoId,
      repoName: effectiveRepoName,
      isOfficial: effectiveOfficial,
      rawBaseUrl: effectiveBaseUrl,
      iconFile: detectedIcon,
      remoteIconUrl: iconUrl,
      isInstalled: isInstalled,
      installedVersion: installedVersion,
      installedRepoId: installedRepoId,
      installedRepoName: installedRepoName,
      isEnabled: isEnabled,
    );
  }

  CartridgePackage copyWith({
    bool? isInstalled,
    String? installedVersion,
    String? installedRepoId,
    String? installedRepoName,
    bool? isEnabled,
    List<String>? supportedQualities,
    List<String>? supportedSources,
    String? repoId,
    String? repoName,
    bool? isOfficial,
    String? rawBaseUrl,
    String? remoteIconUrl,
  }) {
    return CartridgePackage(
      id: id,
      name: name,
      version: version,
      type: type,
      service: service,
      author: author,
      description: description,
      supportedSyncModes: supportedSyncModes,
      supportedQualities: supportedQualities ?? this.supportedQualities,
      supportedSources: supportedSources ?? this.supportedSources,
      capabilities: capabilities,
      priority: priority,
      dependencies: dependencies,
      capabilityTier: capabilityTier,
      homepage: homepage,
      path: path,
      files: files,
      entry: entry,
      minAppVersion: minAppVersion,
      isCompatible: _isCompatible,
      repoId: repoId ?? this.repoId,
      repoName: repoName ?? this.repoName,
      isOfficial: isOfficial ?? this.isOfficial,
      rawBaseUrl: rawBaseUrl ?? this.rawBaseUrl,
      iconFile: iconFile,
      remoteIconUrl: remoteIconUrl ?? this.remoteIconUrl,
      isInstalled: isInstalled ?? this.isInstalled,
      installedVersion: installedVersion ?? this.installedVersion,
      installedRepoId: installedRepoId ?? this.installedRepoId,
      installedRepoName: installedRepoName ?? this.installedRepoName,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }
}

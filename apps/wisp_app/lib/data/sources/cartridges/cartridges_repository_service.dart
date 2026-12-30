// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'cartridge_manifest_models.dart';
import 'cartridge_package_model.dart';
import 'cartridge_repository_model.dart';

class CartridgeReplacementInfo {
  final CartridgePackage nextPackage;
  final String previousRepoId;
  final String previousRepoName;
  final String? previousVersion;

  const CartridgeReplacementInfo({
    required this.nextPackage,
    required this.previousRepoId,
    required this.previousRepoName,
    this.previousVersion,
  });
}

class CartridgeInstallPlan {
  final CartridgePackage target;
  final List<CartridgePackage> packagesToInstall;
  final List<CartridgeReplacementInfo> replacements;
  final List<CartridgeRepository> externalReposToAdd;
  final List<CartridgeDependency> missingDependencies;
  final List<CartridgePackage> incompatiblePackages;
  final bool requiresTrustConfirmation;

  const CartridgeInstallPlan({
    required this.target,
    required this.packagesToInstall,
    this.replacements = const [],
    this.externalReposToAdd = const [],
    this.missingDependencies = const [],
    this.incompatiblePackages = const [],
    this.requiresTrustConfirmation = false,
  });

  bool get hasBlockers =>
      missingDependencies.isNotEmpty || incompatiblePackages.isNotEmpty;
}

class _CachedHttpResponse {
  final String? etag;
  final String body;
  final DateTime fetchedAt;

  const _CachedHttpResponse({
    this.etag,
    required this.body,
    required this.fetchedAt,
  });
}

/// Service responsible for fetching, downloading, updating, and managing
/// modular cartridges across official and third-party repositories.
class CartridgesRepositoryService {
  static final CartridgesRepositoryService instance =
      CartridgesRepositoryService._();

  CartridgesRepositoryService._();

  static const String repoRawBaseUrl =
      'https://raw.githubusercontent.com/${CartridgeRepository.officialSlug}/main/cartridges';

  static const Duration _updateCheckCooldown = Duration(minutes: 5);
  static const Duration _catalogCacheTtl = Duration(minutes: 5);

  DateTime? _lastUpdateCheckAt;
  List<CartridgePackage>? _cachedCatalog;
  Future<List<CartridgePackage>>? _inFlightCatalogFetch;

  @visibleForTesting
  void resetCacheForTesting({DateTime? lastUpdateCheckAt}) {
    _cachedCatalog = null;
    _lastUpdateCheckAt = lastUpdateCheckAt;
    _inFlightCatalogFetch = null;
    packagesWithUpdate.value = const [];
    updatesAvailableCount.value = 0;
  }

  Uri _withRawCacheBuster(Uri uri, String token, {String param = '_cb'}) {
    if (uri.host != 'raw.githubusercontent.com') return uri;
    final nextParams = Map<String, String>.from(uri.queryParameters);
    nextParams[param] = token;
    return uri.replace(queryParameters: nextParams);
  }

  /// Per-repo non-fatal fetch errors from the last catalog fetch.
  final Map<String, String> lastRepoErrors = {};

  /// Number of installed cartridges with an update available.
  final ValueNotifier<int> updatesAvailableCount = ValueNotifier<int>(0);

  /// List of packages that currently have an update available.
  final ValueNotifier<List<CartridgePackage>> packagesWithUpdate =
      ValueNotifier<List<CartridgePackage>>([]);

  /// Check whether a specific cartridge has an update available.
  bool hasUpdateForCartridge(String id, {String? type}) {
    return packagesWithUpdate.value.any(
      (pkg) => pkg.id == id && (type == null || pkg.type == type),
    );
  }

  /// Get the local cartridges root directory for the app.
  Future<Directory> getBaseCartridgesDirectory({
    Directory? baseDirOverride,
  }) async {
    if (baseDirOverride != null) {
      if (!await baseDirOverride.exists()) {
        await baseDirOverride.create(recursive: true);
      }
      return baseDirOverride;
    }
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(p.join(supportDir.path, 'cartridges'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static bool _legacyCacheCleaned = false;
  static const int _maxRepoCacheFiles = 64;
  static const Duration _maxRepoCacheAge = Duration(days: 14);

  Future<Directory?> _getRepoCacheDirectory({Directory? cacheDirOverride}) async {
    if (cacheDirOverride != null) {
      if (!await cacheDirOverride.exists()) {
        await cacheDirOverride.create(recursive: true);
      }
      return cacheDirOverride;
    }
    try {
      final cacheDir = await getApplicationCacheDirectory();
      final dir = Directory(p.join(cacheDir.path, 'cartridge_repo_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (!_legacyCacheCleaned) {
        _legacyCacheCleaned = true;
        unawaited(_cleanupLegacyAndPruneRepoCache(dir));
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> _cleanupLegacyAndPruneRepoCache(Directory activeDir) async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final legacyDir = Directory(p.join(supportDir.path, 'cartridge_repo_cache'));
      if (await legacyDir.exists()) {
        await legacyDir.delete(recursive: true);
      }
    } catch (_) {}

    try {
      final now = DateTime.now();
      final files = <(File file, DateTime modified)>[];
      await for (final entity in activeDir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final stat = await entity.stat();
            if (now.difference(stat.modified) > _maxRepoCacheAge) {
              await entity.delete();
            } else {
              files.add((entity, stat.modified));
            }
          } catch (_) {}
        }
      }
      if (files.length > _maxRepoCacheFiles) {
        files.sort((a, b) => a.$2.compareTo(b.$2));
        final removeCount = files.length - _maxRepoCacheFiles;
        for (var i = 0; i < removeCount; i++) {
          try {
            await files[i].$1.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<_CachedHttpResponse?> _readHttpCache(
    String url, {
    Directory? cacheDirOverride,
  }) async {
    try {
      final cacheDir = await _getRepoCacheDirectory(
        cacheDirOverride: cacheDirOverride,
      );
      if (cacheDir == null) return null;
      final hash = sha1.convert(utf8.encode(url)).toString();
      final file = File(p.join(cacheDir.path, '$hash.json'));
      if (!await file.exists()) return null;
      final json =
          (await JsonUtils.decode(await file.readAsString()))
              as Map<String, dynamic>;
      final body = json['body'] as String?;
      if (body == null) return null;
      return _CachedHttpResponse(
        etag: json['etag'] as String?,
        body: body,
        fetchedAt:
            DateTime.tryParse(json['fetchedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeHttpCache(
    String url, {
    String? etag,
    required String body,
    Directory? cacheDirOverride,
  }) async {
    try {
      final cacheDir = await _getRepoCacheDirectory(
        cacheDirOverride: cacheDirOverride,
      );
      if (cacheDir == null) return;
      final hash = sha1.convert(utf8.encode(url)).toString();
      final file = File(p.join(cacheDir.path, '$hash.json'));
      final encoded = await JsonUtils.encode({
        'url': url,
        'etag': ?etag,
        'body': body,
        'fetchedAt': DateTime.now().toUtc().toIso8601String(),
      });
      await file.writeAsString(encoded);
    } catch (_) {}
  }

  Future<String?> _httpGetWithEtag(
    http.Client client,
    String url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 6),
    Directory? cacheDirOverride,
    bool bypassCache = false,
  }) async {
    final cached = await _readHttpCache(url, cacheDirOverride: cacheDirOverride);
    final reqHeaders = Map<String, String>.from(headers);
    final Uri requestUri;
    if (bypassCache) {
      reqHeaders['Cache-Control'] = 'no-cache';
      reqHeaders['Pragma'] = 'no-cache';
      requestUri = _withRawCacheBuster(
        Uri.parse(url),
        DateTime.now().millisecondsSinceEpoch.toString(),
      );
    } else {
      if (cached?.etag != null && cached!.etag!.isNotEmpty) {
        reqHeaders['If-None-Match'] = cached.etag!;
      }
      requestUri = Uri.parse(url);
    }
    final res = await client
        .get(requestUri, headers: reqHeaders)
        .timeout(timeout);
    if (!bypassCache && res.statusCode == 304 && cached != null) {
      return cached.body;
    }
    if (res.statusCode == 200) {
      final etag = res.headers['etag'] ?? res.headers['ETag'];
      await _writeHttpCache(
        url,
        etag: etag,
        body: res.body,
        cacheDirOverride: cacheDirOverride,
      );
      return res.body;
    }
    if (res.statusCode == 403 || res.statusCode == 429) {
      // Rate-limited fallback to cached body if available
      if (cached != null) return cached.body;
    }
    return null;
  }

  void updateCachedPackageEnabled(String id, String type, bool enabled) {
    final cached = _cachedCatalog;
    if (cached == null) return;
    _cachedCatalog = cached
        .map(
          (pkg) => (pkg.id == id && pkg.type == type)
              ? pkg.copyWith(isEnabled: enabled)
              : pkg,
        )
        .toList();
  }

  /// Discover all available cartridges across all enabled repositories and local workspace.
  Future<List<CartridgePackage>> fetchCatalog({
    PreferencesProvider? preferences,
    bool forceRefresh = false,
    bool bypassHttpCache = false,
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    Directory? cacheDirOverride,
    bool includeLocalWorkspace = true,
  }) async {
    final isCacheFresh =
        _lastUpdateCheckAt != null &&
        DateTime.now().difference(_lastUpdateCheckAt!) < _catalogCacheTtl;
    if (!forceRefresh &&
        !bypassHttpCache &&
        httpClientOverride == null &&
        baseDirOverride == null &&
        cacheDirOverride == null) {
      if (_inFlightCatalogFetch != null) {
        return _inFlightCatalogFetch!;
      }
      final cached = _cachedCatalog;
      if (cached != null && isCacheFresh) {
        if (preferences == null) return cached;
        return cached
            .map(
              (pkg) => pkg.copyWith(
                isEnabled: preferences.isCartridgeEnabled(
                  pkg.id,
                  type: pkg.type,
                ),
              ),
            )
            .toList();
      }
    }

    final future = _fetchCatalogInternal(
      preferences: preferences,
      bypassHttpCache: bypassHttpCache,
      httpClientOverride: httpClientOverride,
      baseDirOverride: baseDirOverride,
      cacheDirOverride: cacheDirOverride,
      includeLocalWorkspace: includeLocalWorkspace,
    );
    if (httpClientOverride == null && baseDirOverride == null) {
      _inFlightCatalogFetch = future;
    }
    try {
      return await future;
    } finally {
      if (identical(_inFlightCatalogFetch, future)) {
        _inFlightCatalogFetch = null;
      }
    }
  }

  Future<List<CartridgePackage>> _fetchCatalogInternal({
    PreferencesProvider? preferences,
    bool bypassHttpCache = false,
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    Directory? cacheDirOverride,
    bool includeLocalWorkspace = true,
  }) async {
    lastRepoErrors.clear();
    final Map<String, CartridgePackage> discovered = {};
    final httpClient = httpClientOverride ?? AppHttpClient.instance.client;

    final repositories = preferences != null
        ? preferences.cartridgeRepositories
        : await PreferencesProvider.getCartridgeRepositoriesStatic();

    final enabledRepos = repositories.where((r) => r.isEnabled).toList();

    final repoResults = await Future.wait(
      enabledRepos.map(
        (repo) => fetchRepositoryPackages(
          repo,
          httpClient: httpClient,
          preferences: preferences,
          cacheDirOverride: cacheDirOverride,
          bypassHttpCache: bypassHttpCache,
        ),
      ),
    );
    for (final packages in repoResults) {
      for (final pkg in packages) {
        discovered[pkg.catalogKey] = pkg;
      }
    }

    // 2. Discover from local workspace cartridges/ for official repo
    if (includeLocalWorkspace) {
      final potentialRoots = [
        p.join(Directory.current.path, 'cartridges'),
        p.join(Directory.current.path, '..', '..', 'cartridges'),
        p.join(Directory.current.path, '..', 'cartridges'),
      ];

      for (final rootPath in potentialRoots) {
        final rootDir = Directory(rootPath);
        if (!await rootDir.exists()) continue;

        try {
          final manifests = <File>[];
          await for (final entity in rootDir.list(recursive: true)) {
            if (entity is File &&
                p.basename(entity.path).toLowerCase() == 'manifest.json') {
              manifests.add(entity);
            }
          }

          for (final manifestFile in manifests) {
            try {
              final content = await manifestFile.readAsString();
              final json = jsonDecode(content) as Map<String, dynamic>;
              final cartridgeDir = manifestFile.parent;
              final relativePath = p
                  .relative(cartridgeDir.path, from: rootDir.path)
                  .replaceAll('\\', '/');

              final files = <String>[];
              await for (final entity in cartridgeDir.list()) {
                if (entity is File) {
                  files.add(p.basename(entity.path));
                }
              }

              json['path'] = relativePath;
              json['files'] = files.isNotEmpty
                  ? files
                  : [
                      'manifest.json',
                      json['entry'] ?? 'index.js',
                    ];

              final pkg = CartridgePackage.fromJson(
                json,
                repository: CartridgeRepository.official,
                rawBaseUrl: repoRawBaseUrl,
              );
              final key = pkg.catalogKey;
              if (discovered.containsKey(key)) {
                final existing = discovered[key]!;
                if (CartridgePackage.isNewerVersion(
                  pkg.version,
                  existing.version,
                )) {
                  discovered[key] = pkg;
                } else if (!CartridgePackage.isNewerVersion(
                  existing.version,
                  pkg.version,
                )) {
                  // When versions are equal, prefer local workspace definition
                  discovered[key] = pkg;
                }
              } else {
                discovered[key] = pkg;
              }
            } catch (e) {
              logger.d('[CartridgesRepositoryService] Local manifest error: $e');
            }
          }
        } catch (e) {
          logger.d(
            '[CartridgesRepositoryService] Local scan failed for $rootPath: $e',
          );
        }
      }
    }

    final baseDir = await getBaseCartridgesDirectory(
      baseDirOverride: baseDirOverride,
    );
    final results = <CartridgePackage>[];

    for (final pkg in discovered.values) {
      final installedState = await _readInstalledState(
        baseDir: baseDir,
        pkg: pkg,
        checkLoadedManagers: baseDirOverride == null,
      );

      final isEnabled = preferences != null
          ? preferences.isCartridgeEnabled(pkg.id, type: pkg.type)
          : await PreferencesProvider.isCartridgeEnabledStatic(
              pkg.id,
              type: pkg.type,
            );

      results.add(
        pkg.copyWith(
          isInstalled: installedState.isInstalled,
          installedVersion: installedState.installedVersion,
          installedRepoId: installedState.installedRepoId,
          installedRepoName: installedState.installedRepoName,
          isEnabled: isEnabled,
        ),
      );
    }

    final updates = results.where((pkg) => pkg.hasUpdate).toList();
    packagesWithUpdate.value = updates;
    updatesAvailableCount.value = updates.length;
    if (baseDirOverride == null) {
      _cachedCatalog = results;
      _lastUpdateCheckAt = DateTime.now();
    }

    return results;
  }

  /// Fetches all packages offered by a single [repo].
  Future<List<CartridgePackage>> fetchRepositoryPackages(
    CartridgeRepository repo, {
    http.Client? httpClient,
    PreferencesProvider? preferences,
    Directory? cacheDirOverride,
    bool bypassHttpCache = false,
  }) async {
    final client = httpClient ?? AppHttpClient.instance.client;
    try {
      // 1. Try `cartridges.json` index URLs first
      for (final indexUrl in repo.candidateIndexUrls) {
        try {
          final body = await _httpGetWithEtag(
            client,
            indexUrl,
            headers: const {'Accept': 'application/json', 'User-Agent': 'wisp-app'},
            timeout: const Duration(seconds: 6),
            cacheDirOverride: cacheDirOverride,
            bypassCache: bypassHttpCache,
          );
          if (body == null) continue;
          final decoded = jsonDecode(body);
          if (decoded is! Map<String, dynamic>) continue;

          final repoName = decoded['name'] as String?;
          final repoDesc = decoded['description'] as String?;
          if (preferences != null && !repo.isOfficial) {
            unawaited(
              preferences.updateCartridgeRepositoryMetadata(
                repo.id,
                name: repoName,
                description: repoDesc,
              ),
            );
          }

          final effectiveRepo = repo.isOfficial
              ? repo
              : repo.copyWith(name: repoName, description: repoDesc);

          final rawBase = _resolveIndexBaseUrl(
            indexUrl: indexUrl,
            explicitBaseUrl: decoded['baseUrl'] as String?,
          );

          final rawEntries =
              (decoded['cartridges'] as List?) ??
              const [];
          final packages = <CartridgePackage>[];
          for (final item in rawEntries) {
            if (item is! Map) continue;
            final map = Map<String, dynamic>.from(item);
            packages.add(
              CartridgePackage.fromJson(
                map,
                repository: effectiveRepo,
                rawBaseUrl: rawBase,
              ),
            );
          }
          return packages;
        } catch (e) {
          logger.d(
            '[CartridgesRepositoryService] Index probe failed for $indexUrl: $e',
          );
        }
      }

      // 2. For GitHub repos, fall back to GitHub Git Trees API
      if (repo.kind == CartridgeRepositoryKind.github &&
          repo.owner != null &&
          repo.repo != null) {
        return await _fetchGitHubTreePackages(
          repo,
          client: client,
          cacheDirOverride: cacheDirOverride,
          bypassHttpCache: bypassHttpCache,
        );
      }

      lastRepoErrors[repo.id] = 'Could not load index from ${repo.url}';
      return const [];
    } catch (e) {
      lastRepoErrors[repo.id] = e.toString();
      logger.d(
        '[CartridgesRepositoryService] Repo scan failed for ${repo.id}: $e',
      );
      return const [];
    }
  }

  String _resolveIndexBaseUrl({
    required String indexUrl,
    String? explicitBaseUrl,
  }) {
    if (explicitBaseUrl != null && explicitBaseUrl.trim().isNotEmpty) {
      return explicitBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    }
    final uri = Uri.parse(indexUrl);
    final segments = List<String>.from(uri.pathSegments);
    if (segments.isNotEmpty) {
      segments.removeLast();
    }
    return uri.replace(pathSegments: segments, query: null, fragment: null)
        .toString()
        .replaceAll(RegExp(r'/+$'), '');
  }

  Future<List<CartridgePackage>> _fetchGitHubTreePackages(
    CartridgeRepository repo, {
    required http.Client client,
    Directory? cacheDirOverride,
    bool bypassHttpCache = false,
  }) async {
    final treeUrl =
        'https://api.github.com/repos/${repo.owner}/${repo.repo}/git/trees/${repo.branch}?recursive=1';
    final treeBody = await _httpGetWithEtag(
      client,
      treeUrl,
      headers: const {
        'Accept': 'application/vnd.github.v3+json',
        'User-Agent': 'wisp-app',
      },
      timeout: const Duration(seconds: 6),
      cacheDirOverride: cacheDirOverride,
      bypassCache: bypassHttpCache,
    );

    if (treeBody == null) {
      lastRepoErrors[repo.id] = 'Failed to fetch repository tree for ${repo.shortLocation}';
      return const [];
    }

    final treeData = (await JsonUtils.decode(treeBody)) as Map<String, dynamic>;
    final tree =
        (treeData['tree'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ??
        [];

    final subPrefix = repo.normalizedSubpathPrefix;
    final activeRoot = '${subPrefix}cartridges/';

    final manifestEntries = tree.where((item) {
      final path = (item['path'] as String? ?? '').replaceAll('\\', '/');
      return path.startsWith(activeRoot) && path.endsWith('/manifest.json');
    }).toList();

    final blobsByDir = <String, List<String>>{};
    for (final item in tree) {
      if (item['type'] != 'blob') continue;
      final itemPath = (item['path'] as String? ?? '').replaceAll('\\', '/');
      if (!itemPath.startsWith(activeRoot)) continue;
      final dir = p.dirname(itemPath).replaceAll('\\', '/');
      blobsByDir.putIfAbsent(dir, () => []).add(p.basename(itemPath));
    }

    final rawRoot =
        'https://raw.githubusercontent.com/${repo.owner}/${repo.repo}/${repo.branch}/$activeRoot';
    final normalizedBase = rawRoot.replaceAll(RegExp(r'/+$'), '');

    final fetchedPackages = <CartridgePackage>[];
    const maxConcurrency = 4;
    for (var i = 0; i < manifestEntries.length; i += maxConcurrency) {
      final end = (i + maxConcurrency) < manifestEntries.length
          ? (i + maxConcurrency)
          : manifestEntries.length;
      final batch = manifestEntries.sublist(i, end);
      final batchResults = await Future.wait(
        batch.map((entry) async {
          final manifestPath = (entry['path'] as String).replaceAll('\\', '/');
          final parentDir = p.dirname(manifestPath).replaceAll('\\', '/');
          final relativeCartridgePath = parentDir.substring(activeRoot.length);
          final siblingFiles = blobsByDir[parentDir] ?? const <String>[];

          try {
            final rawManifestUrl =
                '$normalizedBase/$relativeCartridgePath/manifest.json';
            final mBody = await _httpGetWithEtag(
              client,
              rawManifestUrl,
              timeout: const Duration(seconds: 4),
              cacheDirOverride: cacheDirOverride,
              bypassCache: bypassHttpCache,
            );
            if (mBody != null) {
              final json = jsonDecode(mBody) as Map<String, dynamic>;
              json['path'] = relativeCartridgePath;
              json['files'] = siblingFiles.isNotEmpty
                  ? siblingFiles
                  : ['manifest.json', json['entry'] ?? 'index.js'];
              return CartridgePackage.fromJson(
                json,
                repository: repo,
                rawBaseUrl: normalizedBase,
              );
            }
          } catch (e) {
            logger.d(
              '[CartridgesRepositoryService] Failed to fetch manifest for $manifestPath: $e',
            );
          }
          return null;
        }),
      );
      fetchedPackages.addAll(batchResults.whereType<CartridgePackage>());
    }

    return fetchedPackages;
  }

  Future<
    ({
      bool isInstalled,
      String? installedVersion,
      String? installedRepoId,
      String? installedRepoName,
    })
  >
  _readInstalledState({
    required Directory baseDir,
    required CartridgePackage pkg,
    bool checkLoadedManagers = true,
  }) async {
    final installedFolder = Directory(p.join(baseDir.path, pkg.path));
    final manifestFile = File(p.join(installedFolder.path, 'manifest.json'));
    final sourceFile = File(p.join(installedFolder.path, '.source.json'));

    bool isInstalled = false;
    String? installedVersion;
    String? installedRepoId;
    String? installedRepoName;

    if (await manifestFile.exists()) {
      isInstalled = true;
      try {
        final m =
            jsonDecode(await manifestFile.readAsString())
                as Map<String, dynamic>;
        installedVersion = m['version'] as String? ?? '1.0.0';
      } catch (_) {
        installedVersion = '1.0.0';
      }

      if (await sourceFile.exists()) {
        try {
          final prov = CartridgeProvenance.fromJson(
            jsonDecode(await sourceFile.readAsString()) as Map<String, dynamic>,
          );
          installedRepoId = prov.repoId;
          installedRepoName = prov.repoName;
        } catch (_) {}
      } else {
        installedRepoId = CartridgeRepository.officialRepoId;
        installedRepoName = 'Official';
      }
    } else if (checkLoadedManagers) {
      final loaded = pkg.type == 'metadata'
          ? MetadataSourceManager.instance.sources.containsKey(pkg.id)
          : pkg.type == 'auth'
          ? AuthSourceManager.instance.sources.containsKey(pkg.id)
          : pkg.type == 'audio'
          ? AudioSourceManager.instance.sources.containsKey(pkg.id)
          : pkg.type == 'scrobbling'
          ? ScrobbleSourceManager.instance.sources.containsKey(pkg.id)
          : pkg.type == 'handoff'
          ? HandoffSourceManager.instance.sources.containsKey(pkg.id)
          : LyricsSourceManager.instance.allSources.any(
              (s) => s.id == pkg.id,
            );
      if (loaded) {
        isInstalled = true;
        installedVersion = pkg.version;
        installedRepoId = CartridgeRepository.officialRepoId;
        installedRepoName = 'Official';
      }
    }

    return (
      isInstalled: isInstalled,
      installedVersion: installedVersion,
      installedRepoId: installedRepoId,
      installedRepoName: installedRepoName,
    );
  }

  /// Resolves the full transitive install plan for [target], including cross-repo
  /// dependencies, repo-replacement collisions, and trust requirements.
  Future<CartridgeInstallPlan> resolveInstallPlan(
    CartridgePackage target, {
    List<CartridgePackage>? catalog,
    PreferencesProvider? preferences,
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    Directory? cacheDirOverride,
  }) async {
    final baseDir = await getBaseCartridgesDirectory(
      baseDirOverride: baseDirOverride,
    );
    final configuredRepos = preferences != null
        ? preferences.cartridgeRepositories
        : await PreferencesProvider.getCartridgeRepositoriesStatic();
    final repoById = {for (final r in configuredRepos) r.id: r};

    final activeCatalog = List<CartridgePackage>.from(
      catalog ??
          _cachedCatalog ??
          await fetchCatalog(
            preferences: preferences,
            httpClientOverride: httpClientOverride,
            baseDirOverride: baseDirOverride,
            cacheDirOverride: cacheDirOverride,
          ),
    );

    final externalCatalogCache = <String, List<CartridgePackage>>{};
    final externalReposToAdd = <CartridgeRepository>[];
    final orderedToInstall = <CartridgePackage>[];
    final scheduledKeys = <String>{};
    final visiting = <String>{};
    final replacements = <CartridgeReplacementInfo>[];
    final missingDeps = <CartridgeDependency>[];
    final incompatible = <CartridgePackage>[];

    Future<CartridgePackage?> findPackageForDep(
      CartridgeDependency dep,
      String requesterRepoId,
    ) async {
      // 1. If explicit repo is specified, parse and look up / fetch it
      if (dep.repo != null) {
        CartridgeRepository parsedRepo;
        try {
          parsedRepo = CartridgeRepository.parseUserInput(dep.repo!);
        } catch (_) {
          return null;
        }
        var candidates = activeCatalog
            .where((p) => p.repoId == parsedRepo.id && p.packageKey == dep.id)
            .toList();
        if (candidates.isEmpty) {
          final fetched = externalCatalogCache[parsedRepo.id] ??=
              await fetchRepositoryPackages(
                parsedRepo,
                httpClient: httpClientOverride,
                preferences: preferences,
                cacheDirOverride: cacheDirOverride,
              );
          if (!repoById.containsKey(parsedRepo.id) &&
              !externalReposToAdd.any((r) => r.id == parsedRepo.id)) {
            externalReposToAdd.add(parsedRepo);
          }
          candidates = fetched.where((p) => p.packageKey == dep.id).toList();
        }
        return candidates.firstOrNull;
      }

      // 2. Same repo as requester -> Official -> other enabled repos
      final sameRepo = activeCatalog
          .where((p) => p.repoId == requesterRepoId && p.packageKey == dep.id)
          .firstOrNull;
      if (sameRepo != null) return sameRepo;

      final official = activeCatalog
          .where(
            (p) =>
                p.repoId == CartridgeRepository.officialRepoId &&
                p.packageKey == dep.id,
          )
          .firstOrNull;
      if (official != null) return official;

      return activeCatalog.where((p) => p.packageKey == dep.id).firstOrNull;
    }

    Future<void> visit(CartridgePackage pkg, {required bool isTarget}) async {
      if (visiting.contains(pkg.packageKey)) return;
      if (scheduledKeys.contains(pkg.packageKey)) return;

      visiting.add(pkg.packageKey);

      if (!pkg.isCompatible) {
        incompatible.add(pkg);
      }

      for (final dep in pkg.dependencies) {
        // Check if already satisfied on disk
        final installedState = await _readInstalledState(
          baseDir: baseDir,
          pkg: CartridgePackage(
            id: dep.shortId,
            name: dep.shortId,
            version: '0.0.0',
            type: dep.type,
            path: dep.id,
          ),
          checkLoadedManagers: baseDirOverride == null,
        );
        final alreadySatisfied =
            installedState.isInstalled &&
            AppVersionUtils.meetsMinVersion(
              installedState.installedVersion,
              dep.minVersion,
            ) &&
            (dep.repo == null ||
                _matchesDepRepo(installedState.installedRepoId, dep.repo!));

        if (alreadySatisfied) continue;

        final depPkg = await findPackageForDep(dep, pkg.repoId);
        if (depPkg == null) {
          missingDeps.add(dep);
          continue;
        }
        if (dep.minVersion != null &&
            !AppVersionUtils.meetsMinVersion(depPkg.version, dep.minVersion)) {
          incompatible.add(depPkg);
        }
        await visit(depPkg, isTarget: false);
      }

      visiting.remove(pkg.packageKey);

      if (!scheduledKeys.contains(pkg.packageKey)) {
        scheduledKeys.add(pkg.packageKey);
        final currentInstalled = await _readInstalledState(
          baseDir: baseDir,
          pkg: pkg,
          checkLoadedManagers: baseDirOverride == null,
        );
        if (currentInstalled.isInstalled) {
          final currentRepo =
              currentInstalled.installedRepoId ??
              CartridgeRepository.officialRepoId;
          if (currentRepo != pkg.repoId) {
            replacements.add(
              CartridgeReplacementInfo(
                nextPackage: pkg,
                previousRepoId: currentRepo,
                previousRepoName:
                    currentInstalled.installedRepoName ?? currentRepo,
                previousVersion: currentInstalled.installedVersion,
              ),
            );
          }
        }
        orderedToInstall.add(pkg);
      }
    }

    await visit(target, isTarget: true);

    final hasUntrustedRepo = orderedToInstall.any((pkg) {
      if (pkg.isOfficial) return false;
      final repo = repoById[pkg.repoId];
      return repo == null || !repo.isTrusted;
    });

    final requiresConfirm =
        hasUntrustedRepo ||
        replacements.isNotEmpty ||
        externalReposToAdd.isNotEmpty;

    return CartridgeInstallPlan(
      target: target,
      packagesToInstall: orderedToInstall,
      replacements: replacements,
      externalReposToAdd: externalReposToAdd,
      missingDependencies: missingDeps,
      incompatiblePackages: incompatible,
      requiresTrustConfirmation: requiresConfirm,
    );
  }

  bool _matchesDepRepo(String? installedRepoId, String depRepoInput) {
    try {
      final parsed = CartridgeRepository.parseUserInput(depRepoInput);
      return (installedRepoId ?? CartridgeRepository.officialRepoId) ==
          parsed.id;
    } catch (_) {
      return true;
    }
  }

  /// Executes a pre-computed [plan] after user confirmation.
  Future<bool> executeInstallPlan(
    CartridgeInstallPlan plan, {
    PreferencesProvider? preferences,
    bool trustTargetRepo = false,
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    bool reloadManagers = true,
  }) async {
    if (plan.hasBlockers) return false;

    if (preferences != null) {
      for (final extRepo in plan.externalReposToAdd) {
        await preferences.addCartridgeRepository(extRepo);
      }
      if (trustTargetRepo && !plan.target.isOfficial) {
        await preferences.setCartridgeRepositoryTrusted(
          plan.target.repoId,
          true,
        );
      }
    }

    for (final pkg in plan.packagesToInstall) {
      final ok = await _installSinglePackageFiles(
        pkg,
        httpClientOverride: httpClientOverride,
        baseDirOverride: baseDirOverride,
        reloadManagers: false,
      );
      if (!ok) return false;
      await preferences?.setCartridgeEnabled(pkg.id, true, type: pkg.type);
    }

    if (reloadManagers) {
      await _reloadAllManagers();
    }
    return true;
  }

  /// Quick check for cartridge updates without needing explicit UI callers to filter.
  Future<int> checkForUpdates({
    PreferencesProvider? preferences,
    bool force = false,
    bool bypassHttpCache = false,
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    Directory? cacheDirOverride,
    bool includeLocalWorkspace = true,
  }) async {
    final lastCheck = _lastUpdateCheckAt;
    if (!force &&
        lastCheck != null &&
        DateTime.now().difference(lastCheck) < _updateCheckCooldown) {
      return updatesAvailableCount.value;
    }
    try {
      final list = await fetchCatalog(
        preferences: preferences,
        forceRefresh: true,
        bypassHttpCache: force || bypassHttpCache,
        httpClientOverride: httpClientOverride,
        baseDirOverride: baseDirOverride,
        cacheDirOverride: cacheDirOverride,
        includeLocalWorkspace: includeLocalWorkspace,
      );
      final updates = list.where((p) => p.hasUpdate).toList();
      packagesWithUpdate.value = updates;
      updatesAvailableCount.value = updates.length;
      if (baseDirOverride != null) {
        _lastUpdateCheckAt = DateTime.now();
      }
      return updates.length;
    } catch (e) {
      logger.d('[CartridgesRepositoryService] checkForUpdates error: $e');
      return updatesAvailableCount.value;
    }
  }

  /// Update all cartridges that currently have an update available.
  Future<bool> updateAllCartridges() async {
    final targets = List<CartridgePackage>.from(packagesWithUpdate.value);
    bool allSuccess = true;
    bool anySuccess = false;
    for (final pkg in targets) {
      final ok = await installOrUpdateCartridge(pkg, reloadManagers: false);
      if (ok) {
        anySuccess = true;
      } else {
        allSuccess = false;
      }
    }
    if (anySuccess) {
      await _reloadAllManagers();
    }
    return allSuccess;
  }

  /// Download and install or update a cartridge package (and auto-resolve deps).
  Future<bool> installOrUpdateCartridge(
    CartridgePackage pkg, {
    List<CartridgePackage>? catalog,
    PreferencesProvider? preferences,
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    bool reloadManagers = true,
  }) async {
    try {
      final plan = await resolveInstallPlan(
        pkg,
        catalog: catalog,
        preferences: preferences,
        httpClientOverride: httpClientOverride,
        baseDirOverride: baseDirOverride,
      );
      if (plan.hasBlockers) {
        logger.w(
          '[CartridgesRepositoryService] Install blocked for ${pkg.name}: '
          'missing=${plan.missingDependencies}, incompatible=${plan.incompatiblePackages.map((p) => p.id)}',
        );
        return false;
      }
      return await executeInstallPlan(
        plan,
        preferences: preferences,
        httpClientOverride: httpClientOverride,
        baseDirOverride: baseDirOverride,
        reloadManagers: reloadManagers,
      );
    } catch (e) {
      logger.e(
        '[CartridgesRepositoryService] Failed to install ${pkg.name}: $e',
      );
      return false;
    }
  }

  Future<bool> _installSinglePackageFiles(
    CartridgePackage pkg, {
    http.Client? httpClientOverride,
    Directory? baseDirOverride,
    bool reloadManagers = true,
  }) async {
    try {
      final baseDir = await getBaseCartridgesDirectory(
        baseDirOverride: baseDirOverride,
      );
      final targetDir = Directory(p.join(baseDir.path, pkg.path));
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }

      final criticalFiles = {'manifest.json', pkg.entry};
      final Set<String> writtenFiles = {};
      final client = httpClientOverride ?? AppHttpClient.instance.client;
      final baseUrl = (pkg.rawBaseUrl != null && pkg.rawBaseUrl!.isNotEmpty)
          ? pkg.rawBaseUrl!.replaceAll(RegExp(r'/+$'), '')
          : repoRawBaseUrl;

      Future<void> installFile(String fileName) async {
        final targetFile = File(p.join(targetDir.path, fileName));
        if (!await targetFile.parent.exists()) {
          await targetFile.parent.create(recursive: true);
        }

        // Local workspace override applies ONLY for official repo packages
        if (pkg.isOfficial && baseDirOverride == null) {
          final localPaths = [
            p.join(Directory.current.path, 'cartridges', pkg.path, fileName),
            p.join(
              Directory.current.path,
              '..',
              '..',
              'cartridges',
              pkg.path,
              fileName,
            ),
            p.join(
              Directory.current.path,
              '..',
              'cartridges',
              pkg.path,
              fileName,
            ),
          ];

          for (final lp in localPaths) {
            final f = File(lp);
            if (await f.exists()) {
              await f.copy(targetFile.path);
              writtenFiles.add(fileName);
              return;
            }
          }
        }

        final fileUrl = '$baseUrl/${pkg.path}/$fileName';
        final requestUri = _withRawCacheBuster(
          Uri.parse(fileUrl),
          pkg.version,
          param: 'v',
        );
        final partFile = File('${targetFile.path}.part');
        IOSink? sink;
        try {
          final request = http.Request('GET', requestUri);
          if (requestUri.host == 'raw.githubusercontent.com') {
            request.headers['Cache-Control'] = 'no-cache';
          }
          final response = await client
              .send(request)
              .timeout(const Duration(seconds: 15));
          if (response.statusCode == 200) {
            sink = partFile.openWrite();
            await sink.addStream(response.stream);
            await sink.close();
            sink = null;
            if (await targetFile.exists()) {
              await targetFile.delete();
            }
            await partFile.rename(targetFile.path);
            writtenFiles.add(fileName);
            return;
          }
          unawaited(response.stream.listen(null).cancel());
        } catch (_) {
          try {
            await sink?.close();
          } catch (_) {}
          sink = null;
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
        }

        logger.w(
          '[CartridgesRepositoryService] Could not find content for $fileName',
        );
      }

      const maxFileConcurrency = 4;
      for (var i = 0; i < pkg.files.length; i += maxFileConcurrency) {
        final end = (i + maxFileConcurrency) < pkg.files.length
            ? (i + maxFileConcurrency)
            : pkg.files.length;
        await Future.wait(pkg.files.sublist(i, end).map(installFile));
      }

      if (!criticalFiles.every(writtenFiles.contains)) {
        logger.e(
          '[CartridgesRepositoryService] Missing critical files for ${pkg.name} — aborting',
        );
        return false;
      }

      // Write provenance record
      final sourceFile = File(p.join(targetDir.path, '.source.json'));
      final provenance = CartridgeProvenance(
        repoId: pkg.repoId,
        repoName: pkg.repoName,
        sourceUrl: pkg.rawBaseUrl ?? repoRawBaseUrl,
        version: pkg.version,
        installedAt: DateTime.now().toUtc(),
      );
      await sourceFile.writeAsString(jsonEncode(provenance.toJson()));

      if (reloadManagers) {
        if (pkg.type == 'metadata') {
          MetadataSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'lyrics') {
          LyricsSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'auth') {
          AuthSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'audio') {
          AudioSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'scrobbling') {
          ScrobbleSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'handoff') {
          HandoffSourceManager.instance.clearUninstalled(pkg.id);
        }
        await _reloadAllManagers();
      } else if (baseDirOverride == null) {
        if (pkg.type == 'metadata') {
          MetadataSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'lyrics') {
          LyricsSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'auth') {
          AuthSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'audio') {
          AudioSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'scrobbling') {
          ScrobbleSourceManager.instance.clearUninstalled(pkg.id);
        } else if (pkg.type == 'handoff') {
          HandoffSourceManager.instance.clearUninstalled(pkg.id);
        }
      }

      packagesWithUpdate.value = packagesWithUpdate.value
          .where((p) => p.catalogKey != pkg.catalogKey)
          .toList();
      updatesAvailableCount.value = packagesWithUpdate.value.length;
      if (baseDirOverride == null) {
        _cachedCatalog = null;
      }
      logger.i(
        '[CartridgesRepositoryService] Successfully installed ${pkg.name} from ${pkg.repoName}',
      );
      return true;
    } catch (e) {
      logger.e(
        '[CartridgesRepositoryService] Failed to install ${pkg.name}: $e',
      );
      return false;
    }
  }

  /// Reloads all cartridge runtime managers after install/update/uninstall.
  Future<void> reloadAllManagers() => _reloadAllManagers();

  Future<void> _reloadAllManagers() async {
    await AuthSourceManager.instance.reload();
    await MetadataSourceManager.instance.reload();
    await LyricsSourceManager.instance.reload();
    await AudioSourceManager.instance.reload();
    await ScrobbleSourceManager.instance.reload();
    await HandoffSourceManager.instance.reload();
  }

  /// Uninstall a cartridge by removing its directory.
  Future<bool> uninstallCartridge(
    CartridgePackage pkg, {
    Directory? baseDirOverride,
    bool reloadManagers = true,
  }) async {
    try {
      final baseDir = await getBaseCartridgesDirectory(
        baseDirOverride: baseDirOverride,
      );
      final targetDir = Directory(p.join(baseDir.path, pkg.path));
      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }

      if (reloadManagers) {
        if (pkg.type == 'metadata') {
          MetadataSourceManager.instance.unregisterSource(pkg.id);
        } else if (pkg.type == 'lyrics') {
          LyricsSourceManager.instance.unregisterSource(pkg.id);
        } else if (pkg.type == 'auth') {
          AuthSourceManager.instance.unregisterSource(pkg.id);
        } else if (pkg.type == 'audio') {
          AudioSourceManager.instance.unregisterSource(pkg.id);
        } else if (pkg.type == 'scrobbling') {
          ScrobbleSourceManager.instance.unregisterSource(pkg.id);
        } else if (pkg.type == 'handoff') {
          HandoffSourceManager.instance.unregisterSource(pkg.id);
        }
        await _reloadAllManagers();
      }

      packagesWithUpdate.value = packagesWithUpdate.value
          .where((p) => p.packageKey != pkg.packageKey)
          .toList();
      updatesAvailableCount.value = packagesWithUpdate.value.length;
      if (baseDirOverride == null) {
        _cachedCatalog = null;
      }
      logger.i(
        '[CartridgesRepositoryService] Successfully uninstalled ${pkg.name}',
      );
      return true;
    } catch (e) {
      logger.e(
        '[CartridgesRepositoryService] Failed to uninstall ${pkg.name}: $e',
      );
      return false;
    }
  }
}

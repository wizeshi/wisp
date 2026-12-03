import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:wisp_installer/installation/models/installer_provider_item.dart';

export 'package:wisp_installer/installation/models/installer_provider_item.dart';

class ProviderCatalogResult {
  final List<InstallerProviderItem> providers;
  final String? errorMessage;
  final bool isFromLocalFallback;

  const ProviderCatalogResult({
    required this.providers,
    this.errorMessage,
    this.isFromLocalFallback = false,
  });
}

class ProviderCatalogService {
  static const List<String> _typeOrder = [
    'metadata',
    'audio',
    'lyrics',
    'auth',
  ];

  static String normalizeDependencyKey(String rawDependency) {
    final trimmed = rawDependency.trim().toLowerCase();
    if (trimmed.contains('/')) {
      return trimmed;
    }
    return 'auth/$trimmed';
  }

  static int _compareProviders(
    InstallerProviderItem a,
    InstallerProviderItem b,
  ) {
    final typeA = _typeOrder.indexOf(a.type.toLowerCase());
    final typeB = _typeOrder.indexOf(b.type.toLowerCase());
    final rankA = typeA == -1 ? 999 : typeA;
    final rankB = typeB == -1 ? 999 : typeB;
    if (rankA != rankB) return rankA.compareTo(rankB);
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  Future<ProviderCatalogResult> fetchCatalog({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    final Map<String, InstallerProviderItem> discovered = {};
    String? remoteError;
    var usedLocalFallback = false;

    try {
      // 1. Try remote GitHub Git Trees API
      try {
        final treeRes = await httpClient
            .get(
              Uri.parse(
                'https://api.github.com/repos/$wispRepo/git/trees/main?recursive=1',
              ),
              headers: {
                'Accept': 'application/vnd.github.v3+json',
                'User-Agent': 'wisp-installer',
              },
            )
            .timeout(const Duration(seconds: 8));

        if (treeRes.statusCode == 200) {
          final treeData = jsonDecode(treeRes.body) as Map<String, dynamic>;
          final tree =
              (treeData['tree'] as List<dynamic>?)
                  ?.cast<Map<String, dynamic>>() ??
              [];

          final manifestEntries = tree.where((item) {
            final path = (item['path'] as String? ?? '').replaceAll('\\', '/');
            return path.startsWith('providers/') &&
                path.endsWith('/manifest.json');
          }).toList();

          final blobsByDir = <String, List<String>>{};
          for (final item in tree) {
            if (item['type'] != 'blob') continue;
            final itemPath = (item['path'] as String? ?? '').replaceAll(
              '\\',
              '/',
            );
            if (!itemPath.startsWith('providers/')) continue;
            final dir = p.dirname(itemPath).replaceAll('\\', '/');
            blobsByDir.putIfAbsent(dir, () => []).add(p.basename(itemPath));
          }

          final fetchedItems = await Future.wait(
            manifestEntries.map((entry) async {
              final manifestPath = (entry['path'] as String).replaceAll(
                '\\',
                '/',
              );
              final parentDir = p.dirname(manifestPath).replaceAll('\\', '/');
              final relativeProviderPath = parentDir.substring(
                'providers/'.length,
              );
              final siblingFiles = blobsByDir[parentDir] ?? const <String>[];

              try {
                final rawManifestUrl =
                    '$providersRawBaseUrl/$relativeProviderPath/manifest.json';
                final mRes = await httpClient
                    .get(Uri.parse(rawManifestUrl))
                    .timeout(const Duration(seconds: 6));

                if (mRes.statusCode == 200) {
                  final json = jsonDecode(mRes.body) as Map<String, dynamic>;
                  json['path'] = relativeProviderPath;
                  json['files'] = siblingFiles.isNotEmpty
                      ? siblingFiles
                      : ['manifest.json', 'index.js'];
                  return InstallerProviderItem.fromJson(json);
                }
              } catch (_) {}
              return null;
            }),
          );

          for (final item in fetchedItems) {
            if (item != null && item.id.isNotEmpty) {
              discovered[item.uniqueKey] = item;
            }
          }
        } else {
          remoteError =
              'GitHub provider catalog returned HTTP ${treeRes.statusCode}.';
        }
      } catch (e) {
        remoteError = 'Could not reach provider repository: $e';
      }

      // 2. Discover from local workspace providers directories if present
      final potentialRoots = [
        p.join(Directory.current.path, 'providers'),
        p.join(Directory.current.path, '..', '..', 'providers'),
        p.join(Directory.current.path, '..', 'providers'),
      ];

      for (final rootPath in potentialRoots) {
        final rootDir = Directory(rootPath);
        if (!rootDir.existsSync()) continue;

        try {
          final manifests = rootDir
              .listSync(recursive: true)
              .whereType<File>()
              .where(
                (f) => p.basename(f.path).toLowerCase() == 'manifest.json',
              );

          for (final manifestFile in manifests) {
            try {
              final content = await manifestFile.readAsString();
              final json = jsonDecode(content) as Map<String, dynamic>;
              final providerDir = manifestFile.parent;
              final relativePath = p
                  .relative(providerDir.path, from: rootDir.path)
                  .replaceAll('\\', '/');

              final files = providerDir
                  .listSync()
                  .whereType<File>()
                  .map((f) => p.basename(f.path))
                  .toList();

              json['path'] = relativePath;
              json['files'] = files.isNotEmpty
                  ? files
                  : ['manifest.json', 'index.js'];
              json['localBasePath'] = providerDir.path;

              final item = InstallerProviderItem.fromJson(json);
              if (item.id.isNotEmpty) {
                if (!discovered.containsKey(item.uniqueKey)) {
                  usedLocalFallback = true;
                  discovered[item.uniqueKey] = item;
                } else {
                  discovered[item.uniqueKey] = discovered[item.uniqueKey]!
                      .copyWith(localBasePath: providerDir.path);
                }
              }
            } catch (_) {}
          }
        } catch (_) {}
      }
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }

    final providers = discovered.values.toList()..sort(_compareProviders);
    return ProviderCatalogResult(
      providers: providers,
      errorMessage: providers.isEmpty ? remoteError : null,
      isFromLocalFallback: usedLocalFallback && remoteError != null,
    );
  }

  /// Toggles [uniqueKey] in [providers] and enforces dependency consistency:
  /// - Selecting a provider recursively selects all declared dependencies.
  /// - Deselecting a provider recursively deselects any providers that depend on it.
  static void toggleProviderWithDependencies(
    List<InstallerProviderItem> providers,
    String uniqueKey,
    bool selected,
  ) {
    final byKey = {for (final item in providers) item.uniqueKey: item};
    final target = byKey[uniqueKey];
    if (target == null) return;

    if (selected) {
      final visited = <String>{};
      void selectWithDeps(InstallerProviderItem item) {
        if (!visited.add(item.uniqueKey)) return;
        item.isSelected = true;
        for (final rawDep in item.dependencies) {
          final depKey = normalizeDependencyKey(rawDep);
          final depItem = byKey[depKey];
          if (depItem != null) {
            selectWithDeps(depItem);
          }
        }
      }

      selectWithDeps(target);
    } else {
      final visited = <String>{};
      void deselectWithDependents(InstallerProviderItem item) {
        if (!visited.add(item.uniqueKey)) return;
        item.isSelected = false;
        for (final candidate in providers) {
          final dependsOnItem = candidate.dependencies.any(
            (rawDep) => normalizeDependencyKey(rawDep) == item.uniqueKey,
          );
          if (dependsOnItem) {
            deselectWithDependents(candidate);
          }
        }
      }

      deselectWithDependents(target);
    }
  }

  static List<String> getDependentsOf(
    List<InstallerProviderItem> providers,
    InstallerProviderItem target,
  ) {
    return providers
        .where(
          (candidate) =>
              candidate.isSelected &&
              candidate.dependencies.any(
                (dep) => normalizeDependencyKey(dep) == target.uniqueKey,
              ),
        )
        .map((p) => p.name)
        .toList();
  }

  Future<List<String>> installSelectedProviders(
    List<InstallerProviderItem> selected,
    Directory baseProvidersDir, {
    http.Client? client,
    void Function(int completed, int total, String message)? onProgress,
    void Function(String message)? onLog,
  }) async {
    if (selected.isEmpty) return const [];

    if (!await baseProvidersDir.exists()) {
      await baseProvidersDir.create(recursive: true);
    }

    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    final installedNames = <String>[];

    try {
      for (var i = 0; i < selected.length; i++) {
        final item = selected[i];
        onProgress?.call(
          i,
          selected.length,
          'Installing ${item.name} (${i + 1}/${selected.length})...',
        );
        onLog?.call('Installing provider ${item.name} (${item.uniqueKey})...');

        final targetDir = Directory(p.join(baseProvidersDir.path, item.path));
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
        }

        var filesWritten = 0;
        for (final fileName in item.files) {
          Uint8List? bytes;

          // 1. Try remote download as raw bytes (preserves PNGs/binary assets)
          try {
            final res = await httpClient
                .get(Uri.parse('$providersRawBaseUrl/${item.path}/$fileName'))
                .timeout(const Duration(seconds: 10));

            if (res.statusCode == 200) {
              bytes = res.bodyBytes;
            }
          } catch (_) {}

          // 2. Fallback to local repo paths if available
          if (bytes == null) {
            final localPaths = [
              if (item.localBasePath != null)
                p.join(item.localBasePath!, fileName),
              p.join(Directory.current.path, 'providers', item.path, fileName),
              p.join(
                Directory.current.path,
                '..',
                '..',
                'providers',
                item.path,
                fileName,
              ),
              p.join(
                Directory.current.path,
                '..',
                'providers',
                item.path,
                fileName,
              ),
            ];

            for (final lp in localPaths) {
              final f = File(lp);
              if (await f.exists()) {
                try {
                  bytes = await f.readAsBytes();
                  break;
                } catch (_) {}
              }
            }
          }

          if (bytes != null) {
            final targetFile = File(p.join(targetDir.path, fileName));
            await targetFile.parent.create(recursive: true);
            await targetFile.writeAsBytes(bytes, flush: true);
            filesWritten++;
          }
        }

        if (filesWritten == 0) {
          throw StateError(
            'Failed to download files for provider "${item.name}".',
          );
        }

        installedNames.add('${item.name} (${item.type})');
        onProgress?.call(
          i + 1,
          selected.length,
          'Installed ${item.name} (${i + 1}/${selected.length})',
        );
      }
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }

    return installedNames;
  }
}

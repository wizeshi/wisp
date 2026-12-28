import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:wisp_installer/installation/models/installer_cartridge_item.dart';

export 'package:wisp_installer/installation/models/installer_cartridge_item.dart';

class CartridgeCatalogResult {
  final List<InstallerCartridgeItem> cartridges;
  final String? errorMessage;
  final bool isFromLocalFallback;

  const CartridgeCatalogResult({
    required this.cartridges,
    this.errorMessage,
    this.isFromLocalFallback = false,
  });
}

class CartridgeCatalogService {
  static const List<String> _typeOrder = [
    'metadata',
    'audio',
    'lyrics',
    'auth',
    'scrobbling',
    'handoff',
  ];

  static String normalizeDependencyKey(String rawDependency) {
    final trimmed = rawDependency.trim().toLowerCase();
    if (trimmed.contains('/')) {
      return trimmed;
    }
    return 'auth/$trimmed';
  }

  static int _compareCartridges(
    InstallerCartridgeItem a,
    InstallerCartridgeItem b,
  ) {
    final typeA = _typeOrder.indexOf(a.type.toLowerCase());
    final typeB = _typeOrder.indexOf(b.type.toLowerCase());
    final rankA = typeA == -1 ? 999 : typeA;
    final rankB = typeB == -1 ? 999 : typeB;
    if (rankA != rankB) return rankA.compareTo(rankB);
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  Future<CartridgeCatalogResult> fetchCatalog({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    final Map<String, InstallerCartridgeItem> discovered = {};
    String? remoteError;
    var usedLocalFallback = false;

    try {
      // 1a. Try cartridges.json index first (fast, avoids GitHub API rate limits)
      var indexLoaded = false;
      const indexCandidates = [
        ('https://raw.githubusercontent.com/$wispRepo/main/cartridges/cartridges.json', cartridgesRawBaseUrl),
        ('https://raw.githubusercontent.com/$wispRepo/main/cartridges.json', cartridgesRawBaseUrl),
      ];
      for (final (indexUrl, rawBase) in indexCandidates) {
        try {
          final res = await httpClient
              .get(Uri.parse(indexUrl))
              .timeout(const Duration(seconds: 6));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            if (decoded is Map<String, dynamic>) {
              final rawEntries =
                  (decoded['cartridges'] as List<dynamic>?) ?? const [];
              for (final entry in rawEntries) {
                if (entry is! Map) continue;
                final map = Map<String, dynamic>.from(entry);
                map['rawBaseUrl'] = rawBase;
                final item = InstallerCartridgeItem.fromJson(map);
                if (item.id.isNotEmpty) {
                  discovered[item.uniqueKey] = item;
                }
              }
              if (discovered.isNotEmpty) {
                indexLoaded = true;
                break;
              }
            }
          }
        } catch (_) {}
      }

      // 1b. Fall back to GitHub Git Trees API scanning cartridges/
      if (!indexLoaded) {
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

            const activePrefix = 'cartridges/';
            const rawBase = cartridgesRawBaseUrl;

            final manifestEntries = tree.where((item) {
              final path = (item['path'] as String? ?? '').replaceAll('\\', '/');
              return path.startsWith(activePrefix) &&
                  path.endsWith('/manifest.json');
            }).toList();

            final blobsByDir = <String, List<String>>{};
            for (final item in tree) {
              if (item['type'] != 'blob') continue;
              final itemPath = (item['path'] as String? ?? '').replaceAll(
                '\\',
                '/',
              );
              if (!itemPath.startsWith(activePrefix)) continue;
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
                final relativePath = parentDir.substring(activePrefix.length);
                final siblingFiles = blobsByDir[parentDir] ?? const <String>[];

                try {
                  final rawManifestUrl = '$rawBase/$relativePath/manifest.json';
                  final mRes = await httpClient
                      .get(Uri.parse(rawManifestUrl))
                      .timeout(const Duration(seconds: 6));

                  if (mRes.statusCode == 200) {
                    final json = jsonDecode(mRes.body) as Map<String, dynamic>;
                    json['path'] = relativePath;
                    json['rawBaseUrl'] = rawBase;
                    json['files'] = siblingFiles.isNotEmpty
                        ? siblingFiles
                        : ['manifest.json', json['entry'] ?? 'index.js'];
                    return InstallerCartridgeItem.fromJson(json);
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
                'GitHub cartridge catalog returned HTTP ${treeRes.statusCode}.';
          }
        } catch (e) {
          remoteError = 'Could not reach cartridge repository: $e';
        }
      }

      // 2. Discover from local workspace cartridges/ if present
      final potentialRoots = [
        p.join(Directory.current.path, 'cartridges'),
        p.join(Directory.current.path, '..', '..', 'cartridges'),
        p.join(Directory.current.path, '..', 'cartridges'),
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
              final cartridgeDir = manifestFile.parent;
              final relativePath = p
                  .relative(cartridgeDir.path, from: rootDir.path)
                  .replaceAll('\\', '/');

              final files = cartridgeDir
                  .listSync()
                  .whereType<File>()
                  .map((f) => p.basename(f.path))
                  .toList();

              json['path'] = relativePath;
              json['files'] = files.isNotEmpty
                  ? files
                  : ['manifest.json', json['entry'] ?? 'index.js'];
              json['localBasePath'] = cartridgeDir.path;

              final item = InstallerCartridgeItem.fromJson(json);
              if (item.id.isNotEmpty) {
                if (!discovered.containsKey(item.uniqueKey)) {
                  usedLocalFallback = true;
                  discovered[item.uniqueKey] = item;
                } else {
                  discovered[item.uniqueKey] = discovered[item.uniqueKey]!
                      .copyWith(localBasePath: cartridgeDir.path);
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

    final cartridges = discovered.values.toList()..sort(_compareCartridges);
    return CartridgeCatalogResult(
      cartridges: cartridges,
      errorMessage: cartridges.isEmpty ? remoteError : null,
      isFromLocalFallback: usedLocalFallback && remoteError != null,
    );
  }

  /// Toggles [uniqueKey] in [cartridges] and enforces dependency consistency:
  /// - Selecting a cartridge recursively selects all declared dependencies.
  /// - Deselecting a cartridge recursively deselects any cartridges that depend on it.
  static void toggleCartridgeWithDependencies(
    List<InstallerCartridgeItem> cartridges,
    String uniqueKey,
    bool selected,
  ) {
    final byKey = {for (final item in cartridges) item.uniqueKey: item};
    final target = byKey[uniqueKey];
    if (target == null) return;

    if (selected) {
      final visited = <String>{};
      void selectWithDeps(InstallerCartridgeItem item) {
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
      void deselectWithDependents(InstallerCartridgeItem item) {
        if (!visited.add(item.uniqueKey)) return;
        item.isSelected = false;
        for (final candidate in cartridges) {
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
    List<InstallerCartridgeItem> cartridges,
    InstallerCartridgeItem target,
  ) {
    return cartridges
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

  Future<List<String>> installSelectedCartridges(
    List<InstallerCartridgeItem> selected,
    Directory baseCartridgesDir, {
    http.Client? client,
    void Function(int completed, int total, String message)? onProgress,
    void Function(String message)? onLog,
  }) async {
    if (selected.isEmpty) return const [];

    if (!await baseCartridgesDir.exists()) {
      await baseCartridgesDir.create(recursive: true);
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
        onLog?.call('Installing cartridge ${item.name} (${item.uniqueKey})...');

        final targetDir = Directory(p.join(baseCartridgesDir.path, item.path));
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
        }

        var filesWritten = 0;
        for (final fileName in item.files) {
          Uint8List? bytes;

          // 1. Try remote download as raw bytes (preserves PNGs/binary assets)
          final base = item.rawBaseUrl ?? cartridgesRawBaseUrl;
          for (final url in ['$base/${item.path}/$fileName']) {
            try {
              final res = await httpClient
                  .get(Uri.parse(url))
                  .timeout(const Duration(seconds: 10));
              if (res.statusCode == 200) {
                bytes = res.bodyBytes;
                break;
              }
            } catch (_) {}
          }

          // 2. Fallback to local repo paths if available
          if (bytes == null) {
            final localPaths = [
              if (item.localBasePath != null)
                p.join(item.localBasePath!, fileName),
              p.join(Directory.current.path, 'cartridges', item.path, fileName),
              p.join(
                Directory.current.path,
                '..',
                '..',
                'cartridges',
                item.path,
                fileName,
              ),
              p.join(
                Directory.current.path,
                '..',
                'cartridges',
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
            'Failed to download files for cartridge "${item.name}".',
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

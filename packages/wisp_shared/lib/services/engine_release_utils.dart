import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

class EngineInstallMetadata {
  final String? version;
  final String? sha256;
  final DateTime? installedAt;
  final String source;
  final String? fileName;
  final String? manifestVersion;
  final int? fileSize;
  final int? fileModifiedMs;

  const EngineInstallMetadata({
    this.version,
    this.sha256,
    this.installedAt,
    this.source = 'github',
    this.fileName,
    this.manifestVersion,
    this.fileSize,
    this.fileModifiedMs,
  });

  EngineInstallMetadata copyWith({
    String? version,
    String? sha256,
    DateTime? installedAt,
    String? source,
    String? fileName,
    String? manifestVersion,
    int? fileSize,
    int? fileModifiedMs,
  }) {
    return EngineInstallMetadata(
      version: version ?? this.version,
      sha256: sha256 ?? this.sha256,
      installedAt: installedAt ?? this.installedAt,
      source: source ?? this.source,
      fileName: fileName ?? this.fileName,
      manifestVersion: manifestVersion ?? this.manifestVersion,
      fileSize: fileSize ?? this.fileSize,
      fileModifiedMs: fileModifiedMs ?? this.fileModifiedMs,
    );
  }

  Map<String, dynamic> toJson() => {
        if (version != null) 'version': version,
        if (sha256 != null) 'sha256': sha256,
        if (installedAt != null)
          'installedAt': installedAt!.toUtc().toIso8601String(),
        'source': source,
        if (fileName != null) 'fileName': fileName,
        if (manifestVersion != null) 'manifestVersion': manifestVersion,
        if (fileSize != null) 'fileSize': fileSize,
        if (fileModifiedMs != null) 'fileModifiedMs': fileModifiedMs,
      };

  factory EngineInstallMetadata.fromJson(Map<String, dynamic> json) {
    final installedAtRaw = json['installedAt'] as String?;
    return EngineInstallMetadata(
      version: json['version'] as String?,
      sha256: json['sha256'] as String?,
      installedAt:
          installedAtRaw != null ? DateTime.tryParse(installedAtRaw) : null,
      source: (json['source'] as String?) ?? 'github',
      fileName: json['fileName'] as String?,
      manifestVersion: json['manifestVersion'] as String?,
      fileSize: (json['fileSize'] as num?)?.toInt(),
      fileModifiedMs: (json['fileModifiedMs'] as num?)?.toInt(),
    );
  }

  static File sidecarFileFor(File engineFile) {
    final dir = p.dirname(engineFile.path);
    final baseName = p.basenameWithoutExtension(engineFile.path);
    return File(p.join(dir, '$baseName.meta.json'));
  }

  static Future<EngineInstallMetadata?> readSidecar(File engineFile) async {
    try {
      final sidecar = sidecarFileFor(engineFile);
      if (!await sidecar.exists()) return null;
      final raw = await sidecar.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return EngineInstallMetadata.fromJson(decoded);
      }
      if (decoded is Map) {
        return EngineInstallMetadata.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeSidecar(
    File engineFile,
    EngineInstallMetadata meta,
  ) async {
    final sidecar = sidecarFileFor(engineFile);
    await sidecar.parent.create(recursive: true);
    final encoded = const JsonEncoder.withIndent('  ').convert(meta.toJson());
    await sidecar.writeAsString(encoded);
  }
}

class GitHubReleaseAsset {
  final String name;
  final String downloadUrl;
  final int size;
  final String? sha256Digest;

  const GitHubReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
    this.sha256Digest,
  });

  factory GitHubReleaseAsset.fromJson(Map<String, dynamic> json) {
    final rawDigest = json['digest'] as String?;
    String? normalizedDigest;
    if (rawDigest != null && rawDigest.isNotEmpty) {
      normalizedDigest = rawDigest.toLowerCase().startsWith('sha256:')
          ? rawDigest.substring('sha256:'.length).toLowerCase().trim()
          : rawDigest.toLowerCase().trim();
    }
    return GitHubReleaseAsset(
      name: (json['name'] as String?) ?? '',
      downloadUrl: (json['browser_download_url'] as String?) ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256Digest: normalizedDigest,
    );
  }
}

class GitHubReleaseInfo {
  final String tagName;
  final String name;
  final DateTime? publishedAt;
  final String body;
  final List<GitHubReleaseAsset> assets;

  const GitHubReleaseInfo({
    required this.tagName,
    required this.name,
    this.publishedAt,
    this.body = '',
    this.assets = const [],
  });

  GitHubReleaseAsset? findAsset(String assetName) {
    for (final asset in assets) {
      if (asset.name == assetName) return asset;
    }
    final lower = assetName.toLowerCase();
    for (final asset in assets) {
      if (asset.name.toLowerCase() == lower) return asset;
    }
    return null;
  }

  factory GitHubReleaseInfo.fromJson(Map<String, dynamic> json) {
    final publishedRaw = json['published_at'] as String?;
    final rawAssets = json['assets'];
    final assets = <GitHubReleaseAsset>[];
    if (rawAssets is List) {
      for (final item in rawAssets) {
        if (item is Map<String, dynamic>) {
          assets.add(GitHubReleaseAsset.fromJson(item));
        } else if (item is Map) {
          assets.add(
            GitHubReleaseAsset.fromJson(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    return GitHubReleaseInfo(
      tagName: (json['tag_name'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      publishedAt:
          publishedRaw != null ? DateTime.tryParse(publishedRaw) : null,
      body: (json['body'] as String?) ?? '',
      assets: assets,
    );
  }
}

class GitHubRateLimitException implements Exception {
  final String message;
  const GitHubRateLimitException([
    this.message = 'GitHub API rate limit reached. Try again later.',
  ]);

  @override
  String toString() => message;
}

class GitHubReleaseChecker {
  const GitHubReleaseChecker();

  static Future<GitHubReleaseInfo> fetchLatestRelease(
    String ownerRepo, {
    http.Client? client,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final ownsClient = client == null;
    final effectiveClient = client ?? http.Client();
    try {
      final uri =
          Uri.parse('https://api.github.com/repos/$ownerRepo/releases/latest');
      final response = await effectiveClient.get(
        uri,
        headers: const {
          'User-Agent': 'wisp-app',
          'Accept': 'application/vnd.github+json',
        },
      ).timeout(timeout);

      if (response.statusCode == 403 || response.statusCode == 429) {
        final remaining = response.headers['x-ratelimit-remaining'];
        if (response.statusCode == 429 ||
            remaining == '0' ||
            response.body.toLowerCase().contains('rate limit')) {
          throw const GitHubRateLimitException();
        }
      }

      if (response.statusCode != 200) {
        throw HttpException(
          'GitHub release check failed for $ownerRepo (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Unexpected GitHub release JSON response.');
      }
      return GitHubReleaseInfo.fromJson(decoded);
    } finally {
      if (ownsClient) {
        effectiveClient.close();
      }
    }
  }
}

class JarInspectionResult {
  final bool isValid;
  final String? error;
  final String? implementationVersion;
  final String? metrolistVersion;
  final String? mainClass;

  const JarInspectionResult({
    required this.isValid,
    this.error,
    this.implementationVersion,
    this.metrolistVersion,
    this.mainClass,
  });

  String? get detectedVersion =>
      (implementationVersion != null && implementationVersion!.isNotEmpty)
          ? implementationVersion
          : (metrolistVersion != null && metrolistVersion!.isNotEmpty)
              ? metrolistVersion
              : null;
}

class EngineFileUtils {
  EngineFileUtils._();

  static Future<String> computeFileSha256(File file) {
    final path = file.path;
    return Isolate.run(() => _computeSha256InIsolate(path));
  }

  static Future<String> computeFileSha256Cached(
    File file,
    EngineInstallMetadata? meta,
  ) async {
    if (meta != null &&
        meta.sha256 != null &&
        meta.sha256!.isNotEmpty &&
        meta.fileSize != null &&
        meta.fileModifiedMs != null) {
      try {
        final stat = await file.stat();
        if (stat.size == meta.fileSize &&
            stat.modified.millisecondsSinceEpoch == meta.fileModifiedMs) {
          return meta.sha256!.toLowerCase();
        }
      } catch (_) {}
    }
    return computeFileSha256(file);
  }

  static Future<String> _computeSha256InIsolate(String path) async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString().toLowerCase();
  }

  static Future<JarInspectionResult> inspectJarFile(File file) {
    final path = file.path;
    return Isolate.run(() => _inspectJarFileInIsolate(path));
  }

  static Future<JarInspectionResult> _inspectJarFileInIsolate(
    String path,
  ) async {
    final file = File(path);
    if (!await file.exists()) {
      return const JarInspectionResult(
        isValid: false,
        error: 'JAR file does not exist.',
      );
    }

    final length = await file.length();
    if (length < 4) {
      return const JarInspectionResult(
        isValid: false,
        error: 'File is empty or too small to be a valid JAR.',
      );
    }

    // Check ZIP magic bytes (PK\x03\x04 or empty archive PK\x05\x06)
    final raf = await file.open();
    try {
      final header = await raf.read(4);
      final isZipMagic = header.length == 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          ((header[2] == 0x03 && header[3] == 0x04) ||
              (header[2] == 0x05 && header[3] == 0x06));
      if (!isZipMagic) {
        return const JarInspectionResult(
          isValid: false,
          error: 'File is not a valid ZIP/JAR archive.',
        );
      }
    } finally {
      await raf.close();
    }

    InputFileStream? input;
    try {
      input = InputFileStream(file.path);
      final archive = ZipDecoder().decodeStream(input);
      ArchiveFile? manifestFile;
      for (final entry in archive) {
        if (entry.name.toUpperCase() == 'META-INF/MANIFEST.MF' &&
            entry.isFile) {
          manifestFile = entry;
          break;
        }
      }

      if (manifestFile == null) {
        return const JarInspectionResult(
          isValid: false,
          error: 'Archive is missing META-INF/MANIFEST.MF.',
        );
      }

      final manifestText =
          utf8.decode(manifestFile.content, allowMalformed: true);
      final headers = _parseManifestHeaders(manifestText);
      return JarInspectionResult(
        isValid: true,
        mainClass: headers['main-class'],
        implementationVersion: headers['implementation-version'],
        metrolistVersion: headers['metrolist-version'],
      );
    } catch (e) {
      return JarInspectionResult(
        isValid: false,
        error: 'Failed to inspect JAR archive: $e',
      );
    } finally {
      await input?.close();
    }
  }

  static Map<String, String> _parseManifestHeaders(String text) {
    // Unfold RFC-style manifest continuation lines (lines starting with space)
    final rawLines = text.split(RegExp(r'\r?\n'));
    final unfolded = <String>[];
    for (final line in rawLines) {
      if (line.startsWith(' ') && unfolded.isNotEmpty) {
        unfolded[unfolded.length - 1] += line.substring(1);
      } else {
        unfolded.add(line);
      }
    }
    final result = <String, String>{};
    for (final line in unfolded) {
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      final key = line.substring(0, idx).trim().toLowerCase();
      final value = line.substring(idx + 1).trim();
      if (key.isNotEmpty && value.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  static Future<void> atomicReplaceFile(
    File tempFile,
    File destination, {
    int maxRetries = 5,
  }) async {
    await destination.parent.create(recursive: true);

    Object? lastError;
    for (var attempt = 0; attempt < maxRetries; attempt++) {
      try {
        if (await destination.exists()) {
          await destination.delete();
        }
        try {
          await tempFile.rename(destination.path);
          return;
        } catch (_) {
          await tempFile.copy(destination.path);
          try {
            if (await tempFile.exists()) {
              await tempFile.delete();
            }
          } catch (_) {}
          return;
        }
      } on FileSystemException catch (e) {
        lastError = e;
        final code = e.osError?.errorCode;
        // Retry on Windows sharing/access lock errors (32 = sharing violation, 5 = access denied)
        if ((code == 32 || code == 5 || Platform.isWindows) &&
            attempt < maxRetries - 1) {
          await Future<void>.delayed(
            Duration(milliseconds: 150 * (attempt + 1)),
          );
          continue;
        }
        rethrow;
      }
    }
    if (lastError != null) throw lastError;
  }

  static bool isSameVersion(String? a, String? b) {
    if (a == null || b == null) return false;
    final normA = a.trim().toLowerCase().replaceFirst(RegExp(r'^v'), '');
    final normB = b.trim().toLowerCase().replaceFirst(RegExp(r'^v'), '');
    return normA.isNotEmpty && normA == normB;
  }
}

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:wisp_jvm/wisp_jvm.dart';

/// Handles installation of InnerTubeXStreamExtractor and Java runtime.
class InnerTubeXInstaller {
  static const String githubRepo = 'wizeshi/InnerTubeXStreamExtractor';
  static const String assetName = 'innertubex.jar';
  static const String defaultDownloadUrl =
      'https://github.com/wizeshi/InnerTubeXStreamExtractor/releases/latest/download/innertubex.jar';

  late final JvmDownloadService _downloadService;
  late final WispSupportDirectory _wispSupportDirectory;

  InnerTubeXInstaller() {
    _downloadService = JvmDownloadService();
    _wispSupportDirectory = WispSupportDirectory();
  }

  /// Resolves the canonical InnerTubeX companion JAR location.
  Future<File> getJarFile() async {
    final supportDirectory = await _wispSupportDirectory.get();
    return File(p.join(supportDirectory.path, 'innertubex', assetName));
  }

  /// Installs InnerTubeXStreamExtractor and Java 21 runtime, yielding progress updates.
  Stream<EngineInstallProgress> installInnerTubeX({
    String? downloadUrl,
    String? releaseVersion,
    String? expectedSha256,
  }) async* {
    if (Platform.isIOS) {
      throw UnsupportedError('InnerTubeX is not supported on iOS.');
    }
    if (!await JvmRuntimeManager.instance.isInstalled()) {
      yield* JvmRuntimeManager.instance.installJre();
    }

    yield* installJarOnly(
      downloadUrl: downloadUrl,
      releaseVersion: releaseVersion,
      expectedSha256: expectedSha256,
    );
  }

  /// Installs only the InnerTubeXStreamExtractor JAR, assuming Java 21 runtime is installed.
  Stream<EngineInstallProgress> installJarOnly({
    String? downloadUrl,
    String? releaseVersion,
    String? expectedSha256,
  }) async* {
    if (Platform.isIOS) {
      throw UnsupportedError('InnerTubeX is not supported on iOS.');
    }
    final innerTubeUrl =
        (downloadUrl != null && downloadUrl.isNotEmpty) ? downloadUrl : defaultDownloadUrl;
    final jarFile = await getJarFile();
    await jarFile.parent.create(recursive: true);
    final tempFile = File('${jarFile.path}.tmp');

    try {
      yield const EngineInstallProgress('Downloading InnerTubeXStreamExtractor...');
      await for (final progress in _downloadWithProgress(innerTubeUrl, tempFile)) {
        yield progress;
      }

      yield const EngineInstallProgress('Validating InnerTubeX JAR...');
      final inspection = await EngineFileUtils.inspectJarFile(tempFile);
      if (!inspection.isValid) {
        throw FormatException(
          inspection.error ?? 'Downloaded InnerTubeX JAR is invalid.',
        );
      }

      final digest = await EngineFileUtils.computeFileSha256(tempFile);
      if (expectedSha256 != null &&
          expectedSha256.isNotEmpty &&
          digest != expectedSha256.toLowerCase()) {
        throw FormatException(
          'Checksum mismatch for InnerTubeX JAR (expected $expectedSha256, got $digest).',
        );
      }

      yield const EngineInstallProgress('Installing InnerTubeXStreamExtractor...');
      await EngineFileUtils.atomicReplaceFile(tempFile, jarFile);
      final stat = await jarFile.stat();

      await EngineInstallMetadata.writeSidecar(
        jarFile,
        EngineInstallMetadata(
          version: releaseVersion ?? inspection.detectedVersion,
          sha256: digest,
          installedAt: DateTime.now(),
          source: 'github',
          fileName: assetName,
          manifestVersion: inspection.detectedVersion,
          fileSize: stat.size,
          fileModifiedMs: stat.modified.millisecondsSinceEpoch,
        ),
      );

      final legacyJar = File(
        p.join(jarFile.parent.path, 'innertubexstreamextractor.jar'),
      );
      try {
        if (await legacyJar.exists()) {
          await legacyJar.delete();
        }
      } catch (_) {}

      yield const EngineInstallProgress(
        'InnerTubeXStreamExtractor installation complete',
        bytesReceived: 1,
        totalBytes: 1,
      );
    } finally {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Validates and installs a user-provided local InnerTubeX JAR file.
  Future<EngineInstallMetadata> installFromLocalJar(File sourceFile) async {
    if (Platform.isIOS) {
      throw UnsupportedError('InnerTubeX is not supported on iOS.');
    }
    final inspection = await EngineFileUtils.inspectJarFile(sourceFile);
    if (!inspection.isValid) {
      throw FormatException(
        inspection.error ?? 'Selected file is not a valid JAR archive.',
      );
    }

    final jarFile = await getJarFile();
    await jarFile.parent.create(recursive: true);
    final tempFile = File('${jarFile.path}.manual.tmp');
    try {
      await sourceFile.copy(tempFile.path);
      final digest = await EngineFileUtils.computeFileSha256(tempFile);
      await EngineFileUtils.atomicReplaceFile(tempFile, jarFile);
      final stat = await jarFile.stat();

      final meta = EngineInstallMetadata(
        version: inspection.detectedVersion,
        sha256: digest,
        installedAt: DateTime.now(),
        source: 'manual',
        fileName: p.basename(sourceFile.path),
        manifestVersion: inspection.detectedVersion,
        fileSize: stat.size,
        fileModifiedMs: stat.modified.millisecondsSinceEpoch,
      );
      await EngineInstallMetadata.writeSidecar(jarFile, meta);
      return meta;
    } finally {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Checks GitHub Releases for a newer InnerTubeXStreamExtractor JAR.
  Future<EngineUpdateCheckResult> checkForUpdate({http.Client? client}) async {
    final now = DateTime.now();
    try {
      final jarFile = await getJarFile();
      final exists = await jarFile.exists();
      var sidecar = exists ? await EngineInstallMetadata.readSidecar(jarFile) : null;
      String? localSha256;
      FileStat? jarStat;
      if (exists) {
        jarStat = await jarFile.stat();
        localSha256 = await EngineFileUtils.computeFileSha256Cached(
          jarFile,
          sidecar,
        );
      }

      final release = await GitHubReleaseChecker.fetchLatestRelease(
        githubRepo,
        client: client,
      );
      final asset = release.findAsset(assetName);
      final latestVersion = release.tagName.isNotEmpty ? release.tagName : null;
      final expectedSha = asset?.sha256Digest;

      // Backfill version for pre-existing installs when SHA-256 matches latest release.
      if (exists &&
          localSha256 != null &&
          expectedSha != null &&
          localSha256 == expectedSha) {
        if (sidecar == null ||
            sidecar.version == null ||
            sidecar.sha256 != localSha256 ||
            sidecar.fileSize != jarStat?.size ||
            sidecar.fileModifiedMs != jarStat?.modified.millisecondsSinceEpoch) {
          final updated = (sidecar ?? const EngineInstallMetadata()).copyWith(
            version: latestVersion,
            sha256: localSha256,
            source: sidecar?.source ?? 'github',
            fileName: sidecar?.fileName ?? assetName,
            fileSize: jarStat?.size,
            fileModifiedMs: jarStat?.modified.millisecondsSinceEpoch,
          );
          await EngineInstallMetadata.writeSidecar(jarFile, updated);
          sidecar = updated;
        }
        return EngineUpdateCheckResult(
          installedVersion: sidecar.version ?? latestVersion,
          latestVersion: latestVersion,
          updateAvailable: false,
          downloadUrl: asset?.downloadUrl ?? defaultDownloadUrl,
          expectedSha256: expectedSha,
          releaseNotes: release.body.isEmpty ? null : release.body,
          checkedAt: now,
        );
      }

      final installedVersion = sidecar?.version ?? sidecar?.manifestVersion;
      final bool updateAvailable;
      if (!exists) {
        updateAvailable = true;
      } else if (expectedSha != null && localSha256 != null) {
        updateAvailable = localSha256 != expectedSha;
      } else if (installedVersion != null && latestVersion != null) {
        updateAvailable = !EngineFileUtils.isSameVersion(installedVersion, latestVersion);
      } else {
        updateAvailable = false;
      }

      return EngineUpdateCheckResult(
        installedVersion: installedVersion,
        latestVersion: latestVersion,
        updateAvailable: updateAvailable,
        downloadUrl: asset?.downloadUrl ?? defaultDownloadUrl,
        expectedSha256: expectedSha,
        releaseNotes: release.body.isEmpty ? null : release.body,
        checkedAt: now,
      );
    } catch (e) {
      return EngineUpdateCheckResult(
        updateAvailable: false,
        checkedAt: now,
        error: e.toString(),
      );
    }
  }

  /// Downloads a file and yields progress updates.
  Stream<EngineInstallProgress> _downloadWithProgress(
    String url,
    File destination,
  ) async* {
    final progressController = StreamController<(int, int?)>();

    try {
      await destination.parent.create(recursive: true);
      unawaited(_downloadService.download(
        url: url,
        destination: destination,
        onProgress: (received, total) {
          if (!progressController.isClosed) {
            progressController.add((received, total));
          }
        },
      ).then<void>(
        (_) {
          if (!progressController.isClosed) {
            return progressController.close();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!progressController.isClosed) {
            progressController.addError(error, stackTrace);
            return progressController.close();
          }
        },
      ));

      int? lastLoggedProgressPercent;
      yield const EngineInstallProgress('Downloading InnerTubeXStreamExtractor...');

      await for (final (received, total) in progressController.stream) {
        if (total != null && total > 0) {
          final int currentProgressPercent =
              ((received * 100) ~/ total).clamp(0, 100);
          if (currentProgressPercent != lastLoggedProgressPercent) {
            lastLoggedProgressPercent = currentProgressPercent;
            yield EngineInstallProgress(
              'Downloading InnerTubeXStreamExtractor...',
              bytesReceived: received,
              totalBytes: total,
            );
          }
        }
      }
    } finally {
      await progressController.close();
    }
  }

  /// Cleans up temporary resources.
  Future<void> cleanup() async {}
}

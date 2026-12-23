import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp_shared/wisp_shared.dart';

class YtDlpInstaller {
  static const String _nodeVersion = 'v24.18.0';
  static const String githubRepo = 'yt-dlp/yt-dlp';

  final DownloadService _downloadService = DownloadService();
  final ExtractService _extractService = ExtractService();

  final List<Directory> _workDirectories = [];

  Future<File> getYtDlpFile() async {
    final supportDirectory =
        resolveWispSupportDirectory(await getApplicationSupportDirectory());
    final ytDlpBinaryName = Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp';
    return File(p.join(supportDirectory.path, 'yt-dlp', ytDlpBinaryName));
  }

  Future<Directory> getNodeDirectory() async {
    final supportDirectory =
        resolveWispSupportDirectory(await getApplicationSupportDirectory());
    return Directory(p.join(supportDirectory.path, 'node'));
  }

  Future<File> getNodeExecutableFile() async {
    final nodeDir = await getNodeDirectory();
    return Platform.isWindows
        ? File(p.join(nodeDir.path, 'node.exe'))
        : File(p.join(nodeDir.path, 'bin', 'node'));
  }

  /// Install YT-DLP and Node.js for desktop platforms
  /// Yields progress updates as installation proceeds
  Stream<EngineInstallProgress> installYtDlpAndNode() async* {
    if (Platform.isIOS) {
      throw UnsupportedError('yt-dlp is not supported on iOS.');
    }

    try {
      yield* installYtDlpOnly();
      yield* installNodeOnly();
      yield const EngineInstallProgress(
        'Installation complete',
        bytesReceived: 1,
        totalBytes: 1,
      );
    } finally {
      await cleanup();
    }
  }

  /// Downloads/updates only the yt-dlp binary on desktop platforms.
  Stream<EngineInstallProgress> installYtDlpOnly({
    String? downloadUrl,
    String? releaseVersion,
  }) async* {
    if (Platform.isIOS) {
      throw UnsupportedError('yt-dlp is not supported on iOS.');
    }

    final platform = WispPlatformInfo.current();
    final ytDlpFile = await getYtDlpFile();
    await ytDlpFile.parent.create(recursive: true);
    final tempFile = File('${ytDlpFile.path}.tmp');
    final effectiveUrl = (downloadUrl != null && downloadUrl.isNotEmpty)
        ? downloadUrl
        : 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp${platform.ytDlpAssetSuffix}';

    try {
      yield const EngineInstallProgress('Downloading yt-dlp...');
      await for (final progress in _downloadWithProgress(
        url: effectiveUrl,
        destination: tempFile,
      )) {
        yield progress;
      }

      if (!Platform.isWindows) {
        final chmodRes = await Process.run('chmod', ['755', tempFile.path]);
        if (chmodRes.exitCode != 0) {
          throw ProcessException(
            'chmod',
            ['755', tempFile.path],
            chmodRes.stderr.toString().trim(),
            chmodRes.exitCode,
          );
        }
      }

      yield const EngineInstallProgress('Installing yt-dlp...');
      await EngineFileUtils.atomicReplaceFile(tempFile, ytDlpFile);

      String? installedVersion = releaseVersion;
      try {
        installedVersion = await probeYtDlpVersion(ytDlpFile.path) ?? releaseVersion;
      } catch (_) {}

      final digest = await EngineFileUtils.computeFileSha256(ytDlpFile);
      await EngineInstallMetadata.writeSidecar(
        ytDlpFile,
        EngineInstallMetadata(
          version: installedVersion,
          sha256: digest,
          installedAt: DateTime.now(),
          source: 'github',
          fileName: p.basename(ytDlpFile.path),
        ),
      );

      yield const EngineInstallProgress(
        'yt-dlp updated',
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

  /// Downloads and installs only the Node.js runtime on desktop platforms.
  Stream<EngineInstallProgress> installNodeOnly() async* {
    if (Platform.isIOS) {
      throw UnsupportedError('Node.js runtime is not supported on iOS.');
    }

    final platform = WispPlatformInfo.current();
    final nodeDirectory = await getNodeDirectory();

    try {
      yield const EngineInstallProgress('Downloading Node.js...');
      final extension = platform.archiveExtension;
      File? nodeArchive;
      await for (final progress in _downloadToTemporaryFileWithProgress(
        name: 'Node.js $_nodeVersion',
        url:
            'https://nodejs.org/dist/$_nodeVersion/'
            'node-$_nodeVersion-${platform.nodeOsSlug}-${platform.nodeArchSlug}.$extension',
        extension: extension,
      )) {
        if (progress is File) {
          nodeArchive = progress;
        } else {
          yield progress as EngineInstallProgress;
        }
      }

      yield const EngineInstallProgress('Extracting Node.js...');
      if (nodeArchive != null) {
        final extractedNodeDirectory = Directory(
          p.join(nodeArchive.parent.path, 'node'),
        );

        if (extension == 'zip') {
          await _extractService.extractZipArchive(
            archiveFile: nodeArchive,
            destinationDir: extractedNodeDirectory,
          );
        } else {
          await _extractService.extractTarGzArchive(
            archiveFile: nodeArchive,
            destinationDir: extractedNodeDirectory,
          );
        }

        yield const EngineInstallProgress('Installing Node.js...');
        final nodeHome = await _findDirectoryContaining(
          extractedNodeDirectory,
          Platform.isWindows ? 'node.exe' : 'bin/node',
        );
        await _replaceDirectory(nodeHome, nodeDirectory);

        if (!Platform.isWindows) {
          final nodeBinDir = Directory(p.join(nodeDirectory.path, 'bin'));
          if (await nodeBinDir.exists()) {
            await for (final entity in nodeBinDir.list(followLinks: false)) {
              if (entity is File) {
                await Process.run('chmod', ['755', entity.path]);
              }
            }
          }
        }
      }

      yield const EngineInstallProgress(
        'Node.js runtime installed',
        bytesReceived: 1,
        totalBytes: 1,
      );
    } finally {
      await cleanup();
    }
  }

  /// Installs a user-provided local yt-dlp binary and verifies it runs `--version`.
  Future<String?> installYtDlpFromLocalFile(File sourceFile) async {
    if (Platform.isIOS || Platform.isAndroid) {
      throw UnsupportedError('Manual yt-dlp install is only supported on desktop.');
    }
    if (!await sourceFile.exists()) {
      throw const FileSystemException('Selected yt-dlp file does not exist.');
    }
    final size = await sourceFile.length();
    if (size < 1024) {
      throw const FormatException('Selected file is too small to be a valid yt-dlp executable.');
    }

    final ytDlpFile = await getYtDlpFile();
    await ytDlpFile.parent.create(recursive: true);
    final tempFile = File('${ytDlpFile.path}.manual.tmp');
    final backupFile = File('${ytDlpFile.path}.bak');
    var hadExisting = false;

    try {
      await sourceFile.copy(tempFile.path);
      if (!Platform.isWindows) {
        final chmodRes = await Process.run('chmod', ['755', tempFile.path]);
        if (chmodRes.exitCode != 0) {
          throw ProcessException(
            'chmod',
            ['755', tempFile.path],
            chmodRes.stderr.toString().trim(),
            chmodRes.exitCode,
          );
        }
      }

      // Verify executable works before replacing the current install.
      final probedVersion = await probeYtDlpVersion(tempFile.path);
      if (probedVersion == null || probedVersion.isEmpty) {
        throw const FormatException(
          'Selected file could not be verified with "--version".',
        );
      }

      if (await ytDlpFile.exists()) {
        hadExisting = true;
        try {
          if (await backupFile.exists()) await backupFile.delete();
          await ytDlpFile.copy(backupFile.path);
        } catch (_) {
          hadExisting = false;
        }
      }

      await EngineFileUtils.atomicReplaceFile(tempFile, ytDlpFile);
      if (hadExisting && await backupFile.exists()) {
        try {
          await backupFile.delete();
        } catch (_) {}
      }

      final digest = await EngineFileUtils.computeFileSha256(ytDlpFile);
      await EngineInstallMetadata.writeSidecar(
        ytDlpFile,
        EngineInstallMetadata(
          version: probedVersion,
          sha256: digest,
          installedAt: DateTime.now(),
          source: 'manual',
          fileName: p.basename(sourceFile.path),
        ),
      );
      return probedVersion;
    } catch (_) {
      if (hadExisting && await backupFile.exists() && !await ytDlpFile.exists()) {
        try {
          await backupFile.rename(ytDlpFile.path);
        } catch (_) {}
      }
      rethrow;
    } finally {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Runs `<executable> --version` and returns the trimmed version string.
  static Future<String?> probeYtDlpVersion(String executable) async {
    try {
      final process = await Process.start(executable, const ['--version']);
      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      final exitCode = await process.exitCode.timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          process.kill();
          return -1;
        },
      );
      await stderrFuture;
      if (exitCode != 0) return null;
      final out = (await stdoutFuture).trim();
      if (out.isEmpty) return null;
      return out.split(RegExp(r'\r?\n')).first.trim();
    } catch (_) {
      return null;
    }
  }

  /// Checks GitHub Releases for a newer yt-dlp version.
  Future<EngineUpdateCheckResult> checkForUpdate({
    String? currentVersion,
    http.Client? client,
  }) async {
    final now = DateTime.now();
    try {
      final release = await GitHubReleaseChecker.fetchLatestRelease(
        githubRepo,
        client: client,
      );
      final latestVersion = release.tagName.isNotEmpty ? release.tagName : null;
      String? downloadUrl;
      String? expectedSha;
      if (!Platform.isAndroid && !Platform.isIOS) {
        final platform = WispPlatformInfo.current();
        final assetName = 'yt-dlp${platform.ytDlpAssetSuffix}';
        final asset = release.findAsset(assetName);
        downloadUrl = asset?.downloadUrl ??
            'https://github.com/yt-dlp/yt-dlp/releases/latest/download/$assetName';
        expectedSha = asset?.sha256Digest;
      }

      final updateAvailable = latestVersion != null &&
          (currentVersion == null ||
              currentVersion.isEmpty ||
              !EngineFileUtils.isSameVersion(currentVersion, latestVersion));

      return EngineUpdateCheckResult(
        installedVersion: currentVersion,
        latestVersion: latestVersion,
        updateAvailable: updateAvailable,
        downloadUrl: downloadUrl,
        expectedSha256: expectedSha,
        releaseNotes: release.body.isEmpty ? null : release.body,
        checkedAt: now,
      );
    } catch (e) {
      return EngineUpdateCheckResult(
        installedVersion: currentVersion,
        updateAvailable: false,
        checkedAt: now,
        error: e.toString(),
      );
    }
  }

  /// Download a file with progress reporting
  Stream<EngineInstallProgress> _downloadWithProgress({
    required String url,
    required File destination,
  }) async* {
    final progressController = StreamController<(int, int?)>();

    try {
      unawaited(
        _downloadService.download(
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
        ),
      );

      int? lastLoggedProgressPercent; // Reset progress logging for this download
      yield const EngineInstallProgress('Downloading...');

      await for (final (received, total) in progressController.stream) {
        if (total != null && total > 0) {
          int currentProgressPercent = ((received * 100) ~/ total).clamp(0, 100);
          // Only log each percent increment once to avoid flooding the logs with messages.
          if (currentProgressPercent != lastLoggedProgressPercent) {
            lastLoggedProgressPercent = currentProgressPercent;
            yield EngineInstallProgress(
              'Downloading...',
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

  /// Download to a temporary file with progress reporting
  Stream<dynamic> _downloadToTemporaryFileWithProgress({
    required String name,
    required String url,
    required String extension,
  }) async* {
    final directory = await Directory.systemTemp.createTemp('wisp_ytdlp_');
    _workDirectories.add(directory);
    final file = File(
      p.join(directory.path, '${name.replaceAll(' ', '_')}.$extension'),
    );

    final progressController = StreamController<(int, int?)>();

    try {
      unawaited(
        _downloadService.download(
          url: url,
          destination: file,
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
        ),
      );

      int? lastLoggedProgressPercent; // Reset progress logging for this download
      yield EngineInstallProgress('Downloading $name...');

      await for (final (received, total) in progressController.stream) {
        if (total != null && total > 0) {
          int currentProgressPercent = ((received * 100) ~/ total).clamp(0, 100);
          // Only log each percent increment once to avoid flooding the logs with messages.
          if (currentProgressPercent != lastLoggedProgressPercent) {
            lastLoggedProgressPercent = currentProgressPercent;
            yield EngineInstallProgress(
              'Downloading $name...',
              bytesReceived: received,
              totalBytes: total,
            );
          }
        }
      }

      yield file;
    } finally {
      await progressController.close();
    }
  }

  /// Find a directory containing a specific file
  Future<Directory> _findDirectoryContaining(
    Directory rootDir,
    String fileName,
  ) async {
    if (!await rootDir.exists()) {
      throw Exception('Directory does not exist: ${rootDir.path}');
    }

    // Check if the file is in root
    final fileInRoot = File(p.join(rootDir.path, fileName));
    if (await fileInRoot.exists()) {
      return rootDir;
    }

    // Check subdirectories
    await for (final entity in rootDir.list(recursive: true, followLinks: false)) {
      if (entity is Directory) {
        if (await File(p.join(entity.path, fileName)).exists()) {
          return entity;
        }
      }
    }

    throw Exception(
      'Could not find "$fileName" in directory tree: ${rootDir.path}',
    );
  }

  /// Replace a directory by moving it to the destination, removing the old one
  Future<void> _replaceDirectory(
    Directory source,
    Directory destination,
  ) async {
    if (await destination.exists()) {
      await destination.delete(recursive: true);
    }

    await destination.parent.create(recursive: true);

    try {
      await source.rename(destination.path);
    } catch (_) {
      // Fallback: copy then delete
      await _copyDirectory(source, destination);
      await source.delete(recursive: true);
    }
  }

  /// Recursively copy a directory
  Future<void> _copyDirectory(Directory source, Directory destination) async {
    if (!await destination.exists()) {
      await destination.create(recursive: true);
    }

    await for (final entity in source.list(recursive: true, followLinks: false)) {
      final relativePath = p.relative(entity.path, from: source.path);
      final newPath = p.join(destination.path, relativePath);

      if (entity is Directory) {
        await Directory(newPath).create(recursive: true);
      } else if (entity is Link) {
        await Link(newPath).create(await entity.target(), recursive: true);
      } else if (entity is File) {
        await File(entity.path).copy(newPath);
      }
    }
  }

  /// Cleanup temporary directories
  Future<void> cleanup() async {
    for (final directory in _workDirectories) {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
    _workDirectories.clear();
  }
}

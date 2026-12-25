import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:wisp_jvm/src/download_service.dart';
import 'package:wisp_jvm/src/extract_service.dart';
import 'package:wisp_jvm/src/platform_info.dart';
import 'package:wisp_jvm/src/wisp_support_directory.dart';
import 'package:wisp_shared/models/youtube_engine.dart';

class JvmRuntimeInfo {
  final bool installed;
  final String? version;
  final String? executablePath;
  final String? directoryPath;

  const JvmRuntimeInfo({
    required this.installed,
    this.version,
    this.executablePath,
    this.directoryPath,
  });
}

class JvmRuntimeManager {
  JvmRuntimeManager._internal() {
    _downloadService = JvmDownloadService();
    _extractService = JvmExtractService();
    _supportDirectory = WispSupportDirectory();
  }

  static final JvmRuntimeManager _instance = JvmRuntimeManager._internal();
  static JvmRuntimeManager get instance => _instance;

  late final JvmDownloadService _downloadService;
  late final JvmExtractService _extractService;
  late final WispSupportDirectory _supportDirectory;

  Completer<void>? _installLock;
  (String, int, int)? _cachedVersionKey;
  String? _cachedVersion;
  static final RegExp _versionQuoteRegex = RegExp(r'version\s+"([^"]+)"');
  static final RegExp _lineBreakRegex = RegExp(r'\r?\n');

  Future<Directory> getJavaDirectory() async {
    final supportDir = await _supportDirectory.get();
    return Directory(p.join(supportDir.path, 'java'));
  }

  Future<String> getJavaExecutablePath() async {
    if (Platform.isIOS) {
      throw UnsupportedError('JVM runtime is not supported on iOS.');
    }

    final javaDir = await getJavaDirectory();
    final platform = JvmPlatformInfo.current();

    // installJre() strips macOS Contents/Home when installing into javaDir,
    // so check bin/java directly first before falling back to relative path.
    final binName = Platform.isWindows ? 'java.exe' : 'java';
    final strippedDirect = File(p.join(javaDir.path, 'bin', binName));
    if (await strippedDirect.exists()) {
      return strippedDirect.path;
    }

    final direct = File(p.join(javaDir.path, platform.javaExecutableRelativePath));
    if (await direct.exists()) {
      return direct.path;
    }

    // In case of un-nested contents, search dynamically.
    await for (final entity in javaDir.list(recursive: true, followLinks: false)) {
      if (entity is File && p.basename(entity.path).toLowerCase() == binName) {
        return entity.path;
      }
    }

    throw StateError('Java executable not found in ${javaDir.path}');
  }

  Future<bool> isInstalled() async {
    try {
      final javaDir = await getJavaDirectory();
      if (!await javaDir.exists()) return false;
      final execPath = await getJavaExecutablePath();
      return await File(execPath).exists();
    } catch (_) {
      return false;
    }
  }

  Future<String?> getInstalledVersion() async {
    if (Platform.isIOS) return null;
    try {
      final execPath = await getJavaExecutablePath();
      final stat = await File(execPath).stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      final key = (execPath, stat.size, stat.modified.millisecondsSinceEpoch);
      if (_cachedVersionKey == key) return _cachedVersion;

      final process = await Process.start(execPath, const ['-version']);
      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      final exitCode = await process.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          process.kill();
          return -1;
        },
      );
      if (exitCode != 0) return null;
      final output = '${await stderrFuture}\n${await stdoutFuture}';
      final match = _versionQuoteRegex.firstMatch(output);
      String? version;
      if (match != null) {
        version = match.group(1)?.trim();
      } else {
        final fallback = output
            .split(_lineBreakRegex)
            .map((l) => l.trim())
            .firstWhere((l) => l.isNotEmpty, orElse: () => '');
        version = fallback.isEmpty ? null : fallback;
      }
      _cachedVersionKey = key;
      _cachedVersion = version;
      return version;
    } catch (_) {
      return null;
    }
  }

  Future<JvmRuntimeInfo> getRuntimeInfo() async {
    if (Platform.isIOS) {
      return const JvmRuntimeInfo(installed: false);
    }
    try {
      final javaDir = await getJavaDirectory();
      final installed = await isInstalled();
      if (!installed) {
        return JvmRuntimeInfo(
          installed: false,
          directoryPath: javaDir.path,
        );
      }
      final execPath = await getJavaExecutablePath();
      final version = await getInstalledVersion();
      return JvmRuntimeInfo(
        installed: true,
        version: version,
        executablePath: execPath,
        directoryPath: javaDir.path,
      );
    } catch (_) {
      return const JvmRuntimeInfo(installed: false);
    }
  }

  Stream<EngineInstallProgress> installJre({bool force = false}) async* {
    if (Platform.isIOS) {
      throw UnsupportedError('JVM runtime is not supported on iOS.');
    }

    if (!force && await isInstalled()) {
      yield const EngineInstallProgress('Java 21 runtime is already installed');
      return;
    }

    while (_installLock != null) {
      yield const EngineInstallProgress('Waiting for concurrent Java installation to finish...');
      await _installLock!.future;
      if (await isInstalled()) {
        yield const EngineInstallProgress('Java 21 runtime is ready');
        return;
      }
    }

    final lock = Completer<void>();
    _installLock = lock;

    final tempDirs = <Directory>[];

    try {
      final platform = JvmPlatformInfo.current();
      final javaDirectory = await getJavaDirectory();
      await javaDirectory.parent.create(recursive: true);

      final javaUrl = 'https://api.adoptium.net/v3/binary/latest/21/ga/'
          '${platform.javaOsSlug}/${platform.javaArchSlug}/jre/hotspot/normal/eclipse';

      yield EngineInstallProgress('Downloading Java 21 runtime from $javaUrl');

      final tempDir = await Directory.systemTemp.createTemp('wisp_java_');
      tempDirs.add(tempDir);

      final archiveFile = File(
        p.join(tempDir.path, 'java_21.${platform.javaArchiveExtension}'),
      );

      final progressController = StreamController<(int, int?)>();
      try {
        unawaited(_downloadService.download(
          url: javaUrl,
          destination: archiveFile,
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

        int? lastLoggedPercent;
        await for (final (received, total) in progressController.stream) {
          if (total != null && total > 0) {
            final percent = ((received * 100) ~/ total).clamp(0, 100);
            if (percent != lastLoggedPercent) {
              lastLoggedPercent = percent;
              yield EngineInstallProgress(
                'Downloading Java 21 runtime...',
                bytesReceived: received,
                totalBytes: total,
              );
            }
          }
        }
      } finally {
        if (!progressController.isClosed) {
          await progressController.close();
        }
      }

      yield const EngineInstallProgress('Installing Java 21 runtime...');

      final extractedDir = Directory(p.join(tempDir.path, 'extracted_java'));
      if (platform.javaArchiveExtension == 'zip') {
        await _extractService.extractZipArchive(
          archiveFile: archiveFile,
          destinationDir: extractedDir,
        );
      } else {
        await _extractService.extractTarGzArchive(
          archiveFile: archiveFile,
          destinationDir: extractedDir,
        );
      }

      final extractedJavaDir = await _findDirectoryContaining(
        extractedDir,
        platform.javaExecutableRelativePath,
      );

      final javaHome = Platform.isMacOS
          ? Directory(p.join(extractedJavaDir.path, 'Contents', 'Home'))
          : extractedJavaDir;

      await _replaceDirectory(javaHome, javaDirectory);

      if (!Platform.isWindows) {
        for (final rel in ['bin/java', 'lib/jspawnhelper']) {
          final bin = File(p.join(javaDirectory.path, rel));
          if (await bin.exists()) {
            await Process.run('chmod', ['755', bin.path]);
          }
        }
      }

      yield const EngineInstallProgress(
        'Java 21 runtime installed successfully',
        bytesReceived: 1,
        totalBytes: 1,
      );
    } finally {
      for (final dir in tempDirs) {
        if (await dir.exists()) {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        }
      }
      _installLock = null;
      lock.complete();
    }
  }

  Future<Directory> _findDirectoryContaining(
    Directory root,
    String relativePath,
  ) async {
    if (await File(p.join(root.path, relativePath)).exists()) {
      return root;
    }
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! Directory) continue;
      if (await File(p.join(entity.path, relativePath)).exists()) return entity;
    }
    throw StateError('Extracted archive did not contain $relativePath.');
  }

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
      await _copyDirectory(source, destination);
      await source.delete(recursive: true);
    }
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    if (!await destination.exists()) {
      await destination.create(recursive: true);
    }
    await for (final entity in source.list(recursive: true, followLinks: false)) {
      final relativePath = p.relative(entity.path, from: source.path);
      final targetPath = p.join(destination.path, relativePath);
      if (entity is Directory) {
        await Directory(targetPath).create(recursive: true);
      } else if (entity is Link) {
        await Link(targetPath).create(await entity.target(), recursive: true);
      } else if (entity is File) {
        await File(entity.path).copy(targetPath);
      }
    }
  }
}


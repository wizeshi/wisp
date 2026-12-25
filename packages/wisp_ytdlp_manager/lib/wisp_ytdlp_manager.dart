import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp_shared/wisp_shared.dart';
import 'package:wisp_ytdlp_manager/installer/ytdlp_installer.dart';

class YtDlpEngineInfo {
  final bool supported;
  final bool installed;
  final bool ytDlpExists;
  final bool nodeExists;
  final String? version;
  final String? nodeVersion;
  final String? libraryVersion;
  final String? jsRuntime;
  final String? executablePath;
  final String? nodePath;
  final int? fileSizeBytes;
  final String? source;
  final String? fileName;

  const YtDlpEngineInfo({
    required this.supported,
    required this.installed,
    this.ytDlpExists = false,
    this.nodeExists = false,
    this.version,
    this.nodeVersion,
    this.libraryVersion,
    this.jsRuntime,
    this.executablePath,
    this.nodePath,
    this.fileSizeBytes,
    this.source,
    this.fileName,
  });
}

class WispYtdlpManager implements YoutubeEngine {
  static final WispYtdlpManager _instance = WispYtdlpManager._internal();

  static const platform = MethodChannel('dev.wizeshi.wisp_ytdlp_manager');

  YoutubeEngineState _state = YoutubeEngineState.uninitialized;
  late final StreamController<YoutubeEngineState> _stateController;

  (String, int, int)? _cachedYtDlpVersionKey;
  String? _cachedYtDlpVersion;
  (String, int, int)? _cachedNodeVersionKey;
  String? _cachedNodeVersion;
  static final RegExp _lineBreakRegex = RegExp(r'\r?\n');

  Future<(String, int, int)?> _fileCacheKey(File file) async {
    try {
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      return (file.path, stat.size, stat.modified.millisecondsSinceEpoch);
    } catch (_) {
      return null;
    }
  }

  WispYtdlpManager._internal() {
    _stateController = StreamController<YoutubeEngineState>.broadcast();
  }

  factory WispYtdlpManager() {
    return _instance;
  }

  static WispYtdlpManager get instance => _instance;

  @override
  String get name => 'YT-DLP';

  @override
  YoutubeEngineState get state => _state;

  @override
  Stream<YoutubeEngineState> get stateChanges => _stateController.stream;

  void _setState(YoutubeEngineState newState) {
    _state = newState;
    if (!_stateController.isClosed) {
      _stateController.add(newState);
    }
  }

  Future<String?> getYtDlpVersion() async {
    if (Platform.isIOS) return null;
    if (Platform.isAndroid) {
      try {
        final info = await platform.invokeMethod<dynamic>('getEngineInfo');
        if (info is Map) {
          return info['version'] as String?;
        }
      } catch (_) {}
      return null;
    }
    try {
      final installer = YtDlpInstaller();
      final ytDlpFile = await installer.getYtDlpFile();
      final key = await _fileCacheKey(ytDlpFile);
      if (key == null) return null;
      if (_cachedYtDlpVersionKey == key) return _cachedYtDlpVersion;
      final version = await YtDlpInstaller.probeYtDlpVersion(ytDlpFile.path);
      _cachedYtDlpVersionKey = key;
      _cachedYtDlpVersion = version;
      return version;
    } catch (_) {
      return null;
    }
  }

  Future<String?> getNodeVersion() async {
    if (Platform.isIOS || Platform.isAndroid) return null;
    try {
      final installer = YtDlpInstaller();
      final nodeExec = await installer.getNodeExecutableFile();
      final key = await _fileCacheKey(nodeExec);
      if (key == null) return null;
      if (_cachedNodeVersionKey == key) return _cachedNodeVersion;
      final process = await Process.start(nodeExec.path, const ['--version']);
      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      final exitCode = await process.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          process.kill();
          return -1;
        },
      );
      await stderrFuture;
      if (exitCode != 0) return null;
      final out = (await stdoutFuture).trim();
      final version = out.isEmpty ? null : out.split(_lineBreakRegex).first.trim();
      _cachedNodeVersionKey = key;
      _cachedNodeVersion = version;
      return version;
    } catch (_) {
      return null;
    }
  }

  Future<YtDlpEngineInfo> getEngineInfo() async {
    if (Platform.isIOS) {
      return const YtDlpEngineInfo(supported: false, installed: false);
    }
    if (Platform.isAndroid) {
      String? version;
      String? libraryVersion;
      String? jsRuntime;
      try {
        final info = await platform.invokeMethod<dynamic>('getEngineInfo');
        if (info is Map) {
          version = info['version'] as String?;
          libraryVersion = info['libraryVersion'] as String?;
          jsRuntime = info['jsRuntime'] as String?;
        }
      } catch (_) {}
      return YtDlpEngineInfo(
        supported: true,
        installed: true,
        ytDlpExists: true,
        nodeExists: jsRuntime == 'node',
        version: version,
        libraryVersion: libraryVersion,
        jsRuntime: jsRuntime,
        source: 'managed',
      );
    }

    final installer = YtDlpInstaller();
    final ytDlpFile = await installer.getYtDlpFile();
    final nodeExec = await installer.getNodeExecutableFile();
    final ytDlpExists = await ytDlpFile.exists();
    final nodeExists = await nodeExec.exists();
    int? sizeBytes;
    EngineInstallMetadata? meta;
    String? version;
    String? nodeVersion;
    final versionFuture = ytDlpExists
        ? () async {
            final key = await _fileCacheKey(ytDlpFile);
            if (key != null) {
              sizeBytes = key.$2;
              if (_cachedYtDlpVersionKey == key) {
                return _cachedYtDlpVersion;
              }
            }
            final probed = await YtDlpInstaller.probeYtDlpVersion(ytDlpFile.path);
            if (key != null) {
              _cachedYtDlpVersionKey = key;
              _cachedYtDlpVersion = probed;
            }
            return probed;
          }()
        : Future<String?>.value(null);
    final metaFuture = ytDlpExists
        ? EngineInstallMetadata.readSidecar(ytDlpFile)
        : Future<EngineInstallMetadata?>.value(null);
    final nodeVersionFuture = nodeExists
        ? getNodeVersion()
        : Future<String?>.value(null);
    final results = await Future.wait<Object?>([
      versionFuture,
      metaFuture,
      nodeVersionFuture,
    ]);
    meta = results[1] as EngineInstallMetadata?;
    version = (results[0] as String?) ?? meta?.version;
    nodeVersion = results[2] as String?;
    return YtDlpEngineInfo(
      supported: true,
      installed: ytDlpExists && nodeExists,
      ytDlpExists: ytDlpExists,
      nodeExists: nodeExists,
      version: version,
      nodeVersion: nodeVersion,
      executablePath: ytDlpFile.path,
      nodePath: nodeExec.path,
      fileSizeBytes: sizeBytes,
      source: meta?.source,
      fileName: meta?.fileName,
    );
  }

  Future<EngineUpdateCheckResult> checkForUpdate({
    String? currentVersion,
    http.Client? client,
  }) async {
    final resolvedVersion = currentVersion ?? await getYtDlpVersion();
    return YtDlpInstaller().checkForUpdate(
      currentVersion: resolvedVersion,
      client: client,
    );
  }

  Stream<EngineInstallProgress> updateYtDlpDesktop({
    String? downloadUrl,
    String? releaseVersion,
    bool ensureNode = true,
  }) async* {
    if (Platform.isIOS || Platform.isAndroid) {
      throw UnsupportedError('Desktop yt-dlp update is only supported on desktop.');
    }
    _setState(YoutubeEngineState.updating);
    final installer = YtDlpInstaller();
    try {
      yield* installer.installYtDlpOnly(
        downloadUrl: downloadUrl,
        releaseVersion: releaseVersion,
      );
      if (ensureNode) {
        final nodeExec = await installer.getNodeExecutableFile();
        if (!await nodeExec.exists()) {
          _setState(YoutubeEngineState.installing);
          yield* installer.installNodeOnly();
        }
      }
      _setState(YoutubeEngineState.ready);
    } catch (_) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    } finally {
      await installer.cleanup();
    }
  }

  Stream<EngineInstallProgress> reinstallNodeDesktop() async* {
    if (Platform.isIOS || Platform.isAndroid) {
      throw UnsupportedError('Node.js reinstall is only supported on desktop.');
    }
    _setState(YoutubeEngineState.installing);
    final installer = YtDlpInstaller();
    try {
      yield* installer.installNodeOnly();
      _setState(
        await _isYtdlpInstalled()
            ? YoutubeEngineState.ready
            : YoutubeEngineState.unavailable,
      );
    } catch (_) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    } finally {
      await installer.cleanup();
    }
  }

  Future<String?> installManualBinary(File sourceFile) async {
    if (Platform.isIOS || Platform.isAndroid) {
      throw UnsupportedError('Manual yt-dlp install is only supported on desktop.');
    }
    _setState(YoutubeEngineState.updating);
    try {
      final version = await YtDlpInstaller().installYtDlpFromLocalFile(sourceFile);
      _setState(
        await _isYtdlpInstalled()
            ? YoutubeEngineState.ready
            : YoutubeEngineState.degraded,
      );
      return version;
    } catch (_) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  @override
  Stream<EngineInstallProgress> ensureReady({Object? additionalData}) async* {
    try {
      _setState(YoutubeEngineState.checking);

      // YT-DLP is not supported on iOS
      if (Platform.isIOS) {
        _setState(YoutubeEngineState.unavailable);
        return;
      }

      // On Android, binaries and dependent libraries are bundled in the plugin
      if (Platform.isAndroid) {
        _setState(YoutubeEngineState.ready);
        return;
      }

      // On desktop, check if already installed
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        if (await _isYtdlpInstalled()) {
          _setState(YoutubeEngineState.ready);
          return;
        }

        _setState(YoutubeEngineState.installing);

        final installer = YtDlpInstaller();
        try {
          await for (final progress in installer.installYtDlpAndNode()) {
            yield progress;
          }
          _setState(YoutubeEngineState.ready);
        } finally {
          await installer.cleanup();
        }
        return;
      }

      _setState(YoutubeEngineState.unavailable);
    } catch (e) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  @override
  Future<String> getStreamUrl(String videoId, {Duration? timeout}) async {
    if (Platform.isAndroid) {
      return _getStreamUrlAndroid(videoId, timeout: timeout);
    } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return _getStreamUrlDesktop(videoId, timeout: timeout);
    } else if (Platform.isIOS) {
      throw UnimplementedError('YT-DLP is not available on iOS');
    }

    throw UnimplementedError('Unsupported platform');
  }

  Future<String> _getStreamUrlAndroid(
    String videoId, {
    Duration? timeout,
  }) async {
    try {
      final effectiveTimeout = timeout ?? const Duration(seconds: 30);
      final url = await platform
          .invokeMethod<String>(
            'getStreamUrlYTDLPAndroid',
            {'videoId': videoId},
          )
          .timeout(effectiveTimeout);

      if (url == null || url.isEmpty) {
        throw Exception('No stream URL returned from YT-DLP');
      }

      return url;
    } on PlatformException catch (e) {
      throw Exception('YT-DLP error: ${e.message}');
    }
  }

  Future<String> _getStreamUrlDesktop(
    String videoId, {
    Duration? timeout,
  }) async {
    try {
      final effectiveTimeout = timeout ?? const Duration(seconds: 30);
      final supportDirectory =
          resolveWispSupportDirectory(await getApplicationSupportDirectory());
      final ytdlpPath = p.join(
        supportDirectory.path,
        'yt-dlp',
        _getYtDlpExecutable(),
      );
      final executable = await File(ytdlpPath).exists()
          ? ytdlpPath
          : _getYtDlpExecutable();

      final nodeDir = p.join(supportDirectory.path, 'node');
      final nodeBinDir = Platform.isWindows ? nodeDir : p.join(nodeDir, 'bin');

      final pathEnv = Platform.environment['PATH'] ?? '';
      final pathSeparator = Platform.isWindows ? ';' : ':';
      final updatedPath =
          '$nodeBinDir$pathSeparator$nodeDir$pathSeparator$pathEnv';

      final process = await Process.start(
        executable,
        [
          '-f',
          'bestaudio[ext=m4a]/bestaudio',
          '--get-url',
          '--no-playlist',
          '--js-runtimes',
          'node',
          'https://www.youtube.com/watch?v=$videoId',
        ],
        environment: {...Platform.environment, 'PATH': updatedPath},
      );

      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();

      final exitCode = await process.exitCode.timeout(
        effectiveTimeout,
        onTimeout: () {
          process.kill();
          throw TimeoutException('YT-DLP timed out', effectiveTimeout);
        },
      );
      final stdoutText = await stdoutFuture;
      final stderrText = await stderrFuture;

      if (exitCode != 0) {
        throw Exception('YT-DLP failed: $stderrText');
      }

      final url = stdoutText.trim();
      if (url.isEmpty) {
        throw Exception('No stream URL returned from YT-DLP');
      }

      return url;
    } catch (e) {
      throw Exception('YT-DLP error: $e');
    }
  }

  String _getYtDlpExecutable() {
    if (Platform.isWindows) {
      return 'yt-dlp.exe';
    }
    return 'yt-dlp';
  }

  /// Update yt-dlp to the latest version on Android and return structured status.
  Future<Map<String, dynamic>> updateYtDlpAndroid() async {
    if (!Platform.isAndroid) {
      throw UnimplementedError(
        'YT-DLP update via plugin is only available on Android',
      );
    }

    try {
      final res = await platform.invokeMethod<dynamic>('updateYtDlp');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
      return {'updated': res == true, 'status': res == true ? 'DONE' : 'UNKNOWN'};
    } on PlatformException catch (e) {
      throw Exception('YT-DLP update failed: ${e.message}');
    }
  }

  /// Update yt-dlp to the latest version on Android
  Future<void> updateYtDlp() async {
    await updateYtDlpAndroid();
  }

  Future<bool> _isYtdlpInstalled() async {
    if (Platform.isAndroid) {
      return true;
    }

    bool ytdlpExecExists = false;
    bool nodeJsExists = false;

    try {
      final supportDirectory =
          resolveWispSupportDirectory(await getApplicationSupportDirectory());
      final ytdlpFile = File(
        p.join(supportDirectory.path, 'yt-dlp', _getYtDlpExecutable()),
      );
      ytdlpExecExists = await ytdlpFile.exists();
    } catch (e) {
      return false;
    }

    try {
      final supportDirectory =
          resolveWispSupportDirectory(await getApplicationSupportDirectory());
      final nodeExecutable = Platform.isWindows
          ? File(p.join(supportDirectory.path, 'node', 'node.exe'))
          : File(p.join(supportDirectory.path, 'node', 'bin', 'node'));
      nodeJsExists = await nodeExecutable.exists();
    } catch (e) {
      return false;
    }

    return ytdlpExecExists && nodeJsExists;
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
  }
}

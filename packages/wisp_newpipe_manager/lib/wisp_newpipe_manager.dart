import "dart:async";
import "dart:io";
import "package:flutter/services.dart";
import "package:path/path.dart" as p;
import "package:wisp_jvm/wisp_jvm.dart";
import "package:wisp_newpipe_manager/installer/newpipe_installer.dart";
import "package:wisp_newpipe_manager/services/newpipe_daemon_manager.dart";

class NewPipeEngineInfo {
  final bool supported;
  final bool installed;
  final bool bundled;
  final bool jarExists;
  final bool jvmInstalled;
  final bool isRunning;
  final String? jarPath;
  final int? jarSizeBytes;
  final String? version;
  final String? source;
  final String? fileName;

  const NewPipeEngineInfo({
    required this.supported,
    required this.installed,
    this.bundled = false,
    this.jarExists = false,
    this.jvmInstalled = false,
    this.isRunning = false,
    this.jarPath,
    this.jarSizeBytes,
    this.version,
    this.source,
    this.fileName,
  });
}

class NewPipeManager implements YoutubeEngine {
  static final NewPipeManager _instance = NewPipeManager._internal();

  static const MethodChannel _androidChannel = MethodChannel(
    'dev.wizeshi.wisp/newpipe_android',
  );

  late final WispSupportDirectory _supportDirectory;

  YoutubeEngineState _state = YoutubeEngineState.uninitialized;
  late final StreamController<YoutubeEngineState> _stateController;

  NewPipeManager._internal() {
    _supportDirectory = WispSupportDirectory();
    _stateController = StreamController<YoutubeEngineState>.broadcast();
  }

  factory NewPipeManager() {
    return _instance;
  }

  static NewPipeManager get instance => _instance;

  @override
  String get name => "NewPipe";

  @override
  YoutubeEngineState get state => _state;

  @override
  Stream<YoutubeEngineState> get stateChanges => _stateController.stream;

  Future<NewPipeEngineInfo> getEngineInfo() async {
    if (Platform.isIOS) {
      return const NewPipeEngineInfo(supported: false, installed: false);
    }
    if (Platform.isAndroid) {
      String? version;
      try {
        final info = await _androidChannel.invokeMapMethod<String, dynamic>(
          'getEngineInfo',
        );
        version = info?['version'] as String?;
      } catch (_) {}
      return NewPipeEngineInfo(
        supported: true,
        installed: true,
        bundled: true,
        isRunning: true,
        version: version,
        source: 'bundled',
      );
    }

    final supportDirectory = await _supportDirectory.get();
    final jarFile = File(
      p.join(supportDirectory.path, 'newpipe', NewPipeInstaller.assetName),
    );
    final jarExists = await jarFile.exists();
    final jvmInstalled = await JvmRuntimeManager.instance.isInstalled();
    int? sizeBytes;
    EngineInstallMetadata? meta;
    String? manifestVersion;
    if (jarExists) {
      try {
        sizeBytes = await jarFile.length();
      } catch (_) {}
      meta = await EngineInstallMetadata.readSidecar(jarFile);
      if (meta?.version == null) {
        final inspection = await EngineFileUtils.inspectJarFile(jarFile);
        manifestVersion = inspection.detectedVersion;
      }
    }
    return NewPipeEngineInfo(
      supported: true,
      installed: jarExists && jvmInstalled,
      bundled: false,
      jarExists: jarExists,
      jvmInstalled: jvmInstalled,
      isRunning: NewPipeDaemonManager.instance.isRunning,
      jarPath: jarFile.path,
      jarSizeBytes: sizeBytes,
      version: meta?.version ?? meta?.manifestVersion ?? manifestVersion,
      source: meta?.source,
      fileName: meta?.fileName,
    );
  }

  Stream<EngineInstallProgress> updateOrReinstall({
    bool ensureJvm = true,
    String? downloadUrl,
    String? releaseVersion,
    String? expectedSha256,
  }) async* {
    if (Platform.isIOS) {
      throw UnsupportedError('NewPipe is not available on iOS.');
    }
    if (Platform.isAndroid) {
      _setState(YoutubeEngineState.ready);
      return;
    }

    try {
      _setState(YoutubeEngineState.updating);
      yield const EngineInstallProgress('Stopping NewPipe daemon...');
      await NewPipeDaemonManager.instance.shutdown();
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      if (ensureJvm && !await JvmRuntimeManager.instance.isInstalled()) {
        _setState(YoutubeEngineState.installing);
        yield* JvmRuntimeManager.instance.installJre();
        _setState(YoutubeEngineState.updating);
      }

      final installer = NewPipeInstaller();
      try {
        yield* installer.installJarOnly(
          downloadUrl: downloadUrl,
          releaseVersion: releaseVersion,
          expectedSha256: expectedSha256,
        );
      } finally {
        await installer.cleanup();
      }
      _setState(YoutubeEngineState.ready);
    } catch (e) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  Future<EngineInstallMetadata> installManualJar(File jarFile) async {
    if (Platform.isIOS || Platform.isAndroid) {
      throw UnsupportedError('Manual JAR install is only supported on desktop.');
    }
    _setState(YoutubeEngineState.updating);
    try {
      await NewPipeDaemonManager.instance.shutdown();
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final meta = await NewPipeInstaller().installFromLocalJar(jarFile);
      _setState(YoutubeEngineState.ready);
      return meta;
    } catch (e) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  Future<void> restartDaemon() async {
    if (Platform.isIOS || Platform.isAndroid) return;
    await NewPipeDaemonManager.instance.shutdown();
    _setState(YoutubeEngineState.ready);
  }

  @override
  Stream<EngineInstallProgress> ensureReady({Object? additionalData}) async* {

    try {
      _setState(YoutubeEngineState.checking);

      // NewPipe is not avaliable on iOS
      if (Platform.isIOS) {
        _setState(YoutubeEngineState.unavailable);
        return;
      }

      // It is available on Android through the bundled native NewPipeExtractor plugin.
      if (Platform.isAndroid) {
        _setState(YoutubeEngineState.ready);
        return;
      }

      // Check if already installed
      if (await _isNewPipeInstalled()) {
        _setState(YoutubeEngineState.ready);
        return;
      }

      _setState(YoutubeEngineState.installing);

      final installer = NewPipeInstaller();
      try {
        await for (final progress in installer.installNewPipeExtractor()) {
          yield progress;
        }
        _setState(YoutubeEngineState.ready);
      } finally {
        await installer.cleanup();
      }
    } catch (e) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  @override
  Future<String> getStreamUrl(String videoId, {Duration? timeout}) async {
    if (Platform.isAndroid) {
      final future = _androidChannel.invokeMethod<String>(
        'getStreamUrl',
        {'videoId': videoId},
      );
      final url = timeout != null ? await future.timeout(timeout) : await future;
      if (url == null || url.isEmpty) {
        throw StateError(
          'NewPipeExtractor returned an empty audio stream URL for $videoId',
        );
      }
      return url;
    } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return _getStreamUrlDesktop(videoId, timeout: timeout);
    } else if (Platform.isIOS) {
      throw UnimplementedError('NewPipe is not available on iOS');
    }
    throw UnimplementedError('Unsupported platform');
  }

  /// Gets stream URL on desktop by spawning a NewPipe daemon.
  Future<String> _getStreamUrlDesktop(String videoId, {Duration? timeout}) async {
    final daemon = NewPipeDaemonManager.instance;
    return daemon.getStreamUrl(videoId, timeout: timeout ?? const Duration(seconds: 20));
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await NewPipeDaemonManager.instance.shutdown();
  }

  /// Checks if NewPipe is already installed.
  Future<bool> _isNewPipeInstalled() async {
    bool newPipeDaemonExists = false;
    bool jdkExists = false;

    try {
      final supportDirectory = await _supportDirectory.get();
      final newPipeFile = File(
        p.join(supportDirectory.path, 'newpipe', 'newpipestreamextractor.jar'),
      );
      newPipeDaemonExists = await newPipeFile.exists();
    } catch (e) {
      return false;
    }

    try {
      jdkExists = await JvmRuntimeManager.instance.isInstalled();
    } catch (e) {
      return false;
    }

    return newPipeDaemonExists && jdkExists;
  }

  /// Updates the internal state and broadcasts the change.
  void _setState(YoutubeEngineState newState) {
    _state = newState;
    _stateController.add(newState);
  }
}

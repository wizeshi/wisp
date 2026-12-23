import 'dart:async';
import 'dart:io';

import 'package:wisp_jvm/wisp_jvm.dart';
import 'package:wisp_innertubex_manager/src/innertubex_backend.dart';
import 'package:wisp_innertubex_manager/src/installer/innertubex_installer.dart';

class InnerTubeXEngineInfo {
  final bool supported;
  final bool installed;
  final bool bundled;
  final bool jarExists;
  final bool jvmInstalled;
  final bool isRunning;
  final int? localPort;
  final String? jarPath;
  final int? jarSizeBytes;
  final String? version;
  final String? metrolistVersion;
  final String? source;
  final String? fileName;

  const InnerTubeXEngineInfo({
    required this.supported,
    required this.installed,
    this.bundled = false,
    this.jarExists = false,
    this.jvmInstalled = false,
    this.isRunning = false,
    this.localPort,
    this.jarPath,
    this.jarSizeBytes,
    this.version,
    this.metrolistVersion,
    this.source,
    this.fileName,
  });
}

class WispInnerTubeXEngine implements YoutubeEngine {
  static final WispInnerTubeXEngine _instance = WispInnerTubeXEngine._internal();
  WispInnerTubeXEngine._internal() {
    _stateController = StreamController<YoutubeEngineState>.broadcast();
  }
  factory WispInnerTubeXEngine() => _instance;
  static WispInnerTubeXEngine get instance => _instance;

  final InnerTubeXBackend _backend = InnerTubeXBackend.instance;
  YoutubeEngineState _state = YoutubeEngineState.uninitialized;
  late final StreamController<YoutubeEngineState> _stateController;

  @override
  String get name => 'InnerTubeX';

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

  Future<InnerTubeXEngineInfo> getEngineInfo() async {
    if (Platform.isIOS) {
      return const InnerTubeXEngineInfo(supported: false, installed: false);
    }
    if (Platform.isAndroid) {
      String? metrolistVersion;
      try {
        final info = await _backend.getAndroidEngineInfo();
        metrolistVersion = info['metrolistVersion'] as String?;
      } catch (_) {}
      return InnerTubeXEngineInfo(
        supported: true,
        installed: true,
        bundled: true,
        isRunning: true,
        version: metrolistVersion,
        metrolistVersion: metrolistVersion,
        source: 'bundled',
      );
    }

    final jarFile = await _backend.resolveJarFile();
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
    return InnerTubeXEngineInfo(
      supported: true,
      installed: jarExists && jvmInstalled,
      bundled: false,
      jarExists: jarExists,
      jvmInstalled: jvmInstalled,
      isRunning: _backend.isRunning,
      localPort: _backend.localPort,
      jarPath: jarFile.path,
      jarSizeBytes: sizeBytes,
      version: meta?.version ?? meta?.manifestVersion ?? manifestVersion,
      metrolistVersion: manifestVersion,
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
      throw UnsupportedError('InnerTubeX is not supported on iOS.');
    }
    if (Platform.isAndroid) {
      _setState(YoutubeEngineState.ready);
      return;
    }

    try {
      _setState(YoutubeEngineState.updating);
      yield const EngineInstallProgress('Stopping InnerTubeX daemon...');
      await _backend.shutdown();
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      if (ensureJvm && !await JvmRuntimeManager.instance.isInstalled()) {
        _setState(YoutubeEngineState.installing);
        yield* JvmRuntimeManager.instance.installJre();
        _setState(YoutubeEngineState.updating);
      }

      yield* InnerTubeXInstaller().installJarOnly(
        downloadUrl: downloadUrl,
        releaseVersion: releaseVersion,
        expectedSha256: expectedSha256,
      );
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
      await _backend.shutdown();
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final meta = await InnerTubeXInstaller().installFromLocalJar(jarFile);
      _setState(YoutubeEngineState.ready);
      return meta;
    } catch (e) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  Future<void> restartDaemon() async {
    if (Platform.isIOS || Platform.isAndroid) return;
    await _backend.shutdown();
    await _backend.ensureStarted();
    _setState(YoutubeEngineState.ready);
  }

  @override
  Stream<EngineInstallProgress> ensureReady({Object? additionalData}) async* {
    try {
      _setState(YoutubeEngineState.checking);

      if (Platform.isIOS) {
        _setState(YoutubeEngineState.unavailable);
        return;
      }

      if (Platform.isAndroid) {
        _setState(YoutubeEngineState.ready);
        return;
      }

      // 1. Ensure shared JVM is installed
      if (!await JvmRuntimeManager.instance.isInstalled()) {
        _setState(YoutubeEngineState.installing);
        yield* JvmRuntimeManager.instance.installJre();
      }

      // 2. Ensure InnerTubeX jar is available
      final jarFile = await _backend.resolveJarFile();
      if (!await jarFile.exists()) {
        _setState(YoutubeEngineState.installing);
        yield* InnerTubeXInstaller().installJarOnly();
      }

      // 3. Ensure daemon starts
      await _backend.ensureStarted();
      _setState(YoutubeEngineState.ready);
    } catch (e) {
      _setState(YoutubeEngineState.unavailable);
      rethrow;
    }
  }

  @override
  Future<String> getStreamUrl(String videoId, {Duration? timeout}) async {
    if (Platform.isIOS) {
      throw UnsupportedError('InnerTubeX is not supported on iOS.');
    }
    final future = _backend.resolveStream(videoId);
    final res = timeout != null ? await future.timeout(timeout) : await future;
    final url = res['url'] as String?;
    if (url == null || url.isEmpty) {
      throw EngineExceptionImpl('InnerTubeX returned empty stream URL for $videoId');
    }
    return url;
  }

  Future<Map<String, dynamic>> getStreamDetails(
    String videoId, {
    String? quality,
    String? client,
    bool? allowProgressive,
    bool? allowSabr,
  }) async {
    if (Platform.isIOS) {
      throw UnsupportedError('InnerTubeX is not supported on iOS.');
    }
    return _backend.resolveStream(
      videoId,
      quality: quality,
      client: client,
      allowProgressive: allowProgressive,
      allowSabr: allowSabr,
    );
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _backend.shutdown();
  }
}

class EngineExceptionImpl extends EngineException {
  const EngineExceptionImpl(super.message);
}

// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/l10n/app_localizations.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp_innertubex_manager/wisp_innertubex_manager.dart';
import 'package:wisp_jvm/wisp_jvm.dart';
import 'package:wisp_newpipe_manager/installer/newpipe_installer.dart';
import 'package:wisp_newpipe_manager/services/newpipe_daemon_manager.dart';
import 'package:wisp_newpipe_manager/wisp_newpipe_manager.dart';
import 'package:wisp_ytdlp_manager/installer/ytdlp_installer.dart';
import 'package:wisp_ytdlp_manager/wisp_ytdlp_manager.dart';

enum YouTubeEngineHealthStatus {
  unknown,
  ready,
  running,
  installedIdle,
  missing,
  missingRuntime,
  checking,
  installing,
  updating,
  error,
  unsupported,
}

class SharedRuntimeSnapshot {
  final String id;
  final String name;
  final String usedBy;
  final bool installed;
  final String? version;
  final String? path;
  final bool isBusy;
  final EngineInstallProgress? progress;
  final String? lastError;

  const SharedRuntimeSnapshot({
    required this.id,
    required this.name,
    required this.usedBy,
    this.installed = false,
    this.version,
    this.path,
    this.isBusy = false,
    this.progress,
    this.lastError,
  });

  SharedRuntimeSnapshot copyWith({
    bool? installed,
    String? version,
    String? path,
    bool? isBusy,
    EngineInstallProgress? progress,
    bool clearProgress = false,
    String? lastError,
    bool clearError = false,
  }) {
    return SharedRuntimeSnapshot(
      id: id,
      name: name,
      usedBy: usedBy,
      installed: installed ?? this.installed,
      version: version ?? this.version,
      path: path ?? this.path,
      isBusy: isBusy ?? this.isBusy,
      progress: clearProgress ? null : (progress ?? this.progress),
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class YouTubeEngineSnapshot {
  final YouTubeEngine engine;
  final String displayName;
  final String subtitle;
  final bool isSupportedOnPlatform;
  final String? unsupportedReason;
  final YouTubeEngineHealthStatus status;
  final String? installedVersion;
  final String? secondaryDetail;
  final String? installPath;
  final int? fileSizeBytes;
  final String? source;
  final String? fileName;
  final bool canCheckUpdates;
  final bool canUpdate;
  final bool canInstallOrRepair;
  final bool canManualInstall;
  final bool canRestartDaemon;
  final EngineUpdateCheckResult? updateResult;
  final EngineInstallProgress? progress;
  final String? busyAction;
  final String? lastError;
  final String? lastTestResult;
  final bool lastTestSucceeded;
  final DateTime? lastCheckedAt;

  const YouTubeEngineSnapshot({
    required this.engine,
    required this.displayName,
    required this.subtitle,
    required this.isSupportedOnPlatform,
    this.unsupportedReason,
    this.status = YouTubeEngineHealthStatus.unknown,
    this.installedVersion,
    this.secondaryDetail,
    this.installPath,
    this.fileSizeBytes,
    this.source,
    this.fileName,
    this.canCheckUpdates = false,
    this.canUpdate = false,
    this.canInstallOrRepair = false,
    this.canManualInstall = false,
    this.canRestartDaemon = false,
    this.updateResult,
    this.progress,
    this.busyAction,
    this.lastError,
    this.lastTestResult,
    this.lastTestSucceeded = false,
    this.lastCheckedAt,
  });

  bool get isBusy => busyAction != null;
  bool get hasUpdate => updateResult?.updateAvailable == true;

  YouTubeEngineSnapshot copyWith({
    YouTubeEngineHealthStatus? status,
    String? installedVersion,
    String? secondaryDetail,
    String? installPath,
    int? fileSizeBytes,
    String? source,
    String? fileName,
    bool? canCheckUpdates,
    bool? canUpdate,
    bool? canInstallOrRepair,
    bool? canManualInstall,
    bool? canRestartDaemon,
    EngineUpdateCheckResult? updateResult,
    bool clearUpdateResult = false,
    EngineInstallProgress? progress,
    bool clearProgress = false,
    String? busyAction,
    bool clearBusyAction = false,
    String? lastError,
    bool clearError = false,
    String? lastTestResult,
    bool? lastTestSucceeded,
    bool clearTestResult = false,
    DateTime? lastCheckedAt,
  }) {
    return YouTubeEngineSnapshot(
      engine: engine,
      displayName: displayName,
      subtitle: subtitle,
      isSupportedOnPlatform: isSupportedOnPlatform,
      unsupportedReason: unsupportedReason,
      status: status ?? this.status,
      installedVersion: installedVersion ?? this.installedVersion,
      secondaryDetail: secondaryDetail ?? this.secondaryDetail,
      installPath: installPath ?? this.installPath,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      source: source ?? this.source,
      fileName: fileName ?? this.fileName,
      canCheckUpdates: canCheckUpdates ?? this.canCheckUpdates,
      canUpdate: canUpdate ?? this.canUpdate,
      canInstallOrRepair: canInstallOrRepair ?? this.canInstallOrRepair,
      canManualInstall: canManualInstall ?? this.canManualInstall,
      canRestartDaemon: canRestartDaemon ?? this.canRestartDaemon,
      updateResult:
          clearUpdateResult ? null : (updateResult ?? this.updateResult),
      progress: clearProgress ? null : (progress ?? this.progress),
      busyAction: clearBusyAction ? null : (busyAction ?? this.busyAction),
      lastError: clearError ? null : (lastError ?? this.lastError),
      lastTestResult:
          clearTestResult ? null : (lastTestResult ?? this.lastTestResult),
      lastTestSucceeded: lastTestSucceeded ?? this.lastTestSucceeded,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    );
  }
}

/// Coordinates inspection, update checking, installation, manual replacement,
/// daemon restart, and health testing for all YouTube playback engines.
class YouTubeEnginesService extends ChangeNotifier {
  YouTubeEnginesService._();

  static final YouTubeEnginesService instance = YouTubeEnginesService._();

  static const String youtubeExplodeVersion = '3.1.0';
  static const Duration _updateCheckCacheDuration = Duration(minutes: 10);

  final Map<YouTubeEngine, YouTubeEngineSnapshot> _snapshots = {
    for (final engine in YouTubeEngine.values) engine: _initialSnapshot(engine),
  };

  SharedRuntimeSnapshot _javaRuntime = const SharedRuntimeSnapshot(
    id: 'java',
    name: 'Java 21 Runtime (Temurin JRE)',
    usedBy: 'Used by InnerTubeX & NewPipeExtractor',
  );

  SharedRuntimeSnapshot _nodeRuntime = const SharedRuntimeSnapshot(
    id: 'node',
    name: 'Node.js Runtime',
    usedBy: 'Used by YT-DLP',
  );

  bool _isRefreshing = false;
  bool _isCheckingAllUpdates = false;
  final Set<YouTubeEngine> _busyEngines = {};
  bool _jvmBusy = false;
  bool _nodeBusy = false;
  bool _hasLoaded = false;

  bool get isRefreshing => _isRefreshing;
  bool get isCheckingAllUpdates => _isCheckingAllUpdates;
  bool get hasLoaded => _hasLoaded;
  bool get isJvmBusy => _jvmBusy;
  bool get isNodeBusy => _nodeBusy;

  AppLocalizations get _l10n => lookupAppLocalizations(
    AppLocaleService.instance.current.uiLocale,
  );

  SharedRuntimeSnapshot get javaRuntime => SharedRuntimeSnapshot(
    id: _javaRuntime.id,
    name: _l10n.ytRuntimeJavaTitle,
    usedBy: _l10n.ytRuntimeJavaUsedBy,
    installed: _javaRuntime.installed,
    path: _javaRuntime.path,
    version: _javaRuntime.version,
    isBusy: _javaRuntime.isBusy,
    progress: _javaRuntime.progress,
    lastError: _javaRuntime.lastError,
  );
  SharedRuntimeSnapshot get nodeRuntime => SharedRuntimeSnapshot(
    id: _nodeRuntime.id,
    name: _l10n.ytRuntimeNodeTitle,
    usedBy: _l10n.ytRuntimeNodeUsedBy,
    installed: _nodeRuntime.installed,
    path: _nodeRuntime.path,
    version: _nodeRuntime.version,
    isBusy: _nodeRuntime.isBusy,
    progress: _nodeRuntime.progress,
    lastError: _nodeRuntime.lastError,
  );

  YouTubeEngineSnapshot snapshotFor(YouTubeEngine engine) =>
      _snapshots[engine] ?? _initialSnapshot(engine);

  List<YouTubeEngineSnapshot> get allSnapshots =>
      YouTubeEngine.values.map(snapshotFor).toList(growable: false);

  int get updatesAvailableCount => _snapshots.values
      .where((s) => s.isSupportedOnPlatform && s.hasUpdate)
      .length;

  int get missingEnabledEnginesCount => _snapshots.values
      .where(
        (s) =>
            s.isSupportedOnPlatform &&
            (s.status == YouTubeEngineHealthStatus.missing ||
                s.status == YouTubeEngineHealthStatus.missingRuntime),
      )
      .length;

  String buildSummaryLabel(PreferencesProvider prefs) {
    final l10n = _l10n;
    final ordered = YouTubeCartridge.resolveEngineOrder(
      prefs.youtubeEngineOrder,
      prefs.disabledYouTubeEngines,
    ).where(YouTubeCartridge.isEngineSupportedOnCurrentPlatform).toList();

    final primary = ordered.isNotEmpty
        ? snapshotFor(ordered.first).displayName
        : l10n.ytEngineSummaryNone;
    final updates = updatesAvailableCount;
    final missing = ordered.where((e) {
      final st = snapshotFor(e).status;
      return st == YouTubeEngineHealthStatus.missing ||
          st == YouTubeEngineHealthStatus.missingRuntime;
    }).length;

    if (updates > 0) {
      return l10n.ytEngineSummaryUpdates(primary, updates);
    }
    if (missing > 0) {
      return l10n.ytEngineSummaryMissing(primary, missing);
    }
    return l10n.ytEngineSummaryActive(primary, ordered.length);
  }

  @visibleForTesting
  void setSnapshotForTesting(YouTubeEngineSnapshot snapshot) {
    _snapshots[snapshot.engine] = snapshot;
    _hasLoaded = true;
    notifyListeners();
  }

  @visibleForTesting
  void setRuntimesForTesting({
    SharedRuntimeSnapshot? java,
    SharedRuntimeSnapshot? node,
  }) {
    if (java != null) _javaRuntime = java;
    if (node != null) _nodeRuntime = node;
    notifyListeners();
  }

  static YouTubeEngineSnapshot _initialSnapshot(YouTubeEngine engine) {
    final supported = YouTubeCartridge.isEngineSupportedOnCurrentPlatform(engine);
    final isDesktop = isDesktopPlatform;
    final l10n = lookupAppLocalizations(
      AppLocaleService.instance.current.uiLocale,
    );
    return switch (engine) {
      YouTubeEngine.InnerTubeX => YouTubeEngineSnapshot(
          engine: engine,
          displayName: 'InnerTubeX (Metrolist)',
          subtitle: isDesktop
              ? l10n.ytEngineInnerTubeXDesktopSubtitle
              : l10n.ytEngineInnerTubeXMobileSubtitle,
          isSupportedOnPlatform: supported,
          unsupportedReason: supported ? null : l10n.ytEngineNotSupportedIos,
          status: supported
              ? YouTubeEngineHealthStatus.unknown
              : YouTubeEngineHealthStatus.unsupported,
          canCheckUpdates: supported && isDesktop,
          canUpdate: supported && isDesktop,
          canInstallOrRepair: supported && isDesktop,
          canManualInstall: supported && isDesktop,
          canRestartDaemon: supported && isDesktop,
        ),
      YouTubeEngine.NewPipeExtractor => YouTubeEngineSnapshot(
          engine: engine,
          displayName: 'NewPipeExtractor',
          subtitle: isDesktop
              ? l10n.ytEngineNewPipeDesktopSubtitle
              : l10n.ytEngineNewPipeMobileSubtitle,
          isSupportedOnPlatform: supported,
          unsupportedReason: supported ? null : l10n.ytEngineNotSupportedIos,
          status: supported
              ? YouTubeEngineHealthStatus.unknown
              : YouTubeEngineHealthStatus.unsupported,
          canCheckUpdates: supported && isDesktop,
          canUpdate: supported && isDesktop,
          canInstallOrRepair: supported && isDesktop,
          canManualInstall: supported && isDesktop,
          canRestartDaemon: supported && isDesktop,
        ),
      YouTubeEngine.YT_DLP => YouTubeEngineSnapshot(
          engine: engine,
          displayName: 'YT-DLP',
          subtitle: isDesktop
              ? l10n.ytEngineYtDlpDesktopSubtitle
              : l10n.ytEngineYtDlpMobileSubtitle,
          isSupportedOnPlatform: supported,
          unsupportedReason: supported ? null : l10n.ytEngineNotSupportedIos,
          status: supported
              ? YouTubeEngineHealthStatus.unknown
              : YouTubeEngineHealthStatus.unsupported,
          canCheckUpdates: supported && !Platform.isIOS,
          canUpdate: supported && !Platform.isIOS,
          canInstallOrRepair: supported && isDesktop,
          canManualInstall: supported && isDesktop,
          canRestartDaemon: false,
        ),
      YouTubeEngine.YouTubeKit => YouTubeEngineSnapshot(
          engine: engine,
          displayName: 'YouTubeKit',
          subtitle: l10n.ytEngineSwiftSubtitle,
          isSupportedOnPlatform: supported,
          unsupportedReason: supported ? null : l10n.ytEngineAppleOnly,
          status: supported
              ? YouTubeEngineHealthStatus.ready
              : YouTubeEngineHealthStatus.unsupported,
          installedVersion: supported ? '0.4.12+' : null,
          source: supported ? 'bundled' : null,
        ),
      YouTubeEngine.YoutubeExplode => YouTubeEngineSnapshot(
          engine: engine,
          displayName: 'YoutubeExplode',
          subtitle: lookupAppLocalizations(
            AppLocaleService.instance.current.uiLocale,
          ).ytEngineDartSubtitle,
          isSupportedOnPlatform: true,
          status: YouTubeEngineHealthStatus.ready,
          installedVersion: youtubeExplodeVersion,
          source: 'bundled',
        ),
    };
  }

  Future<void> refreshAll() async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    notifyListeners();

    try {
      await Future.wait([
        _refreshInnerTubeX(),
        _refreshNewPipe(),
        _refreshYtDlp(),
        _refreshYouTubeKit(),
        _refreshYoutubeExplode(),
        if (isDesktopPlatform) _refreshRuntimes(),
      ]);
      _hasLoaded = true;
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  Future<void> _refreshRuntimes() async {
    if (!isDesktopPlatform) return;
    try {
      final jvmInfo = await JvmRuntimeManager.instance.getRuntimeInfo();
      _javaRuntime = _javaRuntime.copyWith(
        installed: jvmInfo.installed,
        version: jvmInfo.version,
        path: jvmInfo.executablePath ?? jvmInfo.directoryPath,
        clearError: true,
      );
    } catch (e) {
      _javaRuntime = _javaRuntime.copyWith(lastError: e.toString());
    }

    try {
      final installer = YtDlpInstaller();
      final nodeExec = await installer.getNodeExecutableFile();
      final exists = await nodeExec.exists();
      final version = exists ? await WispYtdlpManager.instance.getNodeVersion() : null;
      _nodeRuntime = _nodeRuntime.copyWith(
        installed: exists,
        version: version,
        path: nodeExec.path,
        clearError: true,
      );
    } catch (e) {
      _nodeRuntime = _nodeRuntime.copyWith(lastError: e.toString());
    }
  }

  Future<void> _refreshInnerTubeX() async {
    const engine = YouTubeEngine.InnerTubeX;
    final current = snapshotFor(engine);
    if (!current.isSupportedOnPlatform) return;
    try {
      final info = await WispInnerTubeXEngine.instance.getEngineInfo();
      final status = info.bundled
          ? YouTubeEngineHealthStatus.ready
          : !info.jarExists
              ? YouTubeEngineHealthStatus.missing
              : !info.jvmInstalled
                  ? YouTubeEngineHealthStatus.missingRuntime
                  : info.isRunning
                      ? YouTubeEngineHealthStatus.running
                      : YouTubeEngineHealthStatus.installedIdle;
      final details = <String>[
        if (info.bundled && info.metrolistVersion != null)
          'Metrolist ${info.metrolistVersion}',
        if (!info.bundled && info.metrolistVersion != null)
          'Metrolist ${info.metrolistVersion}',
        if (info.isRunning && info.localPort != null)
          'Port ${info.localPort}',
        if (!info.bundled && !info.jvmInstalled) _l10n.ytRuntimeJavaMissing,
        if (!info.bundled && info.jvmInstalled) 'Java 21',
      ];
      _snapshots[engine] = current.copyWith(
        status: status,
        installedVersion: info.version,
        secondaryDetail: details.isEmpty ? null : details.join(' • '),
        installPath: info.jarPath,
        fileSizeBytes: info.jarSizeBytes,
        source: info.source,
        fileName: info.fileName,
        clearError: true,
      );
    } catch (e) {
      _snapshots[engine] = current.copyWith(
        status: YouTubeEngineHealthStatus.error,
        lastError: e.toString(),
      );
    }
  }

  Future<void> _refreshNewPipe() async {
    const engine = YouTubeEngine.NewPipeExtractor;
    final current = snapshotFor(engine);
    if (!current.isSupportedOnPlatform) return;
    try {
      final info = await NewPipeManager.instance.getEngineInfo();
      final status = info.bundled
          ? YouTubeEngineHealthStatus.ready
          : !info.jarExists
              ? YouTubeEngineHealthStatus.missing
              : !info.jvmInstalled
                  ? YouTubeEngineHealthStatus.missingRuntime
                  : info.isRunning
                      ? YouTubeEngineHealthStatus.running
                      : YouTubeEngineHealthStatus.installedIdle;
      final details = <String>[
        if (info.bundled && info.version != null)
          'NewPipeExtractor ${info.version}',
        if (!info.bundled && !info.jvmInstalled) _l10n.ytRuntimeJavaMissing,
        if (!info.bundled && info.jvmInstalled) 'Java 21',
      ];
      _snapshots[engine] = current.copyWith(
        status: status,
        installedVersion: info.version,
        secondaryDetail: details.isEmpty ? null : details.join(' • '),
        installPath: info.jarPath,
        fileSizeBytes: info.jarSizeBytes,
        source: info.source,
        fileName: info.fileName,
        clearError: true,
      );
    } catch (e) {
      _snapshots[engine] = current.copyWith(
        status: YouTubeEngineHealthStatus.error,
        lastError: e.toString(),
      );
    }
  }

  Future<void> _refreshYtDlp() async {
    const engine = YouTubeEngine.YT_DLP;
    final current = snapshotFor(engine);
    if (!current.isSupportedOnPlatform) return;
    try {
      final info = await WispYtdlpManager.instance.getEngineInfo();
      final YouTubeEngineHealthStatus status;
      if (Platform.isAndroid) {
        status = YouTubeEngineHealthStatus.ready;
      } else if (!info.ytDlpExists) {
        status = YouTubeEngineHealthStatus.missing;
      } else if (!info.nodeExists) {
        status = YouTubeEngineHealthStatus.missingRuntime;
      } else {
        status = YouTubeEngineHealthStatus.ready;
      }

      final details = <String>[
        if (info.libraryVersion != null)
          'youtubedl-android ${info.libraryVersion}',
        if (Platform.isAndroid && info.jsRuntime != null)
          'JS: ${info.jsRuntime}',
        if (isDesktopPlatform && info.nodeExists)
          info.nodeVersion != null ? 'Node ${info.nodeVersion}' : _l10n.ytRuntimeNodeReady,
        if (isDesktopPlatform && !info.nodeExists) _l10n.ytRuntimeNodeMissing,
      ];
      _snapshots[engine] = current.copyWith(
        status: status,
        installedVersion: info.version,
        secondaryDetail: details.isEmpty ? null : details.join(' • '),
        installPath: info.executablePath,
        fileSizeBytes: info.fileSizeBytes,
        source: info.source,
        fileName: info.fileName,
        clearError: true,
      );
    } catch (e) {
      _snapshots[engine] = current.copyWith(
        status: YouTubeEngineHealthStatus.error,
        lastError: e.toString(),
      );
    }
  }

  Future<void> _refreshYouTubeKit() async {
    const engine = YouTubeEngine.YouTubeKit;
    final current = snapshotFor(engine);
    if (!current.isSupportedOnPlatform) return;
    final info = await YouTubeCartridge.getYouTubeKitInfo();
    final version = (info?['version'] as String?) ?? '0.4.12+';
    _snapshots[engine] = current.copyWith(
      status: YouTubeEngineHealthStatus.ready,
      installedVersion: version,
      secondaryDetail: _l10n.ytEngineSwiftBundled,
      source: 'bundled',
      clearError: true,
    );
  }

  Future<void> _refreshYoutubeExplode() async {
    const engine = YouTubeEngine.YoutubeExplode;
    final current = snapshotFor(engine);
    _snapshots[engine] = current.copyWith(
      status: YouTubeEngineHealthStatus.ready,
      installedVersion: youtubeExplodeVersion,
      secondaryDetail: _l10n.ytEngineDartBundled,
      source: 'bundled',
      clearError: true,
    );
  }

  Future<void> checkForUpdate(
    YouTubeEngine engine, {
    bool force = false,
  }) async {
    final current = snapshotFor(engine);
    if (!current.canCheckUpdates || _busyEngines.contains(engine)) return;
    if (!force && current.lastCheckedAt != null) {
      final elapsed = DateTime.now().difference(current.lastCheckedAt!);
      if (elapsed < _updateCheckCacheDuration && current.updateResult != null) {
        return;
      }
    }

    _busyEngines.add(engine);
    _snapshots[engine] = current.copyWith(
      busyAction: 'checking',
      clearError: true,
    );
    notifyListeners();

    try {
      EngineUpdateCheckResult result;
      switch (engine) {
        case YouTubeEngine.InnerTubeX:
          result = await InnerTubeXInstaller().checkForUpdate();
          await _refreshInnerTubeX();
          break;
        case YouTubeEngine.NewPipeExtractor:
          result = await NewPipeInstaller().checkForUpdate();
          await _refreshNewPipe();
          break;
        case YouTubeEngine.YT_DLP:
          result = await WispYtdlpManager.instance.checkForUpdate(
            currentVersion: snapshotFor(engine).installedVersion,
          );
          break;
        default:
          return;
      }

      _snapshots[engine] = snapshotFor(engine).copyWith(
        updateResult: result,
        lastCheckedAt: result.checkedAt,
        clearBusyAction: true,
        lastError: result.error,
        clearError: !result.hasError,
      );
    } catch (e) {
      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        lastError: e.toString(),
      );
    } finally {
      _busyEngines.remove(engine);
      notifyListeners();
    }
  }

  Future<void> checkAllForUpdates({bool force = true}) async {
    if (_isCheckingAllUpdates) return;
    _isCheckingAllUpdates = true;
    notifyListeners();
    try {
      final targets = YouTubeEngine.values
          .where((e) => snapshotFor(e).canCheckUpdates)
          .toList();
      await Future.wait(targets.map((e) => checkForUpdate(e, force: force)));
    } finally {
      _isCheckingAllUpdates = false;
      notifyListeners();
    }
  }

  Future<void> installOrUpdateEngine(
    YouTubeEngine engine, {
    YouTubeMetadataCartridge? youtubeMetadata,
  }) async {
    final current = snapshotFor(engine);
    if (!current.isSupportedOnPlatform || _busyEngines.contains(engine)) return;
    if ((engine == YouTubeEngine.InnerTubeX ||
            engine == YouTubeEngine.NewPipeExtractor) &&
        _jvmBusy) {
      throw StateError('Java 21 runtime is currently being modified.');
    }
    if (engine == YouTubeEngine.YT_DLP && _nodeBusy) {
      throw StateError('Node.js runtime is currently being modified.');
    }

    _busyEngines.add(engine);
    final isInstall = current.status == YouTubeEngineHealthStatus.missing ||
        current.status == YouTubeEngineHealthStatus.missingRuntime;
    _snapshots[engine] = current.copyWith(
      status: isInstall
          ? YouTubeEngineHealthStatus.installing
          : YouTubeEngineHealthStatus.updating,
      busyAction: isInstall ? 'installing' : 'updating',
      progress: EngineInstallProgress(_l10n.ytEngineProgressPreparing),
      clearError: true,
    );
    notifyListeners();

    try {
      final update = current.updateResult;
      switch (engine) {
        case YouTubeEngine.InnerTubeX:
          await for (final progress in WispInnerTubeXEngine.instance
              .updateOrReinstall(
                downloadUrl: update?.downloadUrl,
                releaseVersion: update?.latestVersion,
                expectedSha256: update?.expectedSha256,
              )) {
            _snapshots[engine] =
                snapshotFor(engine).copyWith(progress: progress);
            notifyListeners();
          }
          await _refreshInnerTubeX();
          await _refreshRuntimes();
          await _restoreYouTubeSessionIfNeeded(youtubeMetadata);
          break;
        case YouTubeEngine.NewPipeExtractor:
          await for (final progress in NewPipeManager.instance
              .updateOrReinstall(
                downloadUrl: update?.downloadUrl,
                releaseVersion: update?.latestVersion,
                expectedSha256: update?.expectedSha256,
              )) {
            _snapshots[engine] =
                snapshotFor(engine).copyWith(progress: progress);
            notifyListeners();
          }
          await _refreshNewPipe();
          await _refreshRuntimes();
          break;
        case YouTubeEngine.YT_DLP:
          if (Platform.isAndroid) {
            _snapshots[engine] = snapshotFor(engine).copyWith(
              progress: EngineInstallProgress(_l10n.ytEngineProgressUpdatingYtDlp),
            );
            notifyListeners();
            await WispYtdlpManager.instance.updateYtDlpAndroid();
          } else {
            await for (final progress in WispYtdlpManager.instance
                .updateYtDlpDesktop(
                  downloadUrl: update?.downloadUrl,
                  releaseVersion: update?.latestVersion,
                )) {
              _snapshots[engine] =
                  snapshotFor(engine).copyWith(progress: progress);
              notifyListeners();
            }
            await _refreshRuntimes();
          }
          await _refreshYtDlp();
          break;
        default:
          return;
      }

      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        clearProgress: true,
        clearUpdateResult: true,
        clearError: true,
      );
    } catch (e) {
      _snapshots[engine] = snapshotFor(engine).copyWith(
        status: YouTubeEngineHealthStatus.error,
        clearBusyAction: true,
        clearProgress: true,
        lastError: e.toString(),
      );
      rethrow;
    } finally {
      _busyEngines.remove(engine);
      notifyListeners();
    }
  }

  Future<void> manualInstallEngine(
    YouTubeEngine engine,
    File localFile, {
    YouTubeMetadataCartridge? youtubeMetadata,
  }) async {
    final current = snapshotFor(engine);
    if (!current.canManualInstall || _busyEngines.contains(engine)) return;

    _busyEngines.add(engine);
    _snapshots[engine] = current.copyWith(
      status: YouTubeEngineHealthStatus.updating,
      busyAction: 'manual',
      progress: EngineInstallProgress(_l10n.ytEngineProgressValidating),
      clearError: true,
    );
    notifyListeners();

    try {
      switch (engine) {
        case YouTubeEngine.InnerTubeX:
          await WispInnerTubeXEngine.instance.installManualJar(localFile);
          await _refreshInnerTubeX();
          await _restoreYouTubeSessionIfNeeded(youtubeMetadata);
          break;
        case YouTubeEngine.NewPipeExtractor:
          await NewPipeManager.instance.installManualJar(localFile);
          await _refreshNewPipe();
          break;
        case YouTubeEngine.YT_DLP:
          await WispYtdlpManager.instance.installManualBinary(localFile);
          await _refreshYtDlp();
          break;
        default:
          return;
      }

      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        clearProgress: true,
        clearUpdateResult: true,
        clearError: true,
      );
    } catch (e) {
      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        clearProgress: true,
        lastError: e.toString(),
      );
      rethrow;
    } finally {
      _busyEngines.remove(engine);
      notifyListeners();
    }
  }

  Future<void> restartDaemon(
    YouTubeEngine engine, {
    YouTubeMetadataCartridge? youtubeMetadata,
  }) async {
    if (!isDesktopPlatform || _busyEngines.contains(engine)) return;

    _busyEngines.add(engine);
    _snapshots[engine] = snapshotFor(engine).copyWith(
      busyAction: 'restarting',
      clearError: true,
    );
    notifyListeners();

    try {
      if (engine == YouTubeEngine.InnerTubeX) {
        await WispInnerTubeXEngine.instance.restartDaemon();
        await _refreshInnerTubeX();
        await _restoreYouTubeSessionIfNeeded(youtubeMetadata);
      } else if (engine == YouTubeEngine.NewPipeExtractor) {
        await NewPipeManager.instance.restartDaemon();
        await _refreshNewPipe();
      }
      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        clearError: true,
      );
    } catch (e) {
      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        lastError: e.toString(),
      );
      rethrow;
    } finally {
      _busyEngines.remove(engine);
      notifyListeners();
    }
  }

  Future<void> testEngine(YouTubeEngine engine) async {
    if (_busyEngines.contains(engine)) return;
    _busyEngines.add(engine);
    _snapshots[engine] = snapshotFor(engine).copyWith(
      busyAction: 'testing',
      clearTestResult: true,
      clearError: true,
    );
    notifyListeners();

    final cartridge = YouTubeCartridge(useStoredPreferences: false);
    try {
      final latency = await cartridge.testEngine(engine);
      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        lastTestResult: _l10n.ytEngineTestOk(latency.inMilliseconds),
        lastTestSucceeded: true,
      );
      if (engine == YouTubeEngine.InnerTubeX) await _refreshInnerTubeX();
      if (engine == YouTubeEngine.NewPipeExtractor) await _refreshNewPipe();
    } catch (e) {
      _snapshots[engine] = snapshotFor(engine).copyWith(
        clearBusyAction: true,
        lastTestResult: _l10n.ytEngineTestFailed('$e'),
        lastTestSucceeded: false,
      );
    } finally {
      cartridge.dispose();
      _busyEngines.remove(engine);
      notifyListeners();
    }
  }

  Future<void> installOrRepairJava({
    YouTubeMetadataCartridge? youtubeMetadata,
  }) async {
    if (!isDesktopPlatform || _jvmBusy) return;
    if (_busyEngines.contains(YouTubeEngine.InnerTubeX) ||
        _busyEngines.contains(YouTubeEngine.NewPipeExtractor)) {
      throw StateError('Wait for InnerTubeX/NewPipe operations to finish first.');
    }

    _jvmBusy = true;
    _javaRuntime = _javaRuntime.copyWith(
      isBusy: true,
      progress: EngineInstallProgress(_l10n.ytEngineProgressStoppingJvm),
      clearError: true,
    );
    notifyListeners();

    try {
      await Future.wait([
        InnerTubeXBackend.instance.shutdown(),
        NewPipeDaemonManager.instance.shutdown(),
      ]);
      if (Platform.isWindows) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      await for (final progress in JvmRuntimeManager.instance.installJre(force: true)) {
        _javaRuntime = _javaRuntime.copyWith(progress: progress);
        notifyListeners();
      }

      await _refreshRuntimes();
      await _refreshInnerTubeX();
      await _refreshNewPipe();
      await _restoreYouTubeSessionIfNeeded(youtubeMetadata);

      _javaRuntime = _javaRuntime.copyWith(
        isBusy: false,
        clearProgress: true,
        clearError: true,
      );
    } catch (e) {
      _javaRuntime = _javaRuntime.copyWith(
        isBusy: false,
        clearProgress: true,
        lastError: e.toString(),
      );
      rethrow;
    } finally {
      _jvmBusy = false;
      notifyListeners();
    }
  }

  Future<void> installOrRepairNode() async {
    if (!isDesktopPlatform || _nodeBusy) return;
    if (_busyEngines.contains(YouTubeEngine.YT_DLP)) {
      throw StateError('Wait for YT-DLP operation to finish first.');
    }

    _nodeBusy = true;
    _nodeRuntime = _nodeRuntime.copyWith(
      isBusy: true,
      progress: EngineInstallProgress(_l10n.ytEngineProgressDownloadingNode),
      clearError: true,
    );
    notifyListeners();

    try {
      await for (final progress in WispYtdlpManager.instance.reinstallNodeDesktop()) {
        _nodeRuntime = _nodeRuntime.copyWith(progress: progress);
        notifyListeners();
      }
      await _refreshRuntimes();
      await _refreshYtDlp();
      _nodeRuntime = _nodeRuntime.copyWith(
        isBusy: false,
        clearProgress: true,
        clearError: true,
      );
    } catch (e) {
      _nodeRuntime = _nodeRuntime.copyWith(
        isBusy: false,
        clearProgress: true,
        lastError: e.toString(),
      );
      rethrow;
    } finally {
      _nodeBusy = false;
      notifyListeners();
    }
  }

  Future<void> _restoreYouTubeSessionIfNeeded(
    YouTubeMetadataCartridge? youtubeMetadata,
  ) async {
    if (!isDesktopPlatform ||
        youtubeMetadata == null ||
        !youtubeMetadata.isAuthenticated) {
      return;
    }
    try {
      await youtubeMetadata.restoreSession();
    } catch (_) {}
  }
}

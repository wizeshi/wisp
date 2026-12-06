import 'package:flutter/foundation.dart';
import 'package:wisp_installer/installation/install_orchestrator.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_log_entry.dart';
import 'package:wisp_installer/installation/models/install_status.dart';
import 'package:wisp_installer/installation/models/install_task.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/utils/logger.dart';

class InstallController extends ChangeNotifier {
  InstallStatus status = InstallStatus.idle;
  int currentTaskIndex = 0;
  List<InstallTaskItem> tasks = [];
  bool isUninstallFlow = false;
  bool showDetailedProgress = false;
  final List<InstallLogEntry> logs = [];
  String? errorMessage;
  String? installedAppPath;
  List<String> installedCartridgeNames = [];
  List<String> skippedTaskLabels = [];
  InstallOptions? activeOptions;
  ExistingInstallation? _uninstallTarget;
  int? _lastLoggedProgressPercent;

  String get currentTaskLabel {
    if (tasks.isEmpty || currentTaskIndex >= tasks.length) {
      return isUninstallFlow
          ? 'Preparing uninstallation...'
          : 'Preparing installation...';
    }
    return tasks[currentTaskIndex].label;
  }

  double get overallProgress {
    if (tasks.isEmpty) return 0.0;
    var totalWeight = 0.0;
    var completedWeight = 0.0;

    for (final task in tasks) {
      final w = task.weight.toDouble();
      totalWeight += w;
      switch (task.state) {
        case TaskExecutionState.completed:
        case TaskExecutionState.skipped:
          completedWeight += w;
        case TaskExecutionState.running:
          completedWeight += w * task.progress.clamp(0.0, 1.0);
        case TaskExecutionState.pending:
        case TaskExecutionState.failed:
          break;
      }
    }

    if (totalWeight <= 0) return 0.0;
    return (completedWeight / totalWeight).clamp(0.0, 1.0);
  }

  int get currentStepNumber => tasks.isEmpty ? 0 : currentTaskIndex + 1;
  int get totalSteps => tasks.length;

  bool get canSkipFailedTask {
    if (status != InstallStatus.failed) return false;
    if (currentTaskIndex < 0 || currentTaskIndex >= tasks.length) return false;
    return tasks[currentTaskIndex].isOptional;
  }

  String get formattedLogsText =>
      logs.map((entry) => entry.formattedLine).join('\n');

  List<String> get installedComponentSummary {
    if (isUninstallFlow) return const [];
    final completedIds = tasks
        .where((t) => t.state == TaskExecutionState.completed)
        .map((t) => t.id)
        .toSet();

    final items = <String>[
      if (completedIds.contains(InstallTaskId.installCore)) 'wisp',
      if (completedIds.contains(InstallTaskId.installEdgeWebView2))
        'Edge WebView2',
      if (completedIds.contains(InstallTaskId.downloadJavaRuntime))
        'Java 21 Runtime (JVM)',
      if (completedIds.contains(InstallTaskId.downloadNewPipe))
        'NewPipeExtractor',
      if (completedIds.contains(InstallTaskId.downloadInnerTubeX)) 'InnerTubeX',
      if (completedIds.contains(InstallTaskId.downloadYtDlp)) 'yt-dlp + Node.js',
      ...installedCartridgeNames.map((p) => 'Cartridge: $p'),
    ];
    return items;
  }

  void toggleDetailedProgress() {
    showDetailedProgress = !showDetailedProgress;
    notifyListeners();
  }

  void log(String category, String message) {
    logs.add(InstallLogEntry(category: category, message: message));
    logger.i('[$category] $message');
    notifyListeners();
  }

  void logError(String category, String message) {
    logs.add(
      InstallLogEntry(category: category, message: message, isError: true),
    );
    logger.e('[$category] $message');
    notifyListeners();
  }

  void setTaskDetail(String? detail) {
    if (currentTaskIndex >= 0 && currentTaskIndex < tasks.length) {
      tasks[currentTaskIndex].detail = detail;
      notifyListeners();
    }
  }

  void setTaskProgress(double value, {String? detail}) {
    if (currentTaskIndex >= 0 && currentTaskIndex < tasks.length) {
      tasks[currentTaskIndex].progress = value.clamp(0.0, 1.0);
      if (detail != null) {
        tasks[currentTaskIndex].detail = detail;
      }
    }
    notifyListeners();
  }

  void logTaskProgress(
    String category,
    int received,
    int? total, {
    double taskProgressStart = 0.0,
    double taskProgressEnd = 1.0,
    bool bytesAreFileCounts = false,
  }) {
    final downloadProgress = total != null && total > 0
        ? (received / total).clamp(0.0, 1.0)
        : 0.0;
    final progress =
        taskProgressStart +
        (taskProgressEnd - taskProgressStart) * downloadProgress;

    String? detail;
    if (total != null && total > 0) {
      detail = bytesAreFileCounts
          ? '$received / $total files'
          : '${formatBytes(received)} / ${formatBytes(total)}';
    }
    setTaskProgress(progress, detail: detail);

    if (total == null || total <= 0) return;

    final percent = ((received * 100) ~/ total).clamp(0, 100);
    final shouldLog =
        _lastLoggedProgressPercent == null ||
        percent - _lastLoggedProgressPercent! >= 5;

    if (!shouldLog) return;

    _lastLoggedProgressPercent = percent;
    final unit = bytesAreFileCounts ? 'files' : 'bytes';
    log(category, 'Progress: $percent% ($received/$total $unit)');
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }

  void resetProgressLogging() {
    _lastLoggedProgressPercent = null;
  }

  void setInstalledAppPath(String path) {
    installedAppPath = path;
  }

  void setInstalledCartridges(List<String> names) {
    installedCartridgeNames = List<String>.from(names);
    notifyListeners();
  }

  void advanceToTask(int index) {
    currentTaskIndex = index;
    if (index >= 0 && index < tasks.length) {
      tasks[index].state = TaskExecutionState.running;
      tasks[index].progress = 0.0;
      tasks[index].errorMessage = null;
    }
    resetProgressLogging();
    notifyListeners();
  }

  void markCurrentTaskCompleted({String? detail}) {
    if (currentTaskIndex >= 0 && currentTaskIndex < tasks.length) {
      tasks[currentTaskIndex].state = TaskExecutionState.completed;
      tasks[currentTaskIndex].progress = 1.0;
      if (detail != null) {
        tasks[currentTaskIndex].detail = detail;
      }
      notifyListeners();
    }
  }

  void markCurrentTaskFailed(String error) {
    if (currentTaskIndex >= 0 && currentTaskIndex < tasks.length) {
      tasks[currentTaskIndex].state = TaskExecutionState.failed;
      tasks[currentTaskIndex].errorMessage = error;
    }
    status = InstallStatus.failed;
    errorMessage = error;
    notifyListeners();
  }

  Future<void> startInstall(
    InstallOptions options, {
    required bool isWispRunning,
  }) async {
    if (status == InstallStatus.running) return;

    activeOptions = options;
    _uninstallTarget = null;
    isUninstallFlow = false;

    final includeCartridges =
        options.autoInstallAllCartridges || options.selectedCartridges.isNotEmpty;

    final plan = buildTaskPlan(
      options.selectedComponents,
      includeStopRunningApp: isWispRunning,
      includeCartridges: includeCartridges,
      includeManifest: true,
    );

    tasks = plan.map(InstallTaskItem.fromId).toList();
    currentTaskIndex = 0;
    errorMessage = null;
    installedAppPath = null;
    installedCartridgeNames = [];
    skippedTaskLabels = [];
    logs.clear();
    status = InstallStatus.running;
    notifyListeners();

    await _executeFrom(0);
  }

  Future<void> startUninstall(
    InstallOptions options, {
    required ExistingInstallation existing,
    required bool isWispRunning,
  }) async {
    if (status == InstallStatus.running) return;

    activeOptions = options;
    _uninstallTarget = existing;
    isUninstallFlow = true;

    final plan = buildUninstallTaskPlan(
      includeStopRunningApp: isWispRunning,
      removeUserData: options.removeUserDataOnUninstall,
    );

    tasks = plan.map(InstallTaskItem.fromId).toList();
    currentTaskIndex = 0;
    errorMessage = null;
    installedAppPath = null;
    installedCartridgeNames = [];
    skippedTaskLabels = [];
    logs.clear();
    status = InstallStatus.running;
    notifyListeners();

    await _executeFrom(0);
  }

  Future<void> retryFailedTask() async {
    if (status != InstallStatus.failed) return;
    if (activeOptions == null) return;
    if (currentTaskIndex < 0 || currentTaskIndex >= tasks.length) return;

    final failedTask = tasks[currentTaskIndex];
    failedTask.state = TaskExecutionState.pending;
    failedTask.progress = 0.0;
    failedTask.detail = null;
    failedTask.errorMessage = null;
    errorMessage = null;
    status = InstallStatus.running;
    log(failedTask.category, 'Retrying "${failedTask.label}"...');
    notifyListeners();

    await _executeFrom(currentTaskIndex);
  }

  Future<void> skipFailedTaskAndContinue() async {
    if (!canSkipFailedTask) return;
    if (activeOptions == null) return;

    final failedTask = tasks[currentTaskIndex];
    failedTask.state = TaskExecutionState.skipped;
    failedTask.progress = 1.0;
    failedTask.detail = 'Skipped';
    failedTask.errorMessage = null;
    skippedTaskLabels.add(failedTask.label);
    log(failedTask.category, 'Skipped "${failedTask.label}" by user request.');

    if (failedTask.id == InstallTaskId.downloadJavaRuntime) {
      for (var i = currentTaskIndex + 1; i < tasks.length; i++) {
        final next = tasks[i];
        if (next.id == InstallTaskId.downloadNewPipe ||
            next.id == InstallTaskId.downloadInnerTubeX) {
          next.state = TaskExecutionState.skipped;
          next.progress = 1.0;
          next.detail = 'Skipped (requires Java 21)';
          skippedTaskLabels.add(next.label);
          log(
            next.category,
            'Skipped "${next.label}" because Java 21 Runtime was skipped.',
          );
        }
      }
    }

    errorMessage = null;

    var nextIndex = currentTaskIndex + 1;
    while (nextIndex < tasks.length &&
        tasks[nextIndex].state != TaskExecutionState.pending) {
      nextIndex++;
    }

    if (nextIndex >= tasks.length) {
      status = InstallStatus.success;
      log(
        isUninstallFlow ? 'Uninstall' : 'Install',
        isUninstallFlow
            ? 'Uninstallation completed.'
            : 'Installation completed with skipped optional steps.',
      );
      notifyListeners();
      return;
    }

    status = InstallStatus.running;
    notifyListeners();
    await _executeFrom(nextIndex);
  }

  Future<void> _executeFrom(int startIndex) async {
    final options = activeOptions;
    if (options == null) return;

    try {
      final orchestrator = InstallOrchestrator(this, options);
      if (isUninstallFlow && _uninstallTarget != null) {
        await orchestrator.runUninstall(
          _uninstallTarget!,
          startIndex: startIndex,
        );
      } else {
        await orchestrator.run(startIndex: startIndex);
      }
      status = InstallStatus.success;
      log(
        isUninstallFlow ? 'Uninstall' : 'Install',
        isUninstallFlow
            ? 'Uninstallation completed successfully.'
            : 'Installation completed successfully.',
      );
    } catch (e) {
      markCurrentTaskFailed(e.toString());
      logError(
        isUninstallFlow ? 'Uninstall' : 'Install',
        'Step failed: $e',
      );
    }

    notifyListeners();
  }
}

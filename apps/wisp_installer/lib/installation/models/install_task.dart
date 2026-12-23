import 'dart:io';

import 'package:wisp_installer/installation/models/install_config.dart';

enum InstallTaskId {
  stopRunningApp,
  installCore,
  installEdgeWebView2,
  integrateOs,
  downloadJavaRuntime,
  downloadNewPipe,
  downloadInnerTubeX,
  downloadYtDlp,
  installCartridges,
  writeManifestAndUninstaller,
  removeShortcutsAndRegistry,
  removeAppFiles,
  removeUserData,
}

enum TaskExecutionState {
  pending,
  running,
  completed,
  skipped,
  failed,
}

class InstallTaskItem {
  final InstallTaskId id;
  final String label;
  final String category;
  final bool isOptional;
  final int weight;
  TaskExecutionState state;
  double progress;
  String? detail;
  String? errorMessage;

  InstallTaskItem({
    required this.id,
    required this.label,
    required this.category,
    required this.isOptional,
    required this.weight,
    this.state = TaskExecutionState.pending,
    this.progress = 0.0,
    this.detail,
    this.errorMessage,
  });

  factory InstallTaskItem.fromId(InstallTaskId id) {
    return InstallTaskItem(
      id: id,
      label: labelForTask(id),
      category: categoryForTask(id),
      isOptional: isOptionalTask(id),
      weight: weightForTask(id),
    );
  }
}

String labelForTask(InstallTaskId task) {
  return switch (task) {
    InstallTaskId.stopRunningApp => 'Closing running wisp instance',
    InstallTaskId.installCore => 'Installing App Core',
    InstallTaskId.installEdgeWebView2 => 'Installing Edge WebView2 Runtime',
    InstallTaskId.integrateOs => 'Integrating with OS',
    InstallTaskId.downloadJavaRuntime => 'Installing Java 21 Runtime (JVM)',
    InstallTaskId.downloadNewPipe => 'Installing NewPipeExtractor',
    InstallTaskId.downloadInnerTubeX => 'Installing InnerTubeX',
    InstallTaskId.downloadYtDlp => 'Installing YT-DLP + Node.js',
    InstallTaskId.installCartridges => 'Installing Modular Cartridges',
    InstallTaskId.writeManifestAndUninstaller => 'Finalizing installation',
    InstallTaskId.removeShortcutsAndRegistry =>
      'Removing shortcuts and OS entries',
    InstallTaskId.removeAppFiles => 'Removing wisp application files',
    InstallTaskId.removeUserData =>
      'Removing user data, runtimes, and cartridges',
  };
}

String categoryForTask(InstallTaskId task) {
  return switch (task) {
    InstallTaskId.stopRunningApp => 'Install/Process',
    InstallTaskId.installCore => 'Install/Core',
    InstallTaskId.installEdgeWebView2 => 'Install/WebView2',
    InstallTaskId.integrateOs => 'Install/OS',
    InstallTaskId.downloadJavaRuntime => 'Install/Java',
    InstallTaskId.downloadNewPipe => 'Install/NewPipe',
    InstallTaskId.downloadInnerTubeX => 'Install/InnerTubeX',
    InstallTaskId.downloadYtDlp => 'Install/YT-DLP',
    InstallTaskId.installCartridges => 'Install/Cartridges',
    InstallTaskId.writeManifestAndUninstaller => 'Install/Finalize',
    InstallTaskId.removeShortcutsAndRegistry => 'Uninstall/OS',
    InstallTaskId.removeAppFiles => 'Uninstall/Core',
    InstallTaskId.removeUserData => 'Uninstall/Data',
  };
}

bool isOptionalTask(InstallTaskId task) {
  return switch (task) {
    InstallTaskId.downloadJavaRuntime ||
    InstallTaskId.downloadNewPipe ||
    InstallTaskId.downloadInnerTubeX ||
    InstallTaskId.downloadYtDlp ||
    InstallTaskId.installCartridges => true,
    _ => false,
  };
}

int weightForTask(InstallTaskId task) {
  return switch (task) {
    InstallTaskId.stopRunningApp => 3,
    InstallTaskId.installCore => 22,
    InstallTaskId.installEdgeWebView2 => 18,
    InstallTaskId.integrateOs => 5,
    InstallTaskId.downloadJavaRuntime => 25,
    InstallTaskId.downloadNewPipe => 8,
    InstallTaskId.downloadInnerTubeX => 8,
    InstallTaskId.downloadYtDlp => 20,
    InstallTaskId.installCartridges => 12,
    InstallTaskId.writeManifestAndUninstaller => 4,
    InstallTaskId.removeShortcutsAndRegistry => 20,
    InstallTaskId.removeAppFiles => 50,
    InstallTaskId.removeUserData => 20,
  };
}

List<InstallTaskId> buildTaskPlan(
  Map<InstallationComponent, bool> selected, {
  bool? isWindows,
  bool includeStopRunningApp = false,
  bool includeCartridges = false,
  bool includeManifest = true,
}) {
  final windows = isWindows ?? Platform.isWindows;
  final tasks = <InstallTaskId>[
    if (includeStopRunningApp) InstallTaskId.stopRunningApp,
    InstallTaskId.installCore,
    InstallTaskId.integrateOs,
  ];

  if (windows && selected[InstallationComponent.EdgeWebView2] == true) {
    tasks.add(InstallTaskId.installEdgeWebView2);
  }

  final needsJava =
      selected[InstallationComponent.JavaRuntime] == true ||
      selected[InstallationComponent.NewPipeExtractor] == true ||
      selected[InstallationComponent.InnerTubeX] == true;

  if (needsJava) {
    tasks.add(InstallTaskId.downloadJavaRuntime);
  }

  if (selected[InstallationComponent.NewPipeExtractor] == true) {
    tasks.add(InstallTaskId.downloadNewPipe);
  }
  if (selected[InstallationComponent.InnerTubeX] == true) {
    tasks.add(InstallTaskId.downloadInnerTubeX);
  }
  if (selected[InstallationComponent.YT_DLP] == true) {
    tasks.add(InstallTaskId.downloadYtDlp);
  }
  if (includeCartridges) {
    tasks.add(InstallTaskId.installCartridges);
  }
  if (includeManifest) {
    tasks.add(InstallTaskId.writeManifestAndUninstaller);
  }

  return tasks;
}

List<InstallTaskId> buildUninstallTaskPlan({
  bool includeStopRunningApp = false,
  bool removeUserData = false,
  bool? includeRemoveShortcuts,
}) {
  final removeShortcuts = includeRemoveShortcuts ?? !Platform.isMacOS;
  return [
    if (includeStopRunningApp) InstallTaskId.stopRunningApp,
    if (removeShortcuts) InstallTaskId.removeShortcutsAndRegistry,
    InstallTaskId.removeAppFiles,
    if (removeUserData) InstallTaskId.removeUserData,
  ];
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_installer/installation/install_controller.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_status.dart';
import 'package:wisp_installer/installation/models/install_task.dart';

void main() {
  group('Installer Task Planning Tests', () {
    test('buildTaskPlan includes JavaRuntime when NewPipe is selected', () {
      final selected = {
        InstallationComponent.Core: true,
        InstallationComponent.EdgeWebView2: false,
        InstallationComponent.JavaRuntime: false,
        InstallationComponent.NewPipeExtractor: true,
        InstallationComponent.InnerTubeX: false,
        InstallationComponent.YT_DLP: false,
      };

      final plan = buildTaskPlan(selected, isWindows: false);
      expect(plan, contains(InstallTaskId.installCore));
      expect(plan, contains(InstallTaskId.integrateOs));
      expect(plan, contains(InstallTaskId.downloadJavaRuntime));
      expect(plan, contains(InstallTaskId.downloadNewPipe));
      expect(plan, contains(InstallTaskId.writeManifestAndUninstaller));

      final javaIndex = plan.indexOf(InstallTaskId.downloadJavaRuntime);
      final newPipeIndex = plan.indexOf(InstallTaskId.downloadNewPipe);
      expect(javaIndex, lessThan(newPipeIndex));
    });

    test('buildTaskPlan includes JavaRuntime when InnerTubeX is selected', () {
      final selected = {
        InstallationComponent.Core: true,
        InstallationComponent.EdgeWebView2: false,
        InstallationComponent.JavaRuntime: false,
        InstallationComponent.NewPipeExtractor: false,
        InstallationComponent.InnerTubeX: true,
        InstallationComponent.YT_DLP: false,
      };

      final plan = buildTaskPlan(selected, isWindows: false);
      expect(plan, contains(InstallTaskId.downloadJavaRuntime));
      expect(plan, contains(InstallTaskId.downloadInnerTubeX));

      final javaIndex = plan.indexOf(InstallTaskId.downloadJavaRuntime);
      final innerTubeIndex = plan.indexOf(InstallTaskId.downloadInnerTubeX);
      expect(javaIndex, lessThan(innerTubeIndex));
    });

    test('buildTaskPlan excludes JavaRuntime when neither Java nor JVM engines selected', () {
      final selected = {
        InstallationComponent.Core: true,
        InstallationComponent.EdgeWebView2: false,
        InstallationComponent.JavaRuntime: false,
        InstallationComponent.NewPipeExtractor: false,
        InstallationComponent.InnerTubeX: false,
        InstallationComponent.YT_DLP: true,
      };

      final plan = buildTaskPlan(selected, isWindows: false);
      expect(plan, isNot(contains(InstallTaskId.downloadJavaRuntime)));
      expect(plan, isNot(contains(InstallTaskId.downloadNewPipe)));
      expect(plan, isNot(contains(InstallTaskId.downloadInnerTubeX)));
      expect(plan, contains(InstallTaskId.downloadYtDlp));
    });

    test('buildTaskPlan respects Windows WebView2, running app, and cartridges flags', () {
      final selected = {
        InstallationComponent.Core: true,
        InstallationComponent.EdgeWebView2: true,
        InstallationComponent.JavaRuntime: false,
        InstallationComponent.NewPipeExtractor: false,
        InstallationComponent.InnerTubeX: false,
        InstallationComponent.YT_DLP: false,
      };

      final plan = buildTaskPlan(
        selected,
        isWindows: true,
        includeStopRunningApp: true,
        includeCartridges: true,
      );
      expect(plan.first, InstallTaskId.stopRunningApp);
      expect(plan, contains(InstallTaskId.installEdgeWebView2));
      expect(plan, contains(InstallTaskId.installCartridges));
    });

    test('buildUninstallTaskPlan handles running app and user data flags', () {
      final minimal = buildUninstallTaskPlan(
        includeStopRunningApp: false,
        removeUserData: false,
      );
      expect(minimal, [
        if (!Platform.isMacOS) InstallTaskId.removeShortcutsAndRegistry,
        InstallTaskId.removeAppFiles,
      ]);

      final full = buildUninstallTaskPlan(
        includeStopRunningApp: true,
        removeUserData: true,
      );
      expect(full, [
        InstallTaskId.stopRunningApp,
        if (!Platform.isMacOS) InstallTaskId.removeShortcutsAndRegistry,
        InstallTaskId.removeAppFiles,
        InstallTaskId.removeUserData,
      ]);

      expect(
        buildUninstallTaskPlan(includeRemoveShortcuts: true),
        [
          InstallTaskId.removeShortcutsAndRegistry,
          InstallTaskId.removeAppFiles,
        ],
      );
      expect(
        buildUninstallTaskPlan(includeRemoveShortcuts: false),
        [InstallTaskId.removeAppFiles],
      );
    });

    test('labels, categories, and weights are valid', () {
      expect(labelForTask(InstallTaskId.installCore), 'Installing App Core');
      for (final task in InstallTaskId.values) {
        expect(labelForTask(task), isNotEmpty);
        expect(categoryForTask(task), isNotEmpty);
        expect(weightForTask(task), greaterThan(0));
      }
    });
  });

  group('InstallController Recovery & Progress Tests', () {
    test('overallProgress weights tasks accurately', () {
      final controller = InstallController();
      controller.tasks = [
        InstallTaskItem.fromId(InstallTaskId.installCore), // weight 22
        InstallTaskItem.fromId(InstallTaskId.downloadJavaRuntime), // weight 25
      ];
      controller.tasks[0].state = TaskExecutionState.completed;
      controller.tasks[1].state = TaskExecutionState.running;
      controller.tasks[1].progress = 0.5;

      // (22 + 12.5) / 47
      expect(controller.overallProgress, closeTo(34.5 / 47.0, 0.001));
    });

    test('skipping failed JavaRuntime cascades skip to NewPipe and InnerTubeX', () async {
      final controller = InstallController();
      controller.activeOptions = const InstallOptions(
        mode: InstallerMode.custom,
        installDirectory: '/tmp/wisp',
        selectedComponents: {},
      );
      controller.tasks = [
        InstallTaskItem.fromId(InstallTaskId.installCore)
          ..state = TaskExecutionState.completed,
        InstallTaskItem.fromId(InstallTaskId.downloadJavaRuntime)
          ..state = TaskExecutionState.failed,
        InstallTaskItem.fromId(InstallTaskId.downloadNewPipe),
        InstallTaskItem.fromId(InstallTaskId.downloadInnerTubeX),
      ];
      controller.currentTaskIndex = 1;
      controller.status = InstallStatus.failed;

      expect(controller.canSkipFailedTask, isTrue);
      await controller.skipFailedTaskAndContinue();

      expect(controller.tasks[1].state, TaskExecutionState.skipped);
      expect(controller.tasks[2].state, TaskExecutionState.skipped);
      expect(controller.tasks[3].state, TaskExecutionState.skipped);
      expect(controller.status, InstallStatus.success);
      expect(controller.skippedTaskLabels.length, 3);
    });

    test('installedComponentSummary includes InnerTubeX when completed', () {
      final controller = InstallController();
      controller.tasks = [
        InstallTaskItem.fromId(InstallTaskId.installCore)
          ..state = TaskExecutionState.completed,
        InstallTaskItem.fromId(InstallTaskId.downloadJavaRuntime)
          ..state = TaskExecutionState.completed,
        InstallTaskItem.fromId(InstallTaskId.downloadInnerTubeX)
          ..state = TaskExecutionState.completed,
      ];
      expect(controller.installedComponentSummary, containsAll([
        'wisp',
        'Java 21 Runtime (JVM)',
        'InnerTubeX',
      ]));
    });
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:wisp_installer/installation/install_controller.dart';
import 'package:wisp_installer/installation/models/install_status.dart';
import 'package:wisp_installer/installation/models/install_task.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/theme.dart';
import 'package:wisp_installer/widgets/install_console.dart';

class InstallationProgressStep extends StatefulWidget {
  const InstallationProgressStep({
    super.key,
    required this.controller,
    required this.onBackToSetup,
  });

  final InstallController controller;
  final VoidCallback onBackToSetup;

  @override
  State<InstallationProgressStep> createState() =>
      _InstallationProgressStepState();
}

class _InstallationProgressStepState extends State<InstallationProgressStep> {
  bool _copiedLogs = false;

  Future<void> _copyLogs() async {
    await Clipboard.setData(
      ClipboardData(text: widget.controller.formattedLogsText),
    );
    if (!mounted) return;
    setState(() => _copiedLogs = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedLogs = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final isFailed = ctrl.status == InstallStatus.failed;
        final progressColor = isFailed ? colors.danger : primary;
        final percent = (ctrl.overallProgress * 100).round();

        return Padding(
          padding: const EdgeInsets.fromLTRB(26, 20, 26, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFailed
                              ? (ctrl.isUninstallFlow
                                    ? context.l10n.progressUninstallError
                                    : context.l10n.progressInstallError)
                              : ctrl.currentTaskLabel,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          ctrl.totalSteps > 0
                              ? context.l10n.progressStepOf(
                                  ctrl.currentStepNumber,
                                  ctrl.totalSteps,
                                )
                              : context.l10n.progressPreparing,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '$percent%',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: progressColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value:
                      ctrl.status == InstallStatus.running ||
                          ctrl.status == InstallStatus.success ||
                          isFailed
                      ? ctrl.overallProgress
                      : null,
                  minHeight: 8,
                  backgroundColor: colors.inputFill,
                  color: progressColor,
                ),
              ),
              if (isFailed) ...[
                const SizedBox(height: 12),
                _ErrorRecoveryBanner(
                  errorMessage:
                      ctrl.errorMessage ?? context.l10n.progressUnknownError,
                  canSkip: ctrl.canSkipFailedTask,
                  isUninstallFlow: ctrl.isUninstallFlow,
                  onRetry: ctrl.retryFailedTask,
                  onSkip: ctrl.skipFailedTaskAndContinue,
                  onBack: widget.onBackToSetup,
                ),
              ],
              const SizedBox(height: 12),
              Expanded(
                flex: ctrl.showDetailedProgress ? 4 : 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: ListView.separated(
                    itemCount: ctrl.tasks.length,
                    separatorBuilder: (_, _) => Divider(
                      color: colors.borderSubtle,
                      height: 10,
                    ),
                    itemBuilder: (context, index) => _TaskChecklistRow(
                      task: ctrl.tasks[index],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: ctrl.toggleDetailedProgress,
                    icon: Icon(
                      ctrl.showDetailedProgress
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.terminal_rounded,
                      size: 16,
                    ),
                    label: Text(
                      ctrl.showDetailedProgress
                          ? context.l10n.progressHideLogs
                          : context.l10n.progressShowLogs,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const Spacer(),
                  if (ctrl.logs.isNotEmpty)
                    TextButton.icon(
                      onPressed: _copyLogs,
                      icon: Icon(
                        _copiedLogs ? Icons.check_rounded : Icons.copy_rounded,
                        size: 15,
                      ),
                      label: Text(
                        _copiedLogs
                            ? context.l10n.progressCopied
                            : context.l10n.progressCopyLogs,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
              if (ctrl.showDetailedProgress) ...[
                const SizedBox(height: 4),
                Expanded(
                  flex: 3,
                  child: InstallConsole(logs: ctrl.logs),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _TaskChecklistRow extends StatelessWidget {
  const _TaskChecklistRow({required this.task});

  final InstallTaskItem task;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;

    Widget statusIcon;
    Color textColor;

    switch (task.state) {
      case TaskExecutionState.completed:
        statusIcon = Icon(
          Icons.check_circle_rounded,
          size: 18,
          color: colors.success,
        );
        textColor = colors.textPrimary;
      case TaskExecutionState.skipped:
        statusIcon = Icon(
          Icons.skip_next_rounded,
          size: 18,
          color: colors.warning,
        );
        textColor = colors.textSecondary;
      case TaskExecutionState.failed:
        statusIcon = Icon(
          Icons.error_rounded,
          size: 18,
          color: colors.danger,
        );
        textColor = colors.danger;
      case TaskExecutionState.running:
        statusIcon = SizedBox(
          width: 17,
          height: 17,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: primary,
          ),
        );
        textColor = colors.textPrimary;
      case TaskExecutionState.pending:
        statusIcon = Icon(
          Icons.radio_button_unchecked_rounded,
          size: 18,
          color: colors.textMuted,
        );
        textColor = colors.textMuted;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              statusIcon,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  task.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: task.state == TaskExecutionState.running
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ),
              if (task.detail != null && task.detail!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  task.detail!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: task.state == TaskExecutionState.skipped
                        ? colors.warning
                        : colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
          if (task.state == TaskExecutionState.running &&
              task.progress > 0 &&
              task.progress < 1) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 28),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: task.progress,
                  minHeight: 4,
                  backgroundColor: colors.inputFill,
                  color: primary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorRecoveryBanner extends StatelessWidget {
  const _ErrorRecoveryBanner({
    required this.errorMessage,
    required this.canSkip,
    required this.isUninstallFlow,
    required this.onRetry,
    required this.onSkip,
    required this.onBack,
  });

  final String errorMessage;
  final bool canSkip;
  final bool isUninstallFlow;
  final VoidCallback onRetry;
  final VoidCallback onSkip;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.danger.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            errorMessage,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: colors.danger,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(context.l10n.progressRetryStep),
              ),
              if (canSkip)
                OutlinedButton.icon(
                  onPressed: onSkip,
                  icon: const Icon(Icons.skip_next_rounded, size: 16),
                  label: Text(context.l10n.progressSkipAndContinue),
                ),
              if (!isUninstallFlow)
                TextButton(
                  onPressed: onBack,
                  child: Text(context.l10n.progressBackToSetup),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/theme.dart';

class InstallationCompleteStep extends StatefulWidget {
  const InstallationCompleteStep({
    super.key,
    required this.installedComponents,
    required this.skippedComponents,
    required this.isUninstall,
    required this.onFinish,
    required this.onOpenApp,
  });

  final List<String> installedComponents;
  final List<String> skippedComponents;
  final bool isUninstall;
  final VoidCallback onFinish;
  final VoidCallback onOpenApp;

  @override
  State<InstallationCompleteStep> createState() =>
      _InstallationCompleteStepState();
}

class _InstallationCompleteStepState extends State<InstallationCompleteStep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animationController;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  String _platformReadyText(BuildContext context) {
    if (widget.isUninstall) {
      return context.l10n.completeUninstallBody;
    }
    if (Platform.isWindows) {
      return context.l10n.completeReadyWin;
    }
    if (Platform.isMacOS) {
      return context.l10n.completeReadyMac;
    }
    return context.l10n.completeReadyLinux;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final badgeAccent = widget.isUninstall ? colors.success : primary;

    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_animationController.value);

        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          const SizedBox(height: 14),
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              color: badgeAccent.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: badgeAccent.withValues(alpha: 0.35),
                                width: 1.5,
                              ),
                            ),
                            child: Icon(
                              Icons.check_rounded,
                              color: badgeAccent,
                              size: 40,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            widget.isUninstall
                                ? context.l10n.completeUninstallTitle
                                : context.l10n.completeInstallTitle,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: Text(
                              _platformReadyText(context),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ),
                          if (!widget.isUninstall &&
                              widget.installedComponents.isNotEmpty) ...[
                            const SizedBox(height: 22),
                            Text(
                              context.l10n.completeInstalledComponents,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                                color: colors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 8,
                              children: widget.installedComponents
                                  .map(
                                    (component) => Chip(
                                      avatar: Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: colors.success,
                                      ),
                                      label: Text(
                                        component,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      side: BorderSide(
                                        color: colors.borderSubtle,
                                      ),
                                      backgroundColor: colors.surface,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          if (widget.skippedComponents.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: colors.warning.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: colors.warning.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 17,
                                    color: colors.warning,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      context.l10n.completeSkippedBanner(
                                        widget.skippedComponents.join(', '),
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: widget.onFinish,
                        child: Text(context.l10n.commonClose),
                      ),
                      if (!widget.isUninstall) ...[
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed: widget.onOpenApp,
                          icon: const Icon(
                            Icons.open_in_new_rounded,
                            size: 17,
                          ),
                          label: Text(context.l10n.shellStepLaunchWisp),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

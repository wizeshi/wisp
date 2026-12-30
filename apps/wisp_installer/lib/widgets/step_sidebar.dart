import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/theme.dart';

class SidebarStepInfo {
  final String id;
  final String title;
  final String subtitle;

  const SidebarStepInfo({
    required this.id,
    required this.title,
    required this.subtitle,
  });
}

class StepSidebar extends StatelessWidget {
  const StepSidebar({
    super.key,
    required this.steps,
    required this.currentStepId,
    required this.platformLabel,
    required this.onOpenLicense,
    this.isElevated = false,
  });

  final List<SidebarStepInfo> steps;
  final String currentStepId;
  final String platformLabel;
  final VoidCallback onOpenLicense;
  final bool isElevated;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final activeIndex = steps.indexWhere((s) => s.id == currentStepId);

    return Container(
      width: 228,
      decoration: BoxDecoration(
        color: colors.sidebar,
        border: Border(
          right: BorderSide(color: colors.borderSubtle),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      primary.withValues(alpha: 0.22),
                      primary.withValues(alpha: 0.08),
                    ],
                  ),
                  border: Border.all(
                    color: primary.withValues(alpha: 0.35),
                  ),
                ),
                padding: const EdgeInsets.all(7),
                child: Image.asset(
                  WispIcons.logo,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.music_note_rounded,
                    color: primary,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'wisp',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      WispInfo.version,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _MetaChip(
                label: platformLabel,
                icon: Platform.isMacOS
                    ? Icons.laptop_mac_outlined
                    : Icons.desktop_windows_outlined,
              ),
              if (isElevated)
                _MetaChip(
                  label: context.l10n.sidebarAdmin,
                  icon: Icons.shield_outlined,
                  accentColor: colors.warning,
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            context.l10n.sidebarSetupSteps,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: colors.textMuted,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: steps.length,
              itemBuilder: (context, index) {
                final step = steps[index];
                final isCompleted = activeIndex > index;
                final isActive = activeIndex == index;
                final isLast = index == steps.length - 1;

                return _StepRailItem(
                  index: index + 1,
                  step: step,
                  isCompleted: isCompleted,
                  isActive: isActive,
                  isLast: isLast,
                );
              },
            ),
          ),
          const Divider(),
          const SizedBox(height: 10),
          InkWell(
            onTap: onOpenLicense,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.gavel_rounded,
                    size: 15,
                    color: colors.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.l10n.sidebarGplLicense,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 13,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.label,
    required this.icon,
    this.accentColor,
  });

  final String label;
  final IconData icon;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final fg = accentColor ?? colors.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accentColor != null
            ? accentColor!.withValues(alpha: 0.12)
            : colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accentColor != null
              ? accentColor!.withValues(alpha: 0.35)
              : colors.borderSubtle,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRailItem extends StatelessWidget {
  const _StepRailItem({
    required this.index,
    required this.step,
    required this.isCompleted,
    required this.isActive,
    required this.isLast,
  });

  final int index;
  final SidebarStepInfo step;
  final bool isCompleted;
  final bool isActive;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;

    final badgeColor = isCompleted
        ? colors.success
        : isActive
        ? primary
        : colors.inputFill;

    final borderColor = isCompleted
        ? colors.success
        : isActive
        ? primary
        : colors.borderSubtle;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: badgeColor,
                    border: Border.all(color: borderColor),
                  ),
                  alignment: Alignment.center,
                  child: isCompleted
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        )
                      : Text(
                          '$index',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isActive ? Colors.white : colors.textMuted,
                          ),
                        ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: isCompleted
                          ? colors.success.withValues(alpha: 0.5)
                          : colors.borderSubtle,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 4 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive || isCompleted
                          ? colors.textPrimary
                          : colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    step.subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isActive ? colors.textSecondary : colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/utils/theme.dart';

class UninstallOptionsStep extends StatelessWidget {
  const UninstallOptionsStep({
    super.key,
    required this.existing,
    required this.isWispRunning,
    required this.removeUserData,
    required this.onRemoveUserDataChanged,
  });

  final ExistingInstallation existing;
  final bool isWispRunning;
  final bool removeUserData;
  final ValueChanged<bool> onRemoveUserDataChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final scopeLabel = Platform.isMacOS
        ? (existing.scope == WindowsInstallScope.allUsers
            ? 'All Users (/Applications)'
            : 'Current User (~/Applications)')
        : (existing.scope == WindowsInstallScope.allUsers
            ? 'All Users (requires admin)'
            : 'Current User');

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Uninstall wisp',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Review what will be removed from your system before uninstalling.',
            style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                _InfoRow(label: 'Location', value: existing.installDirectory),
                if (existing.version != null)
                  _InfoRow(label: 'Version', value: existing.version!),
                _InfoRow(label: 'Install scope', value: scopeLabel),
              ],
            ),
          ),
          if (isWispRunning) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: colors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'wisp is currently running and will be closed before uninstalling.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onRemoveUserDataChanged(!removeUserData),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: removeUserData
                    ? colors.danger.withValues(alpha: 0.08)
                    : colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: removeUserData
                      ? colors.danger.withValues(alpha: 0.5)
                      : colors.borderSubtle,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: removeUserData,
                    onChanged: (v) => onRemoveUserDataChanged(v ?? false),
                    activeColor: colors.danger,
                    checkColor: Colors.white,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Also remove user data, runtimes, and cartridges',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Deletes cached songs, preferences, installed cartridges, Java 21 runtime, NewPipe, InnerTubeX, and YT-DLP. Leave unchecked if you plan to reinstall later.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: colors.textMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

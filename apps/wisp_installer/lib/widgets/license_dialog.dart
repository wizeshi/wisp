import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/license.dart';
import 'package:wisp_installer/utils/theme.dart';

class LicenseDialog extends StatelessWidget {
  const LicenseDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const LicenseDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      contentPadding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
      actionsPadding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      title: Row(
        children: [
          Icon(
            Icons.gavel_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Text(
            context.l10n.licenseDialogTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.licenseDialogLead,
              style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    licenseText.trim(),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonClose),
        ),
      ],
    );
  }
}

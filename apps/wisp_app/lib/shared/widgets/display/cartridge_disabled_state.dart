// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class CartridgeDisabledState extends StatelessWidget {
  final String? message;

  const CartridgeDisabledState({
    super.key,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message ?? l10n.cartridgeDisabledDefaultMessage,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: context.colors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            GenericElevatedButton.icon(
              onPressed: () {
                AppNavigation.instance.openSettings();
              },
              icon: Icon(context.tokens.settingsIcon),
              label: Text(l10n.cartridgeGoToSettings),
            ),
          ],
        ),
      ),
    );
  }
}

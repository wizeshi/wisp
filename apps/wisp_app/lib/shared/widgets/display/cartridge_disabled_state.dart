// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class CartridgeDisabledState extends StatelessWidget {
  final String message;

  const CartridgeDisabledState({
    super.key,
    this.message = 'You\'ve disabled the cartridge for this page.',
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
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
              label: const Text('Go to Settings'),
            ),
          ],
        ),
      ),
    );
  }
}

// Copyright © 2026 wizeshi

/// Adaptive Settings page dispatching to desktop or mobile layouts.
library;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/navigation/views/settings/desktop/desktop_settings_shell.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_category.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_category_page.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_home.dart';

class SettingsPage extends StatelessWidget {
  final String? initialSection;

  const SettingsPage({super.key, this.initialSection});

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform) {
      final mappedCategory = MobileSettingsCategory.fromSection(initialSection);
      if (mappedCategory != null) {
        return MobileSettingsCategoryPage(category: mappedCategory);
      }
      return const MobileSettingsHome();
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopSettingsShell(initialSection: initialSection),
    );
  }
}

typedef SettingsView = SettingsPage;

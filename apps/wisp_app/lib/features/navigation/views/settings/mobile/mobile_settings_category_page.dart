// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';

import 'mobile_about_settings_page.dart';
import 'mobile_accounts_settings_page.dart';
import 'mobile_appearance_settings_page.dart';
import 'mobile_connections_settings_page.dart';
import 'mobile_developer_settings_page.dart';
import 'mobile_playback_settings_page.dart';
import 'mobile_settings_category.dart';
import 'mobile_storage_settings_page.dart';

/// Dispatches a [MobileSettingsCategory] to its dedicated mobile settings subpage.
class MobileSettingsCategoryPage extends StatelessWidget {
  final MobileSettingsCategory category;

  const MobileSettingsCategoryPage({super.key, required this.category});

  @override
  Widget build(BuildContext context) {
    return switch (category) {
      MobileSettingsCategory.accounts => const MobileAccountsSettingsPage(),
      MobileSettingsCategory.appearance => const MobileAppearanceSettingsPage(),
      MobileSettingsCategory.playback => const MobilePlaybackSettingsPage(),
      MobileSettingsCategory.connections =>
        const MobileConnectionsSettingsPage(),
      MobileSettingsCategory.storage => const MobileStorageSettingsPage(),
      MobileSettingsCategory.developer => const MobileDeveloperSettingsPage(),
      MobileSettingsCategory.about => const MobileAboutSettingsPage(),
    };
  }
}

// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/views/settings/shared/open_source_licenses_page.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp_assets/wisp_assets.dart';

import 'mobile_settings_components.dart';

enum _UpdateCheckStatus { loading, upToDate, updateAvailable, failed }

/// Mobile About settings subpage: hero app identity, version/update check, and GitHub link.
class MobileAboutSettingsPage extends StatefulWidget {
  /// Optional override for testing update-check resolution without network I/O.
  final Future<bool?> Function()? checkForUpdatesOverride;

  const MobileAboutSettingsPage({super.key, this.checkForUpdatesOverride});

  @override
  State<MobileAboutSettingsPage> createState() =>
      _MobileAboutSettingsPageState();
}

class _MobileAboutSettingsPageState extends State<MobileAboutSettingsPage> {
  _UpdateCheckStatus _status = _UpdateCheckStatus.loading;
  int _logoTapCount = 0;
  Timer? _logoTapResetTimer;

  @override
  void initState() {
    super.initState();
    _checkForUpdates();
  }

  @override
  void dispose() {
    _logoTapResetTimer?.cancel();
    super.dispose();
  }

  void _handleLogoTap() {
    final prefs = context.read<PreferencesProvider>();
    if (prefs.debugModeEnabled) {
      return;
    }

    _logoTapResetTimer?.cancel();
    _logoTapResetTimer = Timer(const Duration(seconds: 2), () {
      _logoTapCount = 0;
    });

    _logoTapCount++;
    if (_logoTapCount >= 7) {
      _logoTapResetTimer?.cancel();
      _logoTapCount = 0;
      prefs.setDebugModeEnabled(true);
      context.showSuccessAlert(context.l10n.settingsDeveloperModeEnabled);
    }
  }

  Future<void> _checkForUpdates() async {
    try {
      final isUpdated = widget.checkForUpdatesOverride != null
          ? await widget.checkForUpdatesOverride!()
          : await fetchIsAppUpToDate();

      if (!mounted) return;
      setState(() {
        if (isUpdated == null) {
          _status = _UpdateCheckStatus.failed;
        } else if (isUpdated) {
          _status = _UpdateCheckStatus.upToDate;
        } else {
          _status = _UpdateCheckStatus.updateAvailable;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = _UpdateCheckStatus.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cleanVersion = cleanVersionString(WispInfo.version);
    final isPreRelease = WispInfo.version.startsWith('pre-');

    return MobileSettingsSubpageScaffold(
      title: context.l10n.settingsCatAbout,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
          child: Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _handleLogoTap,
                child: Image.asset(
                  WispIcons.logo,
                  width: 72,
                  height: 72,
                  filterQuality: FilterQuality.high,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'wisp',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'made with <3 by wizeshi',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
        const MobileSettingsDivider(),
        _buildVersionRow(context, cleanVersion, isPreRelease),
        MobileSettingsActionTile(
          leading: Icon(
            Icons.code_rounded,
            color: colors.textSecondary,
            size: 22,
          ),
          title: 'GitHub',
          subtitle: 'github.com/wizeshi/wisp',
          showChevron: true,
          onTap: () => launchExternalSettingsUrl(WispInfo.github),
        ),
        MobileSettingsActionTile(
          leading: Icon(
            Icons.gavel_rounded,
            color: colors.textSecondary,
            size: 22,
          ),
          title: context.l10n.settingsLicensesTitle,
          subtitle: context.l10n.settingsLicensesSubtitle,
          showChevron: true,
          onTap: () => OpenSourceLicensesPage.open(context),
        ),
      ],
    );
  }

  Widget _buildVersionRow(
    BuildContext context,
    String cleanVersion,
    bool isPreRelease,
  ) {
    final colors = context.colors;
    final isUpdateAvailable = _status == _UpdateCheckStatus.updateAvailable;

    Widget? trailing;
    String subtitle = context.l10n.settingsVersionLabel(cleanVersion);

    switch (_status) {
      case _UpdateCheckStatus.loading:
        trailing = const WispSpinner(size: 18, strokeWidth: 2);
      case _UpdateCheckStatus.upToDate:
        final label = isPreRelease
            ? context.l10n.settingsPreRelease
            : context.l10n.settingsUpToDate;
        subtitle = context.l10n.settingsVersionWithStatus(cleanVersion, label);
        trailing = Icon(
          Icons.check_circle_outline_rounded,
          color: colors.isDark ? Colors.greenAccent : Colors.green.shade700,
          size: 20,
        );
      case _UpdateCheckStatus.updateAvailable:
        final orange = colors.isDark ? Colors.orange[300]! : Colors.orange[800]!;
        subtitle = context.l10n.settingsVersionWithStatus(
          cleanVersion,
          context.l10n.settingsUpdateAvailable,
        );
        trailing = Icon(Icons.update_rounded, color: orange, size: 22);
      case _UpdateCheckStatus.failed:
        trailing = null;
    }

    return MobileSettingsActionTile(
      leading: Icon(
        Icons.info_outline_rounded,
        color: colors.textSecondary,
        size: 22,
      ),
      title: context.l10n.settingsVersionUpdatesTitle,
      subtitle: subtitle,
      subtitleColor: isUpdateAvailable
          ? (colors.isDark ? Colors.orange[300] : Colors.orange[800])
          : colors.textSecondary,
      trailing: trailing,
      showChevron: isUpdateAvailable,
      onTap: isUpdateAvailable
          ? () => launchExternalSettingsUrl('${WispInfo.github}/releases/latest')
          : null,
    );
  }
}

// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/navigation/views/settings/shared/open_source_licenses_page.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp_assets/wisp_assets.dart';

import 'desktop_settings_components.dart';

enum _UpdateCheckStatus { loading, upToDate, updateAvailable, failed }

/// Desktop About settings section: app identity, update status, and GitHub link.
class DesktopAboutSection extends StatefulWidget {
  /// Optional override for testing update-check resolution without network I/O.
  final Future<bool?> Function()? checkForUpdatesOverride;

  const DesktopAboutSection({super.key, this.checkForUpdatesOverride});

  @override
  State<DesktopAboutSection> createState() => _DesktopAboutSectionState();
}

class _DesktopAboutSectionState extends State<DesktopAboutSection> {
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
    if (prefs.debugModeEnabled) return;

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
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = _UpdateCheckStatus.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cleanVersion = cleanVersionString(WispInfo.version);
    final isPreRelease = WispInfo.version.startsWith('pre-');
    final isUpdateAvailable = _status == _UpdateCheckStatus.updateAvailable;
    final green = colors.isDark ? Colors.greenAccent : Colors.green.shade700;
    final orange = colors.isDark ? Colors.orange[300]! : Colors.orange[800]!;

    final l10n = context.l10n;
    final Widget statusBadge = switch (_status) {
      _UpdateCheckStatus.loading => DesktopSettingsStatusBadge(
        label: l10n.settingsChecking,
        color: colors.textMuted,
      ),
      _UpdateCheckStatus.upToDate => DesktopSettingsStatusBadge(
        label: isPreRelease ? l10n.settingsPreRelease : l10n.settingsUpToDate,
        color: green,
        icon: Icons.check_circle_outline_rounded,
      ),
      _UpdateCheckStatus.updateAvailable => DesktopSettingsStatusBadge(
        label: l10n.settingsUpdateAvailable,
        color: orange,
        icon: Icons.arrow_upward_rounded,
      ),
      _UpdateCheckStatus.failed => DesktopSettingsStatusBadge(
        label: 'v$cleanVersion',
        color: colors.textMuted,
      ),
    };

    final String versionSubtitle = switch (_status) {
      _UpdateCheckStatus.loading => 'Version $cleanVersion · ${l10n.settingsChecking}',
      _UpdateCheckStatus.upToDate =>
        'Version $cleanVersion · ${isPreRelease ? l10n.settingsPreRelease : l10n.settingsUpToDate}',
      _UpdateCheckStatus.updateAvailable =>
        'Version $cleanVersion · ${l10n.settingsUpdateAvailable}',
      _UpdateCheckStatus.failed => 'Version $cleanVersion',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopSettingsPageHeader(
          title: SettingsCategory.about.localizedTitle(l10n),
          subtitle: SettingsCategory.about.localizedSubtitle(l10n),
        ),
        DesktopSettingsGroup(
          title: 'wisp',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              child: Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _handleLogoTap,
                    child: Image.asset(
                      WispIcons.logo,
                      width: 56,
                      height: 56,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'wisp',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Made with <3 by wizeshi',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  statusBadge,
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        DesktopSettingsGroup(
          title: l10n.settingsLinksUpdatesGroup,
          children: [
            DesktopSettingsActionRow(
              leading: Icon(
                isUpdateAvailable
                    ? Icons.system_update_alt_rounded
                    : Icons.info_outline_rounded,
                color: isUpdateAvailable ? orange : colors.textSecondary,
                size: 20,
              ),
              title: l10n.settingsVersionUpdatesTitle,
              subtitle: versionSubtitle,
              subtitleColor: isUpdateAvailable ? orange : colors.textSecondary,
              showChevron: isUpdateAvailable,
              trailing: _status == _UpdateCheckStatus.loading
                  ? const WispSpinner(size: 16, strokeWidth: 2)
                  : null,
              onTap: isUpdateAvailable
                  ? () => launchExternalSettingsUrl(
                      '${WispInfo.github}/releases/latest',
                    )
                  : null,
            ),
            DesktopSettingsActionRow(
              leading: Icon(
                Icons.code_rounded,
                color: colors.textSecondary,
                size: 20,
              ),
              title: 'GitHub',
              subtitle: 'github.com/wizeshi/wisp',
              trailing: Icon(
                Icons.open_in_new_rounded,
                color: colors.textMuted,
                size: 16,
              ),
              onTap: () => launchExternalSettingsUrl(WispInfo.github),
            ),
            DesktopSettingsActionRow(
              leading: Icon(
                Icons.gavel_rounded,
                color: colors.textSecondary,
                size: 20,
              ),
              title: l10n.settingsLicensesTitle,
              subtitle: l10n.settingsLicensesSubtitle,
              showChevron: true,
              onTap: () => OpenSourceLicensesPage.open(context),
            ),
          ],
        ),
      ],
    );
  }
}

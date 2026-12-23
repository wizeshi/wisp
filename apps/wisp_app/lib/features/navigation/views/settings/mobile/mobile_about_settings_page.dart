// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/update_widget.dart'
    show removeAlphabetFromString;
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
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
      context.showSuccessAlert('Developer mode enabled');
    }
  }

  Future<void> _checkForUpdates() async {
    try {
      final isUpdated = widget.checkForUpdatesOverride != null
          ? await widget.checkForUpdatesOverride!()
          : await _fetchIsUpdated();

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
      logger.w('[Settings/About]: Update check failed: $e');
      if (!mounted) return;
      setState(() => _status = _UpdateCheckStatus.failed);
    }
  }

  Future<bool?> _fetchIsUpdated() async {
    final response = await http.get(
      Uri.parse(
        'https://api.github.com/repos/${WispInfo.author}/wisp/releases/latest',
      ),
    );
    if (response.statusCode != 200) {
      logger.e(
        '[Settings/About]: Failed to fetch latest release info. Status code: ${response.statusCode}',
      );
      return null;
    }

    final decoded = await JsonUtils.decode(response.body);
    final latestRaw = decoded is Map ? decoded['name'] as String? : null;
    if (latestRaw == null) return null;

    final latestParts = removeAlphabetFromString(latestRaw).split('.');
    final currentParts = removeAlphabetFromString(WispInfo.version).split('.');
    if (latestParts.length < 3 || currentParts.length < 3) {
      return null;
    }

    for (var i = 0; i < 3; i++) {
      final latest = int.tryParse(latestParts[i]);
      final current = int.tryParse(currentParts[i]);
      if (latest == null || current == null) return null;
      if (latest > current) return false;
      if (latest < current) return true;
    }
    return true;
  }

  Future<void> _launchExternalUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      logger.e('[Settings/About]: Could not launch $url');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cleanVersion = removeAlphabetFromString(WispInfo.version);
    final isPreRelease = WispInfo.version.startsWith('pre-');

    return MobileSettingsSubpageScaffold(
      title: 'About',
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
          onTap: () => _launchExternalUrl(WispInfo.github),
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
    String subtitle = 'Version $cleanVersion';

    switch (_status) {
      case _UpdateCheckStatus.loading:
        trailing = const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      case _UpdateCheckStatus.upToDate:
        final label = isPreRelease ? 'Pre-Release' : 'Up to date';
        subtitle = 'Version $cleanVersion · $label';
        trailing = Icon(
          Icons.check_circle_outline_rounded,
          color: colors.isDark ? Colors.greenAccent : Colors.green.shade700,
          size: 20,
        );
      case _UpdateCheckStatus.updateAvailable:
        final orange = colors.isDark ? Colors.orange[300]! : Colors.orange[800]!;
        subtitle = 'Version $cleanVersion · Update available';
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
      title: 'Version & updates',
      subtitle: subtitle,
      subtitleColor: isUpdateAvailable
          ? (colors.isDark ? Colors.orange[300] : Colors.orange[800])
          : colors.textSecondary,
      trailing: trailing,
      showChevron: isUpdateAvailable,
      onTap: isUpdateAvailable
          ? () => _launchExternalUrl('${WispInfo.github}/releases/latest')
          : null,
    );
  }
}

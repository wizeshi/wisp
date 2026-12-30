import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/installation/services/cartridge_catalog_service.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/navigation/shell.dart';
import 'package:wisp_installer/utils/logger.dart';
import 'package:wisp_installer/utils/theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  initializeWindowsCertificates();

  final elevatedOptions = await _parseElevatedConfig(args);

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      await windowManager.ensureInitialized();

      const windowOptions = WindowOptions(
        size: Size(880, 600),
        minimumSize: Size(820, 560),
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.hidden,
      );

      windowManager.waitUntilReadyToShow(windowOptions, () async {
        await windowManager.setMaximizable(false);
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (e) {
      logger.e('[Main] Failed to initialize window manager: $e');
    }
  }

  runApp(WispInstallerApp(initialElevatedOptions: elevatedOptions));
}

Future<InstallOptions?> _parseElevatedConfig(List<String> args) async {
  const prefix = '--elevated-config=';
  for (final arg in args) {
    if (!arg.startsWith(prefix)) continue;
    final configPath = arg.substring(prefix.length).trim();
    if (configPath.isEmpty) continue;

    final configFile = File(configPath);
    try {
      if (!await configFile.exists()) return null;
      final raw = await configFile.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final options = InstallOptions.fromJson(decoded);
      try {
        await configFile.parent.delete(recursive: true);
      } catch (_) {}
      return options;
    } catch (e) {
      logger.e('[Main] Failed to read elevated config: $e');
      return null;
    }
  }
  return null;
}

class WispInstallerApp extends StatelessWidget {
  const WispInstallerApp({
    super.key,
    this.initialElevatedOptions,
    this.initialPreflight,
    this.preflightLoader,
    this.catalogLoader,
    this.themeMode = ThemeMode.system,
  });

  final InstallOptions? initialElevatedOptions;
  final PreflightReport? initialPreflight;
  final Future<PreflightReport> Function()? preflightLoader;
  final Future<CartridgeCatalogResult> Function()? catalogLoader;
  final ThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale?>(
      valueListenable: installerLocaleNotifier,
      builder: (context, localeOverride, _) => MaterialApp(
        onGenerateTitle: (ctx) => ctx.l10n.appTitle,
        locale: localeOverride,
        supportedLocales: const [
          Locale('en'),
          Locale('pt', 'PT'),
          Locale('pt'),
        ],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        debugShowCheckedModeBanner: false,
        home: AppShell(
          initialElevatedOptions: initialElevatedOptions,
          initialPreflight: initialPreflight,
          preflightLoader: preflightLoader,
          catalogLoader: catalogLoader,
        ),
      ),
    );
  }
}

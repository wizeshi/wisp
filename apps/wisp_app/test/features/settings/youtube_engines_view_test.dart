import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/views/youtube_engines_view.dart';
import 'package:wisp/shared/widgets/alert/wisp_toast_host.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';
import 'package:wisp_shared/wisp_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    YouTubeEnginesService.instance.setSnapshotForTesting(
      YouTubeEngineSnapshot(
        engine: YouTubeEngine.InnerTubeX,
        displayName: 'InnerTubeX (Metrolist)',
        subtitle: 'Companion Java daemon',
        isSupportedOnPlatform: true,
        status: YouTubeEngineHealthStatus.running,
        installedVersion: '26.12.1',
        secondaryDetail: 'Metrolist v0.13.2 • Port 51234',
        installPath: 'C:/wisp/innertubex/innertubex.jar',
        fileSizeBytes: 20327023,
        source: 'github',
        canCheckUpdates: true,
        canUpdate: true,
        canInstallOrRepair: true,
        canManualInstall: true,
        canRestartDaemon: true,
        updateResult: EngineUpdateCheckResult(
          installedVersion: '26.12.1',
          latestVersion: '26.12.1',
          updateAvailable: false,
          checkedAt: DateTime(2026, 12, 23),
        ),
      ),
    );
    YouTubeEnginesService.instance.setSnapshotForTesting(
      YouTubeEngineSnapshot(
        engine: YouTubeEngine.YT_DLP,
        displayName: 'YT-DLP',
        subtitle: 'External yt-dlp executable',
        isSupportedOnPlatform: true,
        status: YouTubeEngineHealthStatus.ready,
        installedVersion: '2026.12.12',
        secondaryDetail: 'Node v24.18.0',
        source: 'github',
        canCheckUpdates: true,
        canUpdate: true,
        canInstallOrRepair: true,
        canManualInstall: true,
        updateResult: EngineUpdateCheckResult(
          installedVersion: '2026.12.12',
          latestVersion: '2026.12.20',
          updateAvailable: true,
          checkedAt: DateTime(2026, 12, 23),
        ),
      ),
    );
    YouTubeEnginesService.instance.setRuntimesForTesting(
      java: const SharedRuntimeSnapshot(
        id: 'java',
        name: 'Java 21 Runtime (Temurin JRE)',
        usedBy: 'Used by InnerTubeX & NewPipeExtractor',
        installed: true,
        version: '21.0.12.1',
        path: 'C:/wisp/java/bin/java.exe',
      ),
      node: const SharedRuntimeSnapshot(
        id: 'node',
        name: 'Node.js Runtime',
        usedBy: 'Used by YT-DLP',
        installed: true,
        version: 'v24.18.0',
        path: 'C:/wisp/node/node.exe',
      ),
    );
  });

  Widget wrapWidget(PreferencesProvider prefs) {
    return ChangeNotifierProvider.value(
      value: prefs,
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const WispToastHost(
          child: YouTubeEnginesView(autoRefresh: false),
        ),
      ),
    );
  }

  testWidgets('renders engine versions, update button, copy path, filled test button, and runtimes', (tester) async {
    final prefs = PreferencesProvider();
    await tester.pumpWidget(wrapWidget(prefs));
    await tester.pumpAndSettle();

    expect(find.text('YouTube Engines'), findsOneWidget);
    expect(find.text('InnerTubeX (Metrolist)'), findsOneWidget);
    expect(find.text('26.12.1 • Up to date'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.text('YT-DLP'), findsOneWidget);
    expect(find.text('2026.12.12 → 2026.12.20'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_circle_up_rounded), findsOneWidget);
    expect(find.text('Update to 2026.12.20'), findsOneWidget);
    expect(find.text('C:/wisp/innertubex/innertubex.jar'), findsNothing);
    expect(find.text('Copy Path'), findsOneWidget);
    expect(find.text('Manual Install...'), findsWidgets);
    expect(find.text('Java 21 Runtime (Temurin JRE)'), findsOneWidget);
    expect(find.text('Node.js Runtime'), findsOneWidget);
    expect(find.text('C:/wisp/java/bin/java.exe'), findsNothing);

    final testButton = tester.widget<GenericButton>(
      find.ancestor(
        of: find.text('Test').first,
        matching: find.byType(GenericButton),
      ),
    );
    expect(testButton.variant, GenericButtonVariant.filled);
  });

  testWidgets('prevents disabling the last enabled YouTube engine', (tester) async {
    final prefs = PreferencesProvider();
    await tester.pumpWidget(wrapWidget(prefs));
    await tester.pumpAndSettle();

    final supported = YouTubeEngine.values
        .where(YouTubeCartridge.isEngineSupportedOnCurrentPlatform)
        .toList();
    // Disable all supported engines except the last one.
    for (var i = 0; i < supported.length - 1; i++) {
      await tester.runAsync(
        () => prefs.setYouTubeEngineEnabled(supported[i].name, false),
      );
    }
    await tester.pumpAndSettle();

    final lastEngine = supported.last;
    expect(prefs.isYouTubeEngineEnabled(lastEngine.name), isTrue);

    final lastCard = find.byKey(ValueKey('yt_engine_${lastEngine.name}'));
    final switchFinder = find.descendant(
      of: lastCard,
      matching: find.byType(GenericSwitch),
    );
    await tester.ensureVisible(switchFinder);
    await tester.tap(switchFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(prefs.isYouTubeEngineEnabled(lastEngine.name), isTrue);
    expect(
      find.text('At least one YouTube engine must remain enabled.'),
      findsOneWidget,
    );
  });

  testWidgets('mobile layout shows flat rows and opens bottom sheet on tap', (tester) async {
    final prefs = PreferencesProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: prefs,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const WispToastHost(
            child: YouTubeEnginesView(
              autoRefresh: false,
              forceMobileLayout: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Compact rows visible, desktop inline controls hidden.
    expect(find.text('Drag to reorder • Tap an engine for details & actions'), findsOneWidget);
    expect(find.text('Check All for Updates'), findsNothing);
    expect(find.text('Manual Install...'), findsNothing);
    expect(find.text('YT-DLP update available'), findsOneWidget);
    expect(find.text('InnerTubeX (Metrolist)'), findsOneWidget);
    expect(find.text('26.12.1 • Up to date'), findsOneWidget);

    // Tap YT-DLP row to open bottom sheet with full details & actions.
    await tester.tap(find.text('YT-DLP'));
    await tester.pumpAndSettle();

    expect(find.text('External yt-dlp executable'), findsOneWidget);
    expect(find.text('Update to 2026.12.20'), findsOneWidget);
    expect(find.text('Test Engine'), findsOneWidget);
    expect(find.text('Check for Update'), findsOneWidget);
    expect(find.text('Manual Install...'), findsOneWidget);

    final testButton = tester.widget<GenericButton>(
      find.ancestor(
        of: find.text('Test Engine'),
        matching: find.byType(GenericButton),
      ),
    );
    expect(testButton.variant, GenericButtonVariant.filled);
  });
}

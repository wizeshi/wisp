import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('YouTube engine preferences', () {
    test('persists custom order, disabled engines, and resets cleanly', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(prefs.youtubeEngineOrder, isEmpty);
      expect(prefs.disabledYouTubeEngines, isEmpty);
      expect(prefs.isYouTubeEngineEnabled(YouTubeEngine.YT_DLP.name), isTrue);

      final customOrder = [
        YouTubeEngine.YT_DLP.name,
        YouTubeEngine.InnerTubeX.name,
        YouTubeEngine.NewPipeExtractor.name,
        YouTubeEngine.YoutubeExplode.name,
      ];
      await prefs.setYouTubeEngineOrder(customOrder);
      await prefs.setYouTubeEngineEnabled(YouTubeEngine.NewPipeExtractor.name, false);

      expect(prefs.youtubeEngineOrder, customOrder);
      expect(
        prefs.isYouTubeEngineEnabled(YouTubeEngine.NewPipeExtractor.name),
        isFalse,
      );
      expect(
        await PreferencesProvider.getYouTubeEngineOrderStatic(),
        customOrder,
      );
      expect(
        await PreferencesProvider.getDisabledYouTubeEnginesStatic(),
        [YouTubeEngine.NewPipeExtractor.name],
      );

      await prefs.resetYouTubeEngineOrder();
      expect(prefs.youtubeEngineOrder, isEmpty);
      expect(prefs.disabledYouTubeEngines, isEmpty);
    });
  });

  group('YouTubeCartridge.resolveEngineOrder', () {
    test('respects saved order, ignores unknown names, and appends missing engines', () {
      final resolved = YouTubeCartridge.resolveEngineOrder(
        ['YT_DLP', 'UnknownEngine', 'InnerTubeX'],
        ['NewPipeExtractor'],
      );

      expect(resolved.first, YouTubeEngine.YT_DLP);
      expect(resolved[1], YouTubeEngine.InnerTubeX);
      expect(resolved.contains(YouTubeEngine.NewPipeExtractor), isFalse);
      expect(resolved.contains(YouTubeEngine.YoutubeExplode), isTrue);
    });

    test('falls back to ordered list when all supported engines are disabled', () {
      final allNames = YouTubeEngine.values.map((e) => e.name).toList();
      final resolved = YouTubeCartridge.resolveEngineOrder(
        ['YT_DLP', 'InnerTubeX'],
        allNames,
      );

      expect(resolved, isNotEmpty);
      expect(resolved.first, YouTubeEngine.YT_DLP);
    });
  });
}

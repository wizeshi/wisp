// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/views/episode/view.dart';
import 'package:wisp/features/navigation/views/show/view.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert.dart';
import 'package:wisp/shared/widgets/alert/wisp_toast_host.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';

class _StubMetadataManager extends ChangeNotifier implements MetadataManager {
  final GenericShowPage showPage;
  final GenericEpisode episode;

  _StubMetadataManager({required this.showPage, required this.episode});

  @override
  Future<GenericShowPage> getShowInfo(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => showPage;

  @override
  Future<GenericEpisode> getEpisodeInfo(
    String episodeId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async => episode;

  @override
  Future<Map<String, bool>> checkEntitiesSaved(
    List<String> uris, {
    String? cartridgeId,
    String? source,
  }) async => const {};

  @override
  Future<String?> getShareUrl({
    String? source,
    String? cartridgeId,
    required String type,
    required String id,
  }) async => 'https://open.spotify.com/$type/$id';

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubLibraryState extends ChangeNotifier implements LibraryState {
  @override
  bool isShowSaved(String showId) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubCoordinator extends ChangeNotifier implements PlaybackCoordinator {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubAudioHandler extends ChangeNotifier implements WispAudioHandler {
  @override
  GenericSong? get currentTrack => null;

  @override
  bool get isPlaying => false;

  @override
  double get playbackSpeed => 1.0;

  @override
  ValueListenable<Duration> get positionListenable =>
      ValueNotifier<Duration>(Duration.zero);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('TextParser.decodeHtmlEntities decodes numeric, typographic, and double-encoded entities', () {
    expect(
      TextParser.decodeHtmlEntities(
        'It&#x27;s Bob&#8217;s show &mdash; don&rsquo;t miss &ldquo;Part 1&rdquo;&hellip; &amp;#39;yes&amp;#39;',
      ),
      "It's Bob’s show — don’t miss “Part 1”… 'yes'",
    );
  });

  testWidgets('ShowView mobile layout clears status bar, decodes entities, and adds bottom padding', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') return null;
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final ep = const GenericEpisode(
      id: 'ep1',
      source: 'spotify',
      title: 'Pilot Episode',
      showId: 'sh1',
      showName: 'Tech Talk',
      description: 'First episode &mdash; it&#x27;s great&hellip;',
      durationSecs: 1800,
    );
    final showPage = GenericShowPage(
      show: const GenericShow(
        id: 'sh1',
        source: 'spotify',
        title: 'Tech Talk',
        publisher: 'Wisp',
        description: 'We&#8217;re talking tech &amp; music &mdash; weekly.',
        ratingAverage: 4.8,
        ratingCount: 1200,
        topics: [
          GenericShowTopic(title: 'Technology'),
          GenericShowTopic(title: 'Comedy'),
        ],
      ),
      episodes: [ep],
      totalEpisodes: 25,
      nextOffset: 20,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MetadataManager>(
            create: (_) => _StubMetadataManager(showPage: showPage, episode: ep),
          ),
          ChangeNotifierProvider<LibraryState>(
            create: (_) => _StubLibraryState(),
          ),
          ChangeNotifierProvider<PlaybackCoordinator>(
            create: (_) => _StubCoordinator(),
          ),
          ChangeNotifierProvider<WispAudioHandler>(
            create: (_) => _StubAudioHandler(),
          ),
        ],
        child: const MaterialApp(
          home: WispToastHost(
            child: MediaQuery(
              data: MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 32, bottom: 24),
              ),
              child: ShowView(id: 'sh1', source: 'spotify'),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Artwork starts below the Android status bar (32px) + AppBar (56px).
    final titleTop = tester.getTopLeft(find.text('PODCAST')).dy;
    expect(titleTop, greaterThan(88));

    // HTML entities in the show description are decoded cleanly.
    expect(find.textContaining("We’re talking tech & music — weekly."), findsOneWidget);

    // Follow button is horizontally centered with Share button to its right.
    final viewRect = tester.getRect(find.byType(ShowView));
    final followRect = tester.getRect(find.widgetWithText(FilledButton, 'Follow'));
    final shareRect = tester.getRect(find.byTooltip('Share show'));
    expect(followRect.center.dx, closeTo(viewRect.center.dx, 2.0));
    expect(shareRect.left, greaterThan(followRect.right));
    expect(shareRect.center.dy, closeTo(followRect.center.dy, 2.0));

    // Star rating pill sits to the left of the first tag on the same row.
    final ratingRect = tester.getRect(find.text('4.8 (1.2k)'));
    final firstTagRect = tester.getRect(find.text('Technology'));
    expect(ratingRect.right, lessThan(firstTagRect.left));
    expect(ratingRect.center.dy, closeTo(firstTagRect.center.dy, 4.0));

    // Tapping share shows a WispAlert instead of a SnackBar.
    await tester.tap(find.byTooltip('Share show'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(WispAlert), findsOneWidget);
    expect(find.text('Show link copied to clipboard'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // Scroll to bottom and verify decoded episode description,
    // MobileBottomPaddingSliver, and "Load more episodes".
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.textContaining("First episode — it's great…"), findsOneWidget);
    expect(
      find.byType(MobileBottomPaddingSliver, skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('Load more episodes'), findsOneWidget);
  });

  testWidgets('EpisodeView mobile layout clears status bar and decodes description entities', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') return null;
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final ep = const GenericEpisode(
      id: 'ep1',
      source: 'spotify',
      title: 'Deep Dive',
      showId: 'sh1',
      showName: 'Tech Talk',
      description: 'Today&#x27;s topic &mdash; Dart &amp; Flutter&hellip;\n\nIt&#8217;s fun.',
      durationSecs: 1800,
    );
    final showPage = GenericShowPage(
      show: const GenericShow(id: 'sh1', source: 'spotify', title: 'Tech Talk'),
      episodes: [ep],
      totalEpisodes: 1,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MetadataManager>(
            create: (_) => _StubMetadataManager(showPage: showPage, episode: ep),
          ),
          ChangeNotifierProvider<LibraryState>(
            create: (_) => _StubLibraryState(),
          ),
          ChangeNotifierProvider<PlaybackCoordinator>(
            create: (_) => _StubCoordinator(),
          ),
          ChangeNotifierProvider<WispAudioHandler>(
            create: (_) => _StubAudioHandler(),
          ),
        ],
        child: const MaterialApp(
          home: WispToastHost(
            child: MediaQuery(
              data: MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 32, bottom: 24),
              ),
              child: EpisodeView(id: 'ep1', source: 'spotify'),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Header content starts below the status bar + AppBar.
    final showLinkTop = tester.getTopLeft(find.text('Tech Talk')).dy;
    expect(showLinkTop, greaterThan(88));

    // Entities decoded in paragraphs.
    expect(find.text("Today's topic — Dart & Flutter…"), findsOneWidget);
    expect(find.text("It’s fun."), findsOneWidget);

    // Tapping share shows a WispAlert instead of a SnackBar.
    await tester.tap(find.byTooltip('Share episode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(WispAlert), findsOneWidget);
    expect(find.text('Episode link copied to clipboard'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}

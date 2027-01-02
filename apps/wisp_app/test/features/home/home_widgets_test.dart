// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/navigation/views/home/home_widgets.dart';
import 'package:wisp/l10n/app_localizations.dart';
import 'package:wisp/shared/widgets/cards/episode_card.dart';

void main() {
  group('Home widgets rendering & filtering', () {
    test('buildHomeSection returns null for empty or unrenderable sections', () {
      expect(buildHomeSection('Empty', const []), isNull);
      expect(
        buildHomeSection('Unrenderable', const [{'raw': 'map'}, 'unknown']),
        isNull,
      );
      expect(isRenderableHomeItem(const {'raw': 'map'}), isFalse);
    });

    testWidgets('GenericEpisode is renderable and produces an EpisodeCard', (
      tester,
    ) async {
      final episode = GenericEpisode(
        id: 'ep_1',
        source: 'spotify',
        title: 'Episode One',
        showId: 'show_1',
        showName: 'My Podcast',
        publisher: 'Studio',
        thumbnailUrl: '',
        durationSecs: 1800,
      );
      expect(isRenderableHomeItem(episode), isTrue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(width: 180, child: buildHomeCard(episode)),
          ),
        ),
      );
      expect(find.byType(EpisodeCard), findsOneWidget);
      expect(find.text('Episode One'), findsOneWidget);
    });
  });
}

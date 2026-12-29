// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/rows/album_row.dart';
import 'package:wisp/shared/widgets/rows/artist_row.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/rows/playlist_row.dart';
import 'package:wisp/shared/widgets/rows/show_row.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

class _StubPlaybackCoordinator extends ChangeNotifier
    implements PlaybackCoordinator {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubPreferencesProvider extends ChangeNotifier
    implements PreferencesProvider {
  @override
  AppStyle get style => AppStyle.Spotify;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _wrap(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<PlaybackCoordinator>(
        create: (_) => _StubPlaybackCoordinator(),
      ),
      ChangeNotifierProvider<PreferencesProvider>(
        create: (_) => _StubPreferencesProvider(),
      ),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

void main() {
  final track = GenericSong(
    id: 't1',
    source: 'spotify',
    title: 'Track Title',
    artists: const [],
    thumbnailUrl: '',
    explicit: false,
    durationSecs: 180,
  );
  final album = GenericAlbum(
    id: 'al1',
    source: 'spotify',
    title: 'Album Title',
    thumbnailUrl: '',
    artists: const [],
    label: '',
    releaseDate: DateTime(2024),
    explicit: false,
    durationSecs: 1800,
  );
  final artist = GenericSimpleArtist(
    id: 'ar1',
    source: 'spotify',
    name: 'Artist Name',
    thumbnailUrl: '',
  );
  final playlist = GenericPlaylist(
    id: 'pl1',
    source: 'spotify',
    title: 'Playlist Title',
    thumbnailUrl: '',
    author: GenericSimpleUser(
      id: 'u1',
      source: 'spotify',
      displayName: 'Owner',
    ),
    durationSecs: 600,
  );
  final show = const GenericShow(
    id: 'sh1',
    source: 'spotify',
    title: 'Podcast Title',
    publisher: 'Publisher',
    thumbnailUrl: '',
  );

  for (final extent in [66.0, 54.0]) {
    testWidgets(
      'mobile search rows keep 1:1 thumbnail aspect ratio at itemExtent=$extent',
      (tester) async {
        final rows = <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: TrackRow(
              track: track,
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              showArtistInline: true,
              showDuration: true,
              isCurrentOverride: false,
              isPlayingOverride: false,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: ArtistRow(
              artist: artist,
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              playPosition: GenericRowPlayPosition.none,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: AlbumRow(
              album: album,
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              playPosition: GenericRowPlayPosition.none,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: PlaylistRow(
              playlist: playlist,
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              playPosition: GenericRowPlayPosition.none,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: ShowRow(
              show: show,
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            ),
          ),
        ];

        await tester.pumpWidget(
          _wrap(
            SizedBox(
              width: 390,
              height: 500,
              child: CustomScrollView(
                slivers: [
                  SliverFixedExtentList(
                    itemExtent: extent,
                    delegate: SliverChildListDelegate(rows),
                  ),
                ],
              ),
            ),
          ),
        );

        final thumbnails = find.byType(ArtworkThumbnail);
        expect(thumbnails, findsNWidgets(rows.length));
        for (var i = 0; i < rows.length; i++) {
          final size = tester.getSize(thumbnails.at(i));
          expect(
            size.width,
            closeTo(size.height, 0.5),
            reason: 'Thumbnail $i at extent=$extent was ${size.width}x${size.height}',
          );
          expect(size.width, greaterThan(0));
        }
      },
    );
  }
}

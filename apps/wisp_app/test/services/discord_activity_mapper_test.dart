import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/discord/discord_activity_mapper.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

void main() {
  GenericSong makeSong({
    String id = 'spotify:track:4uLU6hMCjMI75M1A2tKUQC',
    String source = 'spotify',
    String title = 'Never Gonna Give You Up',
    String artist = 'Rick Astley',
    String albumId = 'spotify:album:album123',
    String albumTitle = 'Whenever You Need Somebody',
    String thumbnailUrl = 'https://i.scdn.co/image/cover.jpg',
    int durationSecs = 213,
  }) {
    return GenericSong(
      id: id,
      source: source,
      title: title,
      artists: [
        GenericSimpleArtist(
          id: 'artist1',
          source: source,
          name: artist,
          thumbnailUrl: '',
        ),
      ],
      thumbnailUrl: thumbnailUrl,
      explicit: false,
      durationSecs: durationSecs,
      album: GenericSimpleAlbum(
        id: albumId,
        source: source,
        title: albumTitle,
        thumbnailUrl: thumbnailUrl,
        artists: const [],
        label: '',
        releaseDate: DateTime(1987),
      ),
    );
  }

  group('DiscordActivityMapper', () {
    test('maps playing track with cartridge share URL and wisp:// buttons', () async {
      final mapper = DiscordActivityMapper(
        displayNameResolver: (src) => src == 'qobuz' ? 'Qobuz' : null,
        shareUrlResolver: ({required source, required type, required id}) async {
          if (source == 'qobuz' && type == 'track') {
            return 'https://play.qobuz.com/track/$id';
          }
          if (source == 'qobuz' && type == 'album') {
            return 'https://play.qobuz.com/album/$id';
          }
          return null;
        },
      );

      final track = makeSong(
        id: '98765',
        source: 'qobuz',
        albumId: 'alb55',
      );

      final activity = await mapper.mapTrack(
        track: track,
        isPlaying: true,
        position: const Duration(seconds: 30),
        duration: const Duration(seconds: 213),
        contextId: 'alb55',
        includeWispSchemeButton: true,
      );

      expect(activity.type, DiscordActivityType.listening);
      expect(activity.statusDisplayType, DiscordStatusDisplayType.state);
      expect(activity.details, 'Never Gonna Give You Up');
      expect(activity.state, 'Rick Astley');
      expect(activity.assets?.largeImage, 'https://i.scdn.co/image/cover.jpg');
      expect(activity.assets?.largeText, 'From Whenever You Need Somebody');
      expect(activity.assets?.smallImage, 'play_arrow');
      expect(activity.timestamps, isNotNull);
      expect(activity.timestamps!.endEpochMs! - activity.timestamps!.startEpochMs!, 213000);
      expect(activity.buttons.length, 2);
      expect(activity.buttons[0].label, 'Listen on wisp');
      expect(activity.buttons[0].url, 'wisp://play/track/98765?source=qobuz');
      expect(activity.buttons[1].label, 'View Album');
      expect(activity.buttons[1].url, 'wisp://play/album/alb55?source=qobuz');
    });

    test('falls back to HTTPS-only cartridge links when wisp:// is disabled', () async {
      final mapper = DiscordActivityMapper(
        displayNameResolver: (src) => src == 'qobuz' ? 'Qobuz' : null,
        shareUrlResolver: ({required source, required type, required id}) async {
          if (type == 'track') return 'https://play.qobuz.com/track/$id';
          if (type == 'playlist') return 'https://play.qobuz.com/playlist/$id';
          return null;
        },
      );

      final track = makeSong(id: '98765', source: 'qobuz');
      final activity = await mapper.mapTrack(
        track: track,
        isPlaying: false,
        position: const Duration(seconds: 40),
        duration: const Duration(seconds: 213),
        contextId: 'pl_99',
        includeWispSchemeButton: false,
      );

      expect(activity.timestamps, isNull);
      expect(activity.assets?.smallImage, 'pause');
      expect(activity.assets?.smallText, 'Paused');
      expect(activity.buttons.length, 2);
      expect(activity.buttons[0].label, 'Listen on Qobuz');
      expect(activity.buttons[0].url, 'https://play.qobuz.com/track/98765');
      expect(activity.buttons[1].label, 'View Playlist');
      expect(activity.buttons[1].url, 'https://play.qobuz.com/playlist/pl_99');
    });

    test('uses YouTube fallback URLs when no cartridge provides share URLs', () async {
      final mapper = DiscordActivityMapper(
        displayNameResolver: (_) => null,
        shareUrlResolver: ({required source, required type, required id}) async =>
            null,
      );

      final track = makeSong(id: 'dQw4w9WgXcQ', source: 'youtube');
      final activity = await mapper.mapTrack(
        track: track,
        isPlaying: true,
        position: Duration.zero,
        duration: const Duration(seconds: 213),
        includeWispSchemeButton: false,
      );

      expect(activity.buttons.length, 1);
      expect(activity.buttons.first.label, 'Listen on YouTube Music');
      expect(
        activity.buttons.first.url,
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
    });

    test('fallbackCoverUrl points to main branch wisp_assets icon', () {
      expect(
        DiscordActivityMapper.fallbackCoverUrl,
        contains('/refs/heads/main/packages/wisp_assets/assets/wisp.png'),
      );
    });

    test('handles 2-part spotify IDs without throwing RangeError', () {
      final url = DiscordActivityMapper.buildWispUrlForElement('track', {
        'source': 'spotify',
        'id': 'spotify:shortid',
      });
      expect(url, 'wisp://play/track/shortid?source=spotify');
    });

    test('uses track title instead of From Unknown when album is null', () async {
      final mapper = DiscordActivityMapper(
        displayNameResolver: (_) => null,
        shareUrlResolver: ({required source, required type, required id}) async =>
            null,
      );

      final track = GenericSong(
        id: 't_no_album',
        source: 'youtube',
        title: 'Standalone Single',
        artists: [
          GenericSimpleArtist(
            id: 'a1',
            source: 'youtube',
            name: 'Indie Artist',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 180,
      );

      final activity = await mapper.mapTrack(
        track: track,
        isPlaying: true,
        position: Duration.zero,
        duration: const Duration(seconds: 180),
        includeWispSchemeButton: false,
      );

      expect(activity.assets?.largeText, 'Standalone Single');
    });

    test('maps podcast episode using episode share type and show name', () async {
      final capturedTypes = <String>[];
      final mapper = DiscordActivityMapper(
        displayNameResolver: (_) => 'Spotify',
        shareUrlResolver: ({required source, required type, required id}) async {
          capturedTypes.add('$source:$type:$id');
          return 'https://open.spotify.com/$type/$id';
        },
      );

      final ep = GenericEpisode(
        id: 'ep99',
        source: 'spotify',
        title: 'Episode 99',
        showId: 'show1',
        showName: 'My Podcast',
        durationSecs: 2400,
      ).toSong();

      final activity = await mapper.mapTrack(
        track: ep,
        isPlaying: true,
        position: const Duration(seconds: 10),
        duration: const Duration(seconds: 2400),
        contextId: 'show1',
        includeWispSchemeButton: false,
      );

      expect(activity.state, 'My Podcast');
      expect(activity.assets?.largeText, 'From My Podcast');
      expect(capturedTypes, contains('spotify:episode:ep99'));
      expect(capturedTypes, contains('spotify:show:show1'));
      expect(activity.buttons[0].url, 'https://open.spotify.com/episode/ep99');
      expect(activity.buttons[1].label, 'View Show');
    });
  });
}

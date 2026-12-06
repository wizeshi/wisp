// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

class MockMetadataCartridge extends MetadataCartridge {
  final String _id;
  final String _displayName;

  MockMetadataCartridge({required String id, required String displayName})
      : _id = id,
        _displayName = displayName;

  @override
  String get name => _id;

  @override
  String get displayName => _displayName;

  @override
  String get cartridgeId => _id;

  @override
  Future<SearchResults> search(
    String query, {
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return SearchResults(
      tracks: [
        GenericSong(
          id: '$_id:track:1',
          source: 'spotify',
          title: 'Track from $_id for "$query"',
          artists: const [],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        ),
      ],
      artists: const [],
      albums: const [],
      playlists: const [],
      bestMatch: null,
    );
  }

  @override
  Future<GenericSong> getTrackInfo(
    String trackId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return GenericSong(
      id: trackId,
      source: 'spotify',
      title: 'Info from $_id for $trackId',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 200,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('YouTubeMetadataCartridge Tests', () {
    test('inherits MetadataCartridge contract correctly', () {
      final yt = YouTubeMetadataCartridge();
      expect(yt.cartridgeId, equals('youtube'));
      expect(yt.name, equals('youtube'));
      expect(yt.displayName, equals('YouTube'));
      expect(yt.description, contains('YouTube'));
      expect(yt.logoURL, contains('YouTube'));
      expect(yt.iconURL, contains('YouTube'));
      expect(yt.isAuthenticated, isFalse);
      expect(yt.dumpJson()['cartridgeId'], equals('youtube'));
    });

    test('getTrackInfo throws UnimplementedError', () async {
      final yt = YouTubeMetadataCartridge();
      expect(() => yt.getTrackInfo('any_id'), throwsUnimplementedError);
    });
  });

  group('MetadataManager Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('registers and resolves cartridges case-insensitively', () {
      final mock1 = MockMetadataCartridge(id: 'spotify', displayName: 'Spotify');
      final mock2 = MockMetadataCartridge(id: 'youtube', displayName: 'YouTube');
      final mock3 = MockMetadataCartridge(id: 'custom_service', displayName: 'Custom Service');

      final manager = MetadataManager(
        spotifyCartridge: mock1,
        youtubeCartridge: mock2,
      );
      manager.registerCartridge(mock3);

      expect(manager.allCartridges.length, equals(3));
      expect(manager.getCartridge('spotify'), equals(mock1));
      expect(manager.getCartridge('Spotify'), equals(mock1));
      expect(manager.getCartridge('SPOTIFY'), equals(mock1));
      expect(manager.getCartridge('youtube'), equals(mock2));
      expect(manager.getCartridge('YouTube'), equals(mock2));
      expect(manager.getCartridge('custom_service'), equals(mock3));
      expect(manager.getCartridge('Custom Service'), equals(mock3));
      expect(manager.getCartridge('unknown'), isNull);
    });

    test('routes search by cartridgeId or defaults to activeCatalogCartridge', () async {
      final mock1 = MockMetadataCartridge(id: 'spotify', displayName: 'Spotify');
      final mock2 = MockMetadataCartridge(id: 'youtube', displayName: 'YouTube');

      final manager = MetadataManager(
        spotifyCartridge: mock1,
        youtubeCartridge: mock2,
      );

      // Default should route to Spotify
      final resDefault = await manager.search('hello');
      expect(resDefault.tracks.first.id, equals('spotify:track:1'));

      // Explicit YouTube
      final resYt = await manager.search('hello', cartridgeId: 'youtube');
      expect(resYt.tracks.first.id, equals('youtube:track:1'));

      // Explicit Spotify by display name
      final resSp = await manager.search('hello', cartridgeId: 'Spotify');
      expect(resSp.tracks.first.id, equals('spotify:track:1'));
    });

    test('searchAll queries all available cartridges concurrently', () async {
      final mock1 = MockMetadataCartridge(id: 'spotify', displayName: 'Spotify');
      final mock2 = MockMetadataCartridge(id: 'youtube', displayName: 'YouTube');

      final manager = MetadataManager(
        spotifyCartridge: mock1,
        youtubeCartridge: mock2,
      );

      final allResults = await manager.searchAll('test query');
      expect(allResults.containsKey('spotify'), isTrue);
      expect(allResults.containsKey('youtube'), isTrue);
      expect(allResults['spotify']!.tracks.first.title, contains('spotify'));
      expect(allResults['youtube']!.tracks.first.title, contains('youtube'));
    });

    test('filters availableCartridges based on PreferencesProvider', () async {
      SharedPreferences.setMockInitialValues({
        'disabled_cartridge_ids': ['metadata:youtube'],
      });

      final prefs = PreferencesProvider();
      await Future.delayed(const Duration(milliseconds: 20));

      final mock1 = MockMetadataCartridge(id: 'spotify', displayName: 'Spotify');
      final mock2 = MockMetadataCartridge(id: 'youtube', displayName: 'YouTube');

      final manager = MetadataManager(
        spotifyCartridge: mock1,
        youtubeCartridge: mock2,
        preferences: prefs,
      );

      expect(manager.availableCartridges.length, equals(1));
      expect(manager.availableCartridges.first.cartridgeId, equals('spotify'));
      expect(manager.isCartridgeEnabled('spotify'), isTrue);
      expect(manager.isCartridgeEnabled('youtube'), isFalse);

      // Verify type-scoping: disabling metadata:youtube does not disable lyrics:youtube
      expect(prefs.isCartridgeEnabled('youtube', type: 'lyrics'), isTrue);

      // Enable YouTube metadata
      await prefs.setCartridgeEnabled('youtube', true, type: 'metadata');
      expect(manager.availableCartridges.length, equals(2));
      expect(manager.isCartridgeEnabled('youtube'), isTrue);
    });

    test('delegates getTrackInfo polymorphically', () async {
      final mock1 = MockMetadataCartridge(id: 'spotify', displayName: 'Spotify');
      final mock2 = MockMetadataCartridge(id: 'youtube', displayName: 'YouTube');

      final manager = MetadataManager(
        spotifyCartridge: mock1,
        youtubeCartridge: mock2,
      );

      final track1 = await manager.getTrackInfo('t1', cartridgeId: 'spotify');
      expect(track1.title, contains('spotify'));

      final track2 = await manager.getTrackInfo('t2', cartridgeId: 'youtube');
      expect(track2.title, contains('youtube'));
    });
  });
}

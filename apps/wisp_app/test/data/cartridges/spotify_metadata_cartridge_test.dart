import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/metadata/js_metadata_source.dart';
import 'package:wisp/data/sources/cartridges/service_session_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Map<String, String> mockSecureStore = {};

  setUpAll(() {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      if (methodCall.method == 'write') {
        final key = methodCall.arguments['key'] as String;
        final value = methodCall.arguments['value'] as String;
        mockSecureStore[key] = value;
        return null;
      } else if (methodCall.method == 'read') {
        final key = methodCall.arguments['key'] as String;
        return mockSecureStore[key];
      } else if (methodCall.method == 'delete') {
        final key = methodCall.arguments['key'] as String;
        mockSecureStore.remove(key);
        return null;
      }
      return null;
    });
  });

  group('SpotifyMetadataCartridge / JsMetadataSource Tests', () {
    late ServiceSessionManager sessionManager;

    setUp(() async {
      sessionManager = ServiceSessionManager.instance;
      await sessionManager.clearSession('spotify');
    });

    test('JsMetadataSource initializes with correct properties', () {
      final cartridge = JsMetadataSource(cartridgeId: 'spotify', serviceId: 'spotify');
      expect(cartridge.cartridgeId, equals('spotify'));
      expect(cartridge.serviceId, equals('spotify'));
      expect(cartridge.isAuthenticated, isFalse);
    });

    test('Auth state updates reactively when session changes in vault', () async {
      final cartridge = JsMetadataSource(cartridgeId: 'spotify', serviceId: 'spotify');
      expect(cartridge.isAuthenticated, isFalse);

      bool notified = false;
      cartridge.addListener(() {
        notified = true;
      });

      await sessionManager.setSession('spotify', {
        'cookies': {'sp_dc': 'test_cookie_123'},
        'userId': 'spotify_user_xyz',
        'displayName': 'wisp Tester',
      });

      expect(cartridge.isAuthenticated, isTrue);
      expect(cartridge.userId, equals('spotify_user_xyz'));
      expect(cartridge.userDisplayName, equals('wisp Tester'));
      expect(notified, isTrue);

      await sessionManager.clearSession('spotify');
      expect(cartridge.isAuthenticated, isFalse);
    });

    test('JavaScript cartridge file exists and contains all required features', () {
      final manifestFile = File('../../cartridges/metadata/spotify/manifest.json');
      final indexFile = File('../../cartridges/metadata/spotify/index.js');

      expect(manifestFile.existsSync(), isTrue, reason: 'manifest.json must exist');
      expect(indexFile.existsSync(), isTrue, reason: 'index.js must exist');

      final content = indexFile.readAsStringSync();
      expect(content.contains('SpotifyMetadataCartridge'), isTrue);
      expect(content.contains('getSimilarTracks'), isTrue);
      expect(content.contains('addPlaylistToFolder'), isTrue);
      expect(content.contains('removePlaylistFromFolder'), isTrue);
      expect(content.contains('pinLibraryItem'), isTrue);
      expect(content.contains('unpinLibraryItem'), isTrue);
      expect(content.contains('getUserLibrary'), isTrue);
      expect(content.contains('wisp.auth.getTokens'), isTrue);
      expect(content.contains('all_organized'), isTrue);

      expect(content.contains('getTracks'), isTrue);
      expect(content.contains('updatePlaylistDetails'), isTrue);
      expect(content.contains('reorderPlaylistTracks'), isTrue);
      expect(content.contains('searchByIsrc'), isTrue);

      final authIndexFile = File('../../cartridges/auth/spotify/index.js');
      expect(authIndexFile.existsSync(), isTrue);
      expect(authIndexFile.readAsStringSync().contains('wisp.service.withRefreshLock'), isTrue);
    });

    test('Batch getTracks returns empty list for empty track IDs', () async {
      final cartridge = JsMetadataSource(cartridgeId: 'spotify', serviceId: 'spotify');
      final tracks = await cartridge.getTracks([]);
      expect(tracks, isEmpty);
    });

    test('Spotify metadata cartridge manifest and index include podcast parity features', () {
      final manifestContent = File('../../cartridges/metadata/spotify/manifest.json').readAsStringSync();
      expect(manifestContent.contains('"podcasts"'), isTrue);

      final content = File('../../cartridges/metadata/spotify/index.js').readAsStringSync();
      expect(content.contains('getShow'), isTrue);
      expect(content.contains('getShowEpisodes'), isTrue);
      expect(content.contains('getEpisode'), isTrue);
      expect(content.contains('getEpisodeTranscript'), isTrue);
      expect(content.contains('saveShow'), isTrue);
      expect(content.contains('unsaveShow'), isTrue);
      expect(content.contains('saveEpisode'), isTrue);
      expect(content.contains('unsaveEpisode'), isTrue);
      expect(content.contains('checkEntitiesSaved'), isTrue);
      expect(content.contains('oldestPageRange'), isTrue);
      expect(content.contains('parseTranscriptJson'), isTrue);
      expect(
        content.contains('https://spclient.wg.spotify.com/transcript-read-along/v2/episode/'),
        isTrue,
      );
      expect(content.contains('Rejected untrusted transcript URL origin'), isTrue);
      expect(content.contains('saved_shows'), isTrue);
      expect(
        content.contains('dd4baf2c2759133c5422531bda654eadd8363589991778e0496abb8b9d9a40bc'),
        isTrue,
      );
      expect(
        content.contains('397a4e93a21d140d088cfd26641133c5146a2f5f08e420654868153e720f5571'),
        isTrue,
      );
      expect(content.contains('searchEpisodes'), isTrue);
      expect(content.contains('itemsV2'), isTrue);
    });

    test('Spotify metadata cartridge includes Phase 1-2 capabilities, permissions, and spclient playlist/v2', () {
      final manifestContent =
          File('../../cartridges/metadata/spotify/manifest.json').readAsStringSync();
      for (final cap in [
        '"library_write"',
        '"folder_management"',
        '"user_social"',
        '"track_credits"',
        '"taste_profile"',
        '"radio"',
      ]) {
        expect(manifestContent.contains(cap), isTrue, reason: 'Missing capability $cap');
      }

      final content = File('../../cartridges/metadata/spotify/index.js').readAsStringSync();
      for (final fn in [
        'getEntityPermissions',
        'getEditablePlaylistIds',
        'savePlaylist',
        'unsavePlaylist',
        'setPlaylistPublic',
        'movePlaylistItems',
        'createFolder',
        'renameFolder',
        'deleteFolder',
        'moveInRootlist',
        'followUser',
        'unfollowUser',
        'isFollowingUsers',
        'editUserProfile',
        'blockUser',
        'unblockUser',
        'setUserActivityHidden',
        'getIgnoredTrackIds',
        'setTrackExcludedFromTaste',
        'getTrackCredits',
        'getRadioPlaylistId',
        'getFriendsActivity',
        'getWhatsNewFeed',
        'markWhatsNewSeen',
        'getRecentSearches',
        'saveRecentSearch',
        'removeRecentSearch',
        'getSearchSuggestions',
        'LIST_DESCRIPTION',
      ]) {
        expect(content.contains(fn), isTrue, reason: 'Missing $fn in spotify/index.js');
      }
      expect(content.contains("'/playlist/v2/playlist'"), isTrue);
    });

    test('Spotify metadata cartridge matches Rustify locale/home localization', () {
      final content = File('../../cartridges/metadata/spotify/index.js').readAsStringSync();
      expect(content.contains('MARKET_TO_LOCALE'), isTrue);
      expect(
        content.contains('b15801631eddd11480e2ffff75f2e7e68678c3f2fa4e9893829ee6b7dff1ff0b'),
        isTrue,
      );
      expect(content.contains('includeEpisodeContentRatingsV2: true'), isTrue);
      expect(content.contains('https://xpui.app.spotify.com'), isTrue);
      expect(content.contains("'App-Platform': 'Win32_x86_64'"), isTrue);
      expect(content.contains('1.3.14.3042'), isTrue);
      expect(content.contains('getSpotifyLocale()'), isTrue);
      expect(content.contains("getEffectiveMarket() || 'from_token'"), isTrue);
    });
  });
}

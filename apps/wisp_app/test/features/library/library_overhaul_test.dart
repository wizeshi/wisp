// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_item_builder.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/shell/app_shell.dart';
import 'package:wisp/features/navigation/shell/navigation_bar/expanded_library_view.dart';
import 'package:wisp/features/navigation/shell/navigation_bar/widget.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/navigation/views/library/view.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';

GenericSimpleUser _testUser([String id = 'user_1', String name = 'Tester']) =>
    GenericSimpleUser(id: id, source: 'spotify', displayName: name);

GenericPlaylist _makePlaylist({
  required String id,
  required String title,
  bool isPinned = false,
  String ownerId = 'other',
  String ownerName = 'Other',
  List<PlaylistItem>? songs,
}) {
  return GenericPlaylist(
    id: id,
    source: 'spotify',
    title: title,
    thumbnailUrl: '',
    author: _testUser(ownerId, ownerName),
    songs: songs,
    durationSecs: 120,
    total: songs?.length ?? 5,
    isPinned: isPinned,
  );
}

GenericAlbum _makeAlbum({
  required String id,
  required String title,
  bool isPinned = false,
}) {
  return GenericAlbum(
    id: id,
    source: 'spotify',
    title: title,
    thumbnailUrl: '',
    artists: [
      GenericSimpleArtist(
        id: 'art_$id',
        source: 'spotify',
        name: 'Artist $id',
        thumbnailUrl: '',
      ),
    ],
    label: 'Label',
    releaseDate: DateTime(2024, 1, 1),
    explicit: false,
    durationSecs: 180,
    isPinned: isPinned,
  );
}

GenericSimpleArtist _makeSimpleArtist({
  required String id,
  required String name,
  bool isPinned = false,
}) {
  return GenericSimpleArtist(
    id: id,
    source: 'spotify',
    name: name,
    thumbnailUrl: '',
    isPinned: isPinned,
  );
}

class _StubAudioHandler extends ChangeNotifier implements WispAudioHandler {
  @override
  bool get isPlaying => false;

  @override
  GenericSong? get currentTrack => null;

  @override
  PlaybackContext? get playbackContext => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCartridge extends Fake implements MetadataCartridge {
  @override
  String get cartridgeId => 'spotify';

  @override
  String get name => 'Spotify';

  @override
  Set<MetadataCapability> get capabilities => const {
    MetadataCapability.library,
  };
}

class _FakeMetadataManager extends MetadataManager {
  bool shouldFailPin = false;
  final List<String> pinnedUris = [];
  final List<String> unpinnedUris = [];
  GenericLibrary? libraryToReturn;
  Completer<GenericLibrary?>? libraryCompleter;
  final Map<String, GenericPlaylist> playlistInfos = {};
  int evictCount = 0;

  @override
  bool get hasEnabledCartridges => true;

  @override
  List<MetadataCartridge> getCartridgesWithCapability(
    MetadataCapability capability,
  ) => [_FakeCartridge()];

  @override
  bool isAuthenticatedFor({String? cartridgeId, String? source}) => true;

  @override
  String? userIdFor(String? cartridgeId) => 'user_1';

  @override
  String? userDisplayNameFor(String? cartridgeId) => 'Tester';

  @override
  bool hasCapability(
    MetadataCapability capability, {
    String? cartridgeId,
    String? source,
  }) =>
      true;

  @override
  bool get isAuthenticated => true;

  @override
  bool canWriteTo({
    String? cartridgeId,
    String? source,
    MetadataCapability? requiredCapability,
  }) =>
      true;

  @override
  String? get userDisplayName => 'Tester';

  @override
  String? get userId => 'user_1';

  @override
  Future<void> fetchUserProfile({String? cartridgeId, String? source}) async {}

  @override
  Future<List<PlaylistItem>> getUserSavedTracks({
    int limit = 20,
    int offset = 0,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async =>
      const [];

  @override
  Future<GenericLibrary?> getUserLibrary({
    String? cartridgeId,
    String? source,
    LibrarySortMode sortMode = LibrarySortMode.recent,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (policy == MetadataFetchPolicy.cacheFirst) {
      return libraryToReturn;
    }
    if (libraryCompleter != null) {
      return libraryCompleter!.future;
    }
    return libraryToReturn;
  }

  @override
  Future<GenericPlaylist?> getCachedFullPlaylist(
    String playlistId, {
    String? cartridgeId,
    String? source,
  }) async =>
      null;

  @override
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    int limit = 100,
    int offset = 0,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return playlistInfos[playlistId] ??
        _makePlaylist(id: playlistId, title: 'Hydrated $playlistId');
  }

  @override
  Future<void> pinLibraryItem({
    required String uri,
    String? cartridgeId,
    String? source,
  }) async {
    if (shouldFailPin) throw Exception('Pin error');
    pinnedUris.add(uri);
  }

  @override
  Future<void> unpinLibraryItem({
    required String uri,
    String? cartridgeId,
    String? source,
  }) async {
    if (shouldFailPin) throw Exception('Unpin error');
    unpinnedUris.add(uri);
  }

  @override
  Future<void> evictLibraryCache({String? cartridgeId, String? source}) async {
    evictCount++;
  }
}

Widget _wrapWithProviders({
  required MetadataManager metadataManager,
  required LibraryState libraryState,
  required LibraryFolderState folderState,
  required LocalPlaylistState localPlaylistState,
  required WispAudioHandler audioHandler,
  required PreferencesProvider preferencesProvider,
  required Widget child,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<MetadataManager>.value(value: metadataManager),
      ChangeNotifierProvider<LibraryState>.value(value: libraryState),
      ChangeNotifierProvider<LibraryFolderState>.value(value: folderState),
      ChangeNotifierProvider<LocalPlaylistState>.value(
        value: localPlaylistState,
      ),
      ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
      ChangeNotifierProvider<PreferencesProvider>.value(
        value: preferencesProvider,
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(appStyle: AppStyle.Spotify),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Provider.debugCheckInvalidValueType = null;
    ConnectivityService.instance.setMockOnline(true);
  });

  group('GenericLibrary JSON deserialization & pinning', () {
    test('preserves is_pinned across wrapped and cached all_organized items', () {
      final rawJson = <String, dynamic>{
        'saved_albums': [
          _makeAlbum(id: 'alb1', title: 'Pinned Album', isPinned: true).toJson(),
        ],
        'saved_playlists': [
          _makePlaylist(id: 'pl1', title: 'Pinned Playlist', isPinned: true)
              .toJson(),
        ],
        'saved_artists': [
          GenericArtist(
            id: 'art1',
            source: 'spotify',
            name: 'Pinned Artist',
            thumbnailUrl: '',
            followers: 100,
            topSongs: const [],
            albums: const [],
            isPinned: true,
          ).toJson(),
        ],
        'all_organized': [
          {
            '__wispType': 'GenericPlaylist',
            'data': _makePlaylist(
              id: 'pl1',
              title: 'Pinned Playlist',
              isPinned: true,
            ).toJson(),
          },
          {
            '__wispType': 'GenericSimpleAlbum',
            'data': GenericSimpleAlbum(
              id: 'alb1',
              source: 'spotify',
              title: 'Pinned Album',
              thumbnailUrl: '',
              artists: [_makeSimpleArtist(id: 'a1', name: 'Someone')],
              label: 'Label',
              releaseDate: DateTime(2024, 1, 1),
              isPinned: true,
            ).toJson(),
          },
          {
            '__wispType': 'GenericSimpleArtist',
            'data': _makeSimpleArtist(
              id: 'art1',
              name: 'Pinned Artist',
              isPinned: true,
            ).toJson(),
          },
          {
            '__typename': 'Folder',
            'id': 'spotify:folder:f1',
            'uri': 'spotify:folder:f1',
            'name': 'Pinned Folder',
            'is_pinned': true,
          },
        ],
      };

      final parsed = GenericLibrary.fromJson(rawJson);
      expect(parsed.saved_albums.single.isPinned, isTrue);
      expect(parsed.saved_playlists.single.isPinned, isTrue);
      expect(parsed.saved_artists.single.isPinned, isTrue);
      expect(parsed.all_organized, hasLength(4));
      expect((parsed.all_organized![0] as GenericPlaylist).isPinned, isTrue);
      expect((parsed.all_organized![1] as GenericSimpleAlbum).isPinned, isTrue);
      expect(
        (parsed.all_organized![2] as GenericSimpleArtist).isPinned,
        isTrue,
      );
      expect(
        (parsed.all_organized![3] as Map<String, dynamic>)['is_pinned'],
        isTrue,
      );

      final roundTripped = GenericLibrary.fromJson(parsed.toJson());
      expect(
        (roundTripped.all_organized![0] as GenericPlaylist).isPinned,
        isTrue,
      );
      expect(
        (roundTripped.all_organized![1] as GenericSimpleAlbum).isPinned,
        isTrue,
      );
      expect(
        (roundTripped.all_organized![2] as GenericSimpleArtist).isPinned,
        isTrue,
      );
    });
  });

  group('buildLibraryDisplayEntries ordering & pinning', () {
    test(
      'keeps Liked Songs first and places pinned items before unpinned without forcing folders above playlists',
      () async {
        final libraryState = LibraryState();
        final folderState = LibraryFolderState();
        addTearDown(libraryState.dispose);
        addTearDown(folderState.dispose);

        final liked = _makePlaylist(
          id: likedSongsPlaylistId,
          title: 'Liked Songs',
        );
        final unpinnedFolder = PlaylistFolder(
          id: 'folder_unpinned',
          title: 'A Unpinned Folder',
          createdAt: DateTime(2025, 1, 1),
          isPinned: false,
        );
        final pinnedFolder = PlaylistFolder(
          id: 'folder_pinned',
          title: 'Pinned Folder',
          createdAt: DateTime(2025, 1, 1),
          isPinned: true,
        );
        await folderState.importRemoteFolders([unpinnedFolder, pinnedFolder]);

        final pinnedPl = _makePlaylist(
          id: 'pl_pinned',
          title: 'Z Pinned Playlist',
          isPinned: true,
        );
        final unpinnedPl = _makePlaylist(
          id: 'pl_unpinned',
          title: 'B Unpinned Playlist',
          isPinned: false,
        );
        final pinnedAlbum = _makeAlbum(
          id: 'alb_pinned',
          title: 'Pinned Album',
          isPinned: true,
        );
        final unpinnedAlbum = _makeAlbum(
          id: 'alb_unpinned',
          title: 'Unpinned Album',
          isPinned: false,
        );
        final pinnedArtist = _makeSimpleArtist(
          id: 'art_pinned',
          name: 'Pinned Artist',
          isPinned: true,
        );

        libraryState.setLibrary(
          playlists: [liked, unpinnedPl, pinnedPl],
          albums: [unpinnedAlbum, pinnedAlbum],
          artists: [pinnedArtist],
          allOrganized: [
            unpinnedPl,
            unpinnedFolder,
            pinnedPl,
            pinnedFolder,
            pinnedAlbum,
            pinnedArtist,
            unpinnedAlbum,
          ],
        );

        final allEntries = buildLibraryDisplayEntries(
          library: libraryState,
          folderState: folderState,
          view: LibraryView.all,
        );

        final titles = allEntries.map((e) => libraryItemTitle(e.item)).toList();
        expect(titles.first, 'Liked Songs');
        // Pinned items in provider order (Playlist -> Folder -> Album -> Artist)
        expect(titles.sublist(1, 5), [
          'Z Pinned Playlist',
          'Pinned Folder',
          'Pinned Album',
          'Pinned Artist',
        ]);
        // Unpinned Playlist stays ahead of Unpinned Folder per allOrganized order
        expect(titles.sublist(5), [
          'B Unpinned Playlist',
          'A Unpinned Folder',
          'Unpinned Album',
        ]);

        // Alphabetical sort keeps pinned group pinned and sorts unpinned items A-Z
        await folderState.setSortMode(LibrarySortMode.alphabetical);
        final alphaEntries = buildLibraryDisplayEntries(
          library: libraryState,
          folderState: folderState,
          view: LibraryView.all,
        );
        final alphaTitles =
            alphaEntries.map((e) => libraryItemTitle(e.item)).toList();
        expect(alphaTitles.first, 'Liked Songs');
        expect(alphaTitles.sublist(1, 5), [
          'Z Pinned Playlist',
          'Pinned Folder',
          'Pinned Album',
          'Pinned Artist',
        ]);
        expect(alphaTitles.sublist(5), [
          'A Unpinned Folder',
          'B Unpinned Playlist',
          'Unpinned Album',
        ]);
      },
    );
  });

  group('LibraryState pinning, rollback, and hydration preservation', () {
    test('optimistically toggles pin for playlist, album, artist and reverts on error', () async {
      final metadata = _FakeMetadataManager();
      final folderState = LibraryFolderState();
      final localPlaylistState = LocalPlaylistState();
      final libraryState = LibraryState();
      libraryState.bind(
        metadataManager: metadata,
        localPlaylistState: localPlaylistState,
        folderState: folderState,
      );
      addTearDown(libraryState.dispose);
      addTearDown(folderState.dispose);
      addTearDown(localPlaylistState.dispose);
      addTearDown(metadata.dispose);

      await Future<void>.delayed(const Duration(milliseconds: 30));

      final pl = _makePlaylist(id: 'pl_1', title: 'My Mix');
      final alb = _makeAlbum(id: 'alb_1', title: 'Cool Album');
      final art = _makeSimpleArtist(id: 'art_1', name: 'Cool Artist');

      libraryState.setLibrary(
        playlists: [pl],
        albums: [alb],
        artists: [art],
        allOrganized: [pl, alb, art],
      );

      expect(await libraryState.togglePlaylistPin(pl), isTrue);
      expect(libraryState.playlists.single.isPinned, isTrue);
      expect(
        (libraryState.allOrganized![0] as GenericPlaylist).isPinned,
        isTrue,
      );
      expect(metadata.pinnedUris, contains('spotify:playlist:pl_1'));

      expect(await libraryState.toggleAlbumPin(alb), isTrue);
      expect(libraryState.albums.single.isPinned, isTrue);
      expect((libraryState.allOrganized![1] as GenericAlbum).isPinned, isTrue);
      expect(metadata.pinnedUris, contains('spotify:album:alb_1'));

      expect(await libraryState.toggleArtistPin(art), isTrue);
      expect(libraryState.artists.single.isPinned, isTrue);
      expect(
        (libraryState.allOrganized![2] as GenericSimpleArtist).isPinned,
        isTrue,
      );
      expect(metadata.pinnedUris, contains('spotify:artist:art_1'));

      // Error reverts state cleanly
      metadata.shouldFailPin = true;
      expect(
        await libraryState.togglePlaylistPin(libraryState.playlists.single),
        isFalse,
      );
      expect(libraryState.playlists.single.isPinned, isTrue);

      expect(
        await libraryState.toggleAlbumPin(libraryState.albums.single),
        isFalse,
      );
      expect(libraryState.albums.single.isPinned, isTrue);

      expect(
        await libraryState.toggleArtistPin(libraryState.artists.single),
        isFalse,
      );
      expect(libraryState.artists.single.isPinned, isTrue);

      // Non-Spotify items build source-prefixed URIs dynamically
      metadata.shouldFailPin = false;
      final qobuzPl = GenericPlaylist(
        id: 'qp_99',
        source: 'qobuz',
        title: 'Qobuz Favorites',
        thumbnailUrl: '',
        author: GenericSimpleUser(
          id: 'qu1',
          source: 'qobuz',
          displayName: 'User',
        ),
        durationSecs: 0,
      );
      expect(await libraryState.togglePlaylistPin(qobuzPl), isTrue);
      expect(metadata.pinnedUris, contains('qobuz:playlist:qp_99'));
      await Future<void>.delayed(Duration.zero);
    });

    test('editable playlist hydration preserves isPinned true from libraryV3', () async {
      final metadata = _FakeMetadataManager();
      final folderState = LibraryFolderState();
      final localPlaylistState = LocalPlaylistState();
      final libraryState = LibraryState();
      libraryState.bind(
        metadataManager: metadata,
        localPlaylistState: localPlaylistState,
        folderState: folderState,
      );
      addTearDown(libraryState.dispose);
      addTearDown(folderState.dispose);
      addTearDown(localPlaylistState.dispose);
      addTearDown(metadata.dispose);

      final ownedPinned = _makePlaylist(
        id: 'owned_1',
        title: 'Owned Pinned',
        isPinned: true,
        ownerId: 'user_1',
        ownerName: 'Tester',
      );
      final song = PlaylistItem(
        id: 'trk_1',
        source: 'spotify',
        title: 'Track 1',
        artists: [_makeSimpleArtist(id: 'a1', name: 'Artist 1')],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 100,
        addedAt: DateTime(2025, 1, 1),
        trackNumber: 1,
      );
      metadata.libraryToReturn = GenericLibrary(
        saved_albums: const [],
        saved_playlists: [ownedPinned],
        saved_artists: const [],
        all_organized: [ownedPinned],
      );
      // Simulated getPlaylistInfo response lacks is_pinned (defaults false)
      metadata.playlistInfos['owned_1'] = _makePlaylist(
        id: 'owned_1',
        title: 'Owned Pinned',
        isPinned: false,
        ownerId: 'user_1',
        ownerName: 'Tester',
        songs: [song],
      );

      await libraryState.loadLibrary();
      // Let background _hydrateEditablePlaylistTracks finish
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final hydrated = libraryState.playlists.firstWhere(
        (p) => p.id == 'owned_1',
      );
      expect(hydrated.isPinned, isTrue);
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('Library UI & Sidebar overhaul widgets', () {
    testWidgets(
      'LibraryTabView defaults to All, uses toggleable pills without counts, has no mobile drag handle, updates live on pin, and shows refresh bar over cached items',
      (tester) async {
        final metadata = _FakeMetadataManager();
        final folderState = LibraryFolderState();
        final libraryState = LibraryState();
        final localPlaylistState = LocalPlaylistState();
        final audioHandler = _StubAudioHandler();
        final preferences = PreferencesProvider();
        libraryState.bind(
          metadataManager: metadata,
          localPlaylistState: localPlaylistState,
          folderState: folderState,
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );

        addTearDown(metadata.dispose);
        addTearDown(folderState.dispose);
        addTearDown(libraryState.dispose);
        addTearDown(localPlaylistState.dispose);
        addTearDown(audioHandler.dispose);
        addTearDown(preferences.dispose);

        final p1 = _makePlaylist(id: 'p1', title: 'Alpha Mix');
        final p2 = _makePlaylist(id: 'p2', title: 'Beta Mix');
        final alb = _makeAlbum(id: 'alb1', title: 'Saved Record');
        final art = _makeSimpleArtist(id: 'art1', name: 'Followed Band');

        metadata.libraryToReturn = GenericLibrary(
          saved_albums: [alb],
          saved_playlists: [p1, p2],
          saved_artists: [
            GenericArtist(
              id: art.id,
              source: art.source,
              name: art.name,
              thumbnailUrl: art.thumbnailUrl,
              followers: 10,
              topSongs: const [],
              albums: const [],
            ),
          ],
          all_organized: [p1, p2, alb, art],
        );
        libraryState.setLibrary(
          playlists: [p1, p2],
          albums: [alb],
          artists: [art],
          allOrganized: [p1, p2, alb, art],
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            metadataManager: metadata,
            libraryState: libraryState,
            folderState: folderState,
            localPlaylistState: localPlaylistState,
            audioHandler: audioHandler,
            preferencesProvider: preferences,
            child: const LibraryTabView(),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final tabState = tester.state<LibraryTabViewState>(
          find.byType(LibraryTabView),
        );
        expect(tabState.selectedTab, LibraryView.all);

        // Pills show without counts and all items are rendered in All view
        expect(find.text('Playlists'), findsOneWidget);
        expect(find.text('Albums'), findsOneWidget);
        expect(find.text('Artists'), findsOneWidget);
        expect(find.textContaining('('), findsNothing);
        expect(find.text('Alpha Mix'), findsOneWidget);
        expect(find.text('Saved Record'), findsOneWidget);
        expect(find.text('Followed Band'), findsOneWidget);

        // No drag toggle button anywhere
        expect(find.byIcon(Icons.drag_handle), findsNothing);

        // Toggle Albums pill on, then tap again to return to All
        await tester.tap(find.text('Albums'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tabState.selectedTab, LibraryView.albums);
        expect(find.text('Saved Record'), findsOneWidget);
        expect(find.text('Alpha Mix'), findsNothing);

        await tester.tap(find.text('Albums'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tabState.selectedTab, LibraryView.all);
        expect(find.text('Alpha Mix'), findsOneWidget);
        expect(find.text('Saved Record'), findsOneWidget);

        // Pin Beta Mix live -> moves above Alpha Mix in rendered list
        await tester.runAsync(() => libraryState.togglePlaylistPin(p2));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final alphaTop = tester.getTopLeft(find.text('Alpha Mix')).dy;
        final betaTop = tester.getTopLeft(find.text('Beta Mix')).dy;
        expect(betaTop, lessThan(alphaTop));

        // Background refresh keeps cached items visible and shows LinearProgressIndicator
        metadata.libraryCompleter = Completer<GenericLibrary?>();
        late Future<void> refreshFuture;
        await tester.runAsync(() async {
          refreshFuture = libraryState.loadLibrary(
            policy: MetadataFetchPolicy.refreshAlways,
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.text('Beta Mix'), findsOneWidget);

        await tester.runAsync(() async {
          metadata.libraryCompleter!.complete(metadata.libraryToReturn);
          await refreshFuture;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(LinearProgressIndicator), findsNothing);
      },
    );

    testWidgets(
      'WispNavigation desktop sidebar omits type headers, shows all items, and exposes Expand button to the right of Create',
      (tester) async {
        final metadata = _FakeMetadataManager();
        final folderState = LibraryFolderState();
        final libraryState = LibraryState();
        final localPlaylistState = LocalPlaylistState();
        final audioHandler = _StubAudioHandler();
        final preferences = PreferencesProvider();
        libraryState.bind(
          metadataManager: metadata,
          localPlaylistState: localPlaylistState,
          folderState: folderState,
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );

        addTearDown(metadata.dispose);
        addTearDown(folderState.dispose);
        addTearDown(libraryState.dispose);
        addTearDown(localPlaylistState.dispose);
        addTearDown(audioHandler.dispose);
        addTearDown(preferences.dispose);

        final pl = _makePlaylist(id: 'pl1', title: 'Sidebar Playlist');
        final alb = _makeAlbum(id: 'alb1', title: 'Sidebar Album');
        metadata.libraryToReturn = GenericLibrary(
          saved_albums: [alb],
          saved_playlists: [pl],
          saved_artists: const [],
          all_organized: [pl, alb],
        );
        libraryState.setLibrary(
          playlists: [pl],
          albums: [alb],
          artists: const [],
          allOrganized: [pl, alb],
        );

        var expandTapped = false;
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapWithProviders(
            metadataManager: metadata,
            libraryState: libraryState,
            folderState: folderState,
            localPlaylistState: localPlaylistState,
            audioHandler: audioHandler,
            preferencesProvider: preferences,
            child: WispNavigation(
              selectedIndex: 0,
              onDestinationSelected: (_) {},
              onToggleExpanded: () => expandTapped = true,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Normal desktop sidebar always shows all library items and omits type pills
        expect(find.text('Sidebar Playlist'), findsOneWidget);
        expect(find.text('Sidebar Album'), findsOneWidget);
        expect(find.text('Playlists'), findsNothing);
        expect(find.text('Albums'), findsNothing);
        expect(find.text('Artists'), findsNothing);
        expect(find.byIcon(Icons.refresh), findsNothing);

        // Expand button sits to the right of Create and triggers callback
        final createRect = tester.getRect(find.text('Create'));
        final expandFinder = find.byIcon(Icons.open_in_full);
        expect(expandFinder, findsOneWidget);
        final expandRect = tester.getRect(expandFinder);
        expect(expandRect.left, greaterThan(createRect.right));

        await tester.tap(expandFinder);
        await tester.pump();
        expect(expandTapped, isTrue);
      },
    );

    test(
      'buildExpandedLibraryEntries keeps folders collapsed at top level, searches folder contents, and supports folder drill-in',
      () async {
        final libraryState = LibraryState();
        final folderState = LibraryFolderState();
        addTearDown(libraryState.dispose);
        addTearDown(folderState.dispose);

        final folder = PlaylistFolder(
          id: 'folder_work',
          title: 'Work',
          createdAt: DateTime(2025, 1, 1),
        );
        await folderState.importRemoteFolders([folder]);

        final childPl = _makePlaylist(
          id: 'pl_focus',
          title: 'Deep Focus Beats',
          ownerName: 'Daft Studio',
        );
        final rootPl = _makePlaylist(
          id: 'pl_chill',
          title: 'Evening Chill',
          isPinned: true,
        );
        final album = _makeAlbum(id: 'alb_1', title: 'Discovery');
        await folderState.assignPlaylistToFolder(childPl.id, folder.id);

        libraryState.setLibrary(
          playlists: [rootPl, childPl],
          albums: [album],
          artists: const [],
          allOrganized: [folder, childPl, rootPl, album],
        );

        final topLevel = buildExpandedLibraryEntries(
          library: libraryState,
          folderState: folderState,
          view: LibraryView.all,
        );
        expect(
          topLevel.map((e) => libraryItemTitle(e.item)).toList(),
          ['Evening Chill', 'Work', 'Discovery'],
        );

        // Top-level search finds playlist inside folder by title or author
        final searchResults = buildExpandedLibraryEntries(
          library: libraryState,
          folderState: folderState,
          view: LibraryView.all,
          searchQuery: 'Deep Focus',
        );
        expect(
          searchResults.map((e) => libraryItemTitle(e.item)).toList(),
          ['Deep Focus Beats'],
        );

        // Drilling into folder shows only that folder's playlists
        final inFolder = buildExpandedLibraryEntries(
          library: libraryState,
          folderState: folderState,
          view: LibraryView.all,
          activeFolderId: folder.id,
        );
        expect(
          inFolder.map((e) => libraryItemTitle(e.item)).toList(),
          ['Deep Focus Beats'],
        );
      },
    );

    testWidgets(
      'ExpandedLibraryView renders type pills, search bar with folder hint, sort button with icon+text, pin badges, folder drill-in, and collapse button',
      (tester) async {
        final folder = PlaylistFolder(
          id: 'folder_vibes',
          title: 'Road Trips',
          createdAt: DateTime(2025, 1, 1),
        );
        final childPl = _makePlaylist(
          id: 'pl_route66',
          title: 'Route 66',
        );
        final pinnedPl = _makePlaylist(
          id: 'pl_pinned',
          title: 'Pinned Gold',
          isPinned: true,
        );
        final alb = _makeAlbum(id: 'alb1', title: 'Midnight Train');

        final metadata = _FakeMetadataManager()
          ..libraryToReturn = GenericLibrary(
            saved_albums: [alb],
            saved_playlists: [pinnedPl, childPl],
            saved_artists: const [],
            all_organized: [folder, childPl, pinnedPl, alb],
            folderAssignments: {childPl.id: folder.id},
          );
        final folderState = LibraryFolderState();
        final libraryState = LibraryState();
        final localPlaylistState = LocalPlaylistState();
        final audioHandler = _StubAudioHandler();
        final preferences = PreferencesProvider();
        await folderState.importRemoteFolders([folder]);
        libraryState.bind(
          metadataManager: metadata,
          localPlaylistState: localPlaylistState,
          folderState: folderState,
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await folderState.assignPlaylistToFolder(childPl.id, folder.id);

        addTearDown(metadata.dispose);
        addTearDown(folderState.dispose);
        addTearDown(libraryState.dispose);
        addTearDown(localPlaylistState.dispose);
        addTearDown(audioHandler.dispose);
        addTearDown(preferences.dispose);

        libraryState.setLibrary(
          playlists: [pinnedPl, childPl],
          albums: [alb],
          artists: const [],
          allOrganized: [folder, childPl, pinnedPl, alb],
        );

        var selectedView = LibraryView.all;
        var collapsed = false;
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setHostState) {
              return _wrapWithProviders(
                metadataManager: metadata,
                libraryState: libraryState,
                folderState: folderState,
                localPlaylistState: localPlaylistState,
                audioHandler: audioHandler,
                preferencesProvider: preferences,
                child: ExpandedLibraryView(
                  selectedView: selectedView,
                  onViewChanged: (v) => setHostState(() => selectedView = v),
                  onCollapse: () => collapsed = true,
                ),
              );
            },
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Left type pills (no counts), right search bar, sort icon + text, refresh, create, collapse
        expect(find.text('Playlists'), findsOneWidget);
        expect(find.text('Albums'), findsOneWidget);
        expect(find.text('Artists'), findsOneWidget);
        expect(find.textContaining('('), findsNothing);
        expect(find.text('Search in Your Library'), findsOneWidget);
        expect(find.text('Recent'), findsOneWidget);
        expect(find.byIcon(Icons.sort), findsOneWidget);
        expect(find.byIcon(Icons.refresh), findsOneWidget);
        expect(find.byIcon(Icons.close_fullscreen), findsOneWidget);
        expect(find.byIcon(Icons.push_pin), findsOneWidget);

        // Collapse button sits to the right of Create
        final createRect = tester.getRect(find.text('Create'));
        final collapseRect = tester.getRect(find.byIcon(Icons.close_fullscreen));
        expect(collapseRect.left, greaterThan(createRect.right));

        // Type pills filter grid cleanly and toggle back to All
        await tester.tap(find.text('Albums'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(selectedView, LibraryView.albums);
        expect(find.text('Midnight Train'), findsOneWidget);
        expect(find.text('Pinned Gold'), findsNothing);

        await tester.tap(find.text('Albums'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(selectedView, LibraryView.all);
        expect(find.text('Road Trips'), findsOneWidget);

        // Top-level search finds playlist inside folder
        await tester.enterText(find.byType(TextField), 'Route 66');
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(PlaylistCard),
            matching: find.text('Route 66'),
          ),
          findsOneWidget,
        );
        expect(find.text('Pinned Gold'), findsNothing);

        await tester.enterText(find.byType(TextField), '');
        await tester.pump();

        // Click folder card to drill in and update search hint
        await tester.tap(find.text('Road Trips'), warnIfMissed: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Search in Road Trips'), findsOneWidget);
        expect(find.text('Route 66'), findsOneWidget);
        expect(find.text('Midnight Train'), findsNothing);
        expect(find.byIcon(Icons.arrow_back), findsOneWidget);

        // Back button returns to root library
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Search in Your Library'), findsOneWidget);

        // Collapse button calls callback
        await tester.tap(find.byIcon(Icons.close_fullscreen));
        await tester.pump();
        expect(collapsed, isTrue);
      },
    );

    test('NavigationState auto-collapses leftSidebarExpanded on tab navigation', () async {
      final navState = NavigationState();
      addTearDown(navState.dispose);
      await Future<void>.delayed(Duration.zero);

      navState.setLeftSidebarExpanded(true);
      expect(navState.leftSidebarExpanded, isTrue);

      navState.setNavIndex(1);
      expect(navState.leftSidebarExpanded, isFalse);

      navState.setLeftSidebarExpanded(true);
      navState.setNavIndex(1);
      expect(navState.leftSidebarExpanded, isFalse);
    });

    testWidgets(
      'DesktopLibraryExpandHost smoothly animates between normal split and expanded grid view',
      (tester) async {
        var isExpanded = false;
        late StateSetter hostSetState;

        await tester.binding.setSurfaceSize(const Size(1000, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  hostSetState = setState;
                  return DesktopLibraryExpandHost(
                    isExpanded: isExpanded,
                    leftSidebarWidth: 240,
                    normalChild: const SizedBox.expand(
                      child: Center(child: Text('Normal Split Content')),
                    ),
                    expandedBuilder: (_) => const ColoredBox(
                      color: Colors.black,
                      child: Center(child: Text('Expanded Grid Content')),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        // At rest collapsed: normal child rendered, expanded child unmounted
        expect(find.text('Normal Split Content'), findsOneWidget);
        expect(find.text('Expanded Grid Content'), findsNothing);

        // Trigger expand and inspect mid-animation overlay width
        hostSetState(() => isExpanded = true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));

        final expandedFinder = find.text('Expanded Grid Content');
        expect(expandedFinder, findsOneWidget);
        final midClip = tester.renderObject<RenderBox>(
          find.ancestor(
            of: expandedFinder,
            matching: find.byType(ClipRect),
          ).first,
        );
        expect(midClip.size.width, greaterThan(240));
        expect(midClip.size.width, lessThan(1000));

        // Finish expanding -> fills 1000px and offstages normal child
        await tester.pump(const Duration(milliseconds: 220));
        final fullClip = tester.renderObject<RenderBox>(
          find.ancestor(
            of: expandedFinder,
            matching: find.byType(ClipRect),
          ).first,
        );
        expect(fullClip.size.width, closeTo(1000, 0.5));
        expect(find.text('Normal Split Content'), findsNothing);

        // Trigger collapse and verify normal child restores & expanded unmounts
        hostSetState(() => isExpanded = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Normal Split Content'), findsOneWidget);
        expect(expandedFinder, findsOneWidget);

        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Normal Split Content'), findsOneWidget);
        expect(find.text('Expanded Grid Content'), findsNothing);
      },
    );
  });
}

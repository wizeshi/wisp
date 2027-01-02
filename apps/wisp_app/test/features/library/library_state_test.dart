// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LibraryFolderState and folderAssignments tests', () {
    test('syncRemoteAssignments maps remote playlists to their respective folders', () async {
      final folderState = LibraryFolderState();
      await folderState.importRemoteFolders([
        PlaylistFolder(
          id: 'spotify:user:test:folder:fdf9854d31e84f14',
          title: 'Moods',
          createdAt: DateTime.now(),
        ),
      ]);

      final playlist1 = GenericPlaylist(
        id: 'pl_1',
        title: 'Study',
        source: 'spotify',
        thumbnailUrl: '',
        durationSecs: 100,
        author: GenericSimpleUser(id: 'author_1', source: 'spotify', displayName: 'Tester'),
      );
      final playlist2 = GenericPlaylist(
        id: 'pl_2',
        title: 'Chill',
        source: 'spotify',
        thumbnailUrl: '',
        durationSecs: 200,
        author: GenericSimpleUser(id: 'author_1', source: 'spotify', displayName: 'Tester'),
      );

      final assignments = {
        'pl_1': 'spotify:user:test:folder:fdf9854d31e84f14',
      };
      final remotePlaylistIds = {'pl_1', 'pl_2'};

      await folderState.syncRemoteAssignments(
        remoteAssignments: assignments,
        remotePlaylistIds: remotePlaylistIds,
      );

      expect(
        folderState.folderIdForPlaylist('pl_1'),
        equals('spotify:user:test:folder:fdf9854d31e84f14'),
      );
      expect(folderState.folderIdForPlaylist('pl_2'), isNull);

      final groups = folderState.buildPlaylistGroups([playlist1, playlist2]);
      expect(groups.folders.length, equals(1));
      expect(groups.folders.first.playlists.length, equals(1));
      expect(groups.folders.first.playlists.first.id, equals('pl_1'));
      expect(groups.unassigned.length, equals(1));
      expect(groups.unassigned.first.id, equals('pl_2'));
    });

    test('GenericLibrary.fromJson correctly decodes folderAssignments', () {
      final json = {
        'saved_albums': [],
        'saved_playlists': [
          {
            'id': 'pl_1',
            'title': 'Test Playlist',
            'source': 'spotify',
            'thumbnail_url': '',
            'duration_secs': 60,
            'is_pinned': true,
            'author': {'id': 'a', 'source': 'spotify', 'display_name': 'Tester'},
          }
        ],
        'saved_artists': [],
        'folderAssignments': {
          'pl_1': 'spotify:user:test:folder:123',
        },
      };

      final lib = GenericLibrary.fromJson(json);
      expect(lib.folderAssignments, isNotNull);
      expect(lib.folderAssignments!['pl_1'], equals('spotify:user:test:folder:123'));
      expect(lib.saved_playlists.first.isPinned, isTrue);
    });

    test('Pinned playlists and folders stay at the top in sorting', () async {
      final folderState = LibraryFolderState();
      final folder1 = PlaylistFolder(
        id: 'f_1',
        title: 'Z Folder',
        isPinned: false,
        createdAt: DateTime.now(),
      );
      final folder2 = PlaylistFolder(
        id: 'f_2',
        title: 'A Folder (Pinned)',
        isPinned: true,
        createdAt: DateTime.now(),
      );
      await folderState.importRemoteFolders([folder1, folder2]);

      final sortedFolders = folderState.sortFolders({});
      expect(sortedFolders.first.id, equals('f_2'));
      expect(sortedFolders.first.isPinned, isTrue);
      expect(sortedFolders.last.id, equals('f_1'));

      final p1 = GenericPlaylist(
        id: 'p_1',
        title: 'A Unpinned Playlist',
        source: 'spotify',
        thumbnailUrl: '',
        durationSecs: 100,
        isPinned: false,
        author: GenericSimpleUser(id: 'u', source: 'spotify', displayName: 'U'),
      );
      final p2 = GenericPlaylist(
        id: 'p_2',
        title: 'Z Pinned Playlist',
        source: 'spotify',
        thumbnailUrl: '',
        durationSecs: 100,
        isPinned: true,
        author: GenericSimpleUser(id: 'u', source: 'spotify', displayName: 'U'),
      );

      final sortedPlaylists = folderState.sortPlaylists([p1, p2]);
      expect(sortedPlaylists.first.id, equals('p_2'));
      expect(sortedPlaylists.first.isPinned, isTrue);
      expect(sortedPlaylists.last.id, equals('p_1'));
    });

    test('toggleFolderPin updates local pinned state and persists', () async {
      final folderState = LibraryFolderState();
      final folder = PlaylistFolder(
        id: 'test_folder_1',
        title: 'My Folder',
        isPinned: false,
        createdAt: DateTime.now(),
      );
      await folderState.importRemoteFolders([folder]);
      expect(folderState.folders.first.isPinned, isFalse);

      await folderState.toggleFolderPin('test_folder_1');
      expect(folderState.folders.first.isPinned, isTrue);

      await folderState.toggleFolderPin('test_folder_1', pinned: false);
      expect(folderState.folders.first.isPinned, isFalse);
    });

    test('GenericLibrary round-trips saved_shows cleanly', () {
      final show = GenericShow(
        id: 'show_1',
        source: 'spotify',
        title: 'Tech Pod',
        publisher: 'wisp Media',
        thumbnailUrl: 'https://example.com/pod.jpg',
        isPinned: true,
      );
      final lib = GenericLibrary(
        saved_albums: const [],
        saved_playlists: const [],
        saved_artists: const [],
        saved_shows: [show],
      );
      final decoded = GenericLibrary.fromJson(lib.toJson());
      expect(decoded.saved_shows, hasLength(1));
      expect(decoded.saved_shows.first.id, 'show_1');
      expect(decoded.saved_shows.first.publisher, 'wisp Media');
      expect(decoded.saved_shows.first.isPinned, isTrue);
    });

    test('LibraryState normalizes URI-prefixed IDs across library checks and mutators', () {
      final state = LibraryState();
      state.addAlbum(
        GenericAlbum(
          id: 'spotify:album:abc123',
          source: 'spotify',
          title: 'Album',
          thumbnailUrl: '',
          artists: const [],
          label: 'Label',
          releaseDate: DateTime(2025, 1, 1),
          explicit: false,
          songs: const [],
          durationSecs: 0,
        ),
      );
      expect(state.isAlbumSaved('abc123'), isTrue);
      expect(state.isAlbumSaved('spotify:album:abc123'), isTrue);
      state.removeAlbum('abc123');
      expect(state.isAlbumSaved('spotify:album:abc123'), isFalse);

      state.addArtist(
        GenericSimpleArtist(
          id: 'spotify:artist:art9',
          source: 'spotify',
          name: 'Artist',
          thumbnailUrl: '',
        ),
      );
      expect(state.isArtistFollowed('art9'), isTrue);
      state.removeArtist('art9');
      expect(state.isArtistFollowed('spotify:artist:art9'), isFalse);

      state.addShow(
        GenericShow(
          id: 'spotify:show:sh7',
          source: 'spotify',
          title: 'Show',
          publisher: 'Pub',
          thumbnailUrl: '',
        ),
      );
      expect(state.isShowSaved('sh7'), isTrue);
      state.removeShow('sh7');
      expect(state.isShowSaved('spotify:show:sh7'), isFalse);
    });

    test('PlaylistFolder scopes per cartridge and syncPlaylists preserves other cartridge assignments', () async {
      final folderState = LibraryFolderState();
      final spFolder = await folderState.createFolder(
        title: 'Spotify Folder',
        idOverride: 'spotify:user:me:folder:sp1',
        cartridgeId: 'spotify',
      );
      final dzFolder = await folderState.createFolder(
        title: 'Deezer Folder',
        idOverride: 'dz_folder_1',
        cartridgeId: 'deezer',
      );
      await folderState.assignPlaylistToFolder('sp_pl_1', spFolder.id);
      await folderState.assignPlaylistToFolder('dz_pl_1', dzFolder.id);

      expect(
        folderState.foldersForCartridge('spotify').map((f) => f.id).toList(),
        equals([spFolder.id]),
      );
      expect(
        folderState.foldersForCartridge('deezer').map((f) => f.id).toList(),
        equals([dzFolder.id]),
      );

      // Switching to Spotify and syncing only Spotify playlists must NOT drop Deezer assignments.
      folderState.syncPlaylists([
        GenericPlaylist(
          id: 'sp_pl_1',
          title: 'SP Playlist',
          source: 'spotify',
          thumbnailUrl: '',
          durationSecs: 60,
          author: GenericSimpleUser(id: 'u', source: 'spotify', displayName: 'U'),
        ),
      ], cartridgeId: 'spotify');

      expect(folderState.folderIdForPlaylist('sp_pl_1'), equals(spFolder.id));
      expect(folderState.folderIdForPlaylist('dz_pl_1'), equals(dzFolder.id));

      // JSON round-trip preserves cartridge_id
      final decoded = PlaylistFolder.fromJson(spFolder.toJson());
      expect(decoded.cartridgeId, equals('spotify'));
      expect(decoded.belongsToCartridge('SPOTIFY'), isTrue);
      expect(decoded.belongsToCartridge('deezer'), isFalse);

      // Unscoped folder migration stamps spotify prefix and default cartridge ID
      final legacySp = await folderState.createFolder(
        title: 'Legacy SP',
        idOverride: 'spotify:user:me:folder:legacy',
      );
      final legacyLocal = await folderState.createFolder(
        title: 'Legacy Local',
        idOverride: 'folder_legacy_1',
      );
      await folderState.migrateUnscopedFolders('deezer');
      expect(folderState.getFolderById(legacySp.id)?.cartridgeId, equals('spotify'));
      expect(folderState.getFolderById(legacyLocal.id)?.cartridgeId, equals('deezer'));
    });
  });
}

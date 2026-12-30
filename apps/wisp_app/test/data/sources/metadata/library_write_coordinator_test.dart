import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LibraryWriteCoordinator', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('executes local-only playlist create, edit, and delete even when allowWriting is false', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await prefs.setAllowWriting(false);
      final metadata = MetadataManager()..bindPreferences(prefs);
      final library = LibraryState();
      final folders = LibraryFolderState();
      final local = LocalPlaylistState();
      final coordinator = LibraryWriteCoordinator();
      coordinator.bind(
        metadataManager: metadata,
        libraryState: library,
        folderState: folders,
        localPlaylistState: local,
      );

      final createRes = await coordinator.execute(
        const CreatePlaylistMutation(
          name: 'Local Mix',
          description: 'Offline',
          source: 'local',
        ),
      );
      expect(createRes.success, isTrue);
      expect(createRes.createdId, isNotNull);
      final id = createRes.createdId!;
      expect(local.getById(id)?.title, equals('Local Mix'));

      final editRes = await coordinator.execute(
        EditPlaylistMutation(
          playlistId: id,
          source: 'local',
          name: 'Local Mix v2',
          isLocal: true,
          isRemoteBacked: false,
        ),
      );
      expect(editRes.success, isTrue);
      expect(local.getById(id)?.title, equals('Local Mix v2'));

      final deleteRes = await coordinator.execute(
        DeletePlaylistMutation(
          playlistId: id,
          source: 'local',
          isLocal: true,
          isRemoteBacked: false,
        ),
      );
      expect(deleteRes.success, isTrue);
      expect(local.getById(id), isNull);
    });

    test('blocks remote mutations when allowWriting is false', () async {
      final prefs = PreferencesProvider();
      await prefs.setAllowWriting(false);
      final metadata = MetadataManager()..bindPreferences(prefs);
      final coordinator = LibraryWriteCoordinator();
      coordinator.bind(
        metadataManager: metadata,
        libraryState: LibraryState(),
        folderState: LibraryFolderState(),
        localPlaylistState: LocalPlaylistState(),
      );
      final result = await coordinator.execute(
        SavePlaylistMutation(
          playlist: GenericPlaylist(
            id: 'pl1',
            source: 'spotify',
            title: 'Remote PL',
            author: GenericSimpleUser(id: 'u1', source: 'spotify', displayName: 'Someone'),
            thumbnailUrl: '',
            durationSecs: 0,
          ),
          saved: true,
        ),
      );
      expect(result.success, isFalse);
      expect(result.blocked, isTrue);
    });
  });
}

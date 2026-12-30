import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/entity_permissions.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MetadataManager permissions & write gate', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('WriteDisabledException formats clear message', () {
      final ex = WriteDisabledException('save playlist');
      expect(ex.toString(), contains('save playlist'));
    });

    test('allowWriting toggle clears permissionsCache and updates canWriteTo', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await prefs.setAllowWriting(true);
      final manager = MetadataManager()..bindPreferences(prefs);
      manager.permissionsCache.put<PlaylistPermissions>(
        cartridgeId: 'spotify',
        type: 'playlist',
        id: 'p1',
        value: PlaylistPermissions.fromState(isOwner: true, inLibrary: true),
      );
      expect(manager.permissionsCache.length, equals(1));

      await prefs.setAllowWriting(false);
      expect(manager.allowWriting, isFalse);
      expect(manager.canWriteTo(source: 'spotify'), isFalse);
      expect(manager.permissionsCache.length, equals(0));
    });

    test('playlistPermissions returns read-only when no cartridge is active', () async {
      final manager = MetadataManager();
      final perms = await manager.playlistPermissions(
        'p1',
        source: 'unknown_source',
        inLibrary: false,
      );
      expect(perms.canDelete, isFalse);
      expect(perms.canSaveToLibrary, isFalse);
      expect(perms.canChangeCover, isTrue);
    });
  });
}

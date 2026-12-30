import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/library/state/sidebar_hidden_store.dart';
import 'package:wisp/services/audio/blocked_artists_store.dart';
import 'package:wisp/services/audio/sleep_timer_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SleepTimerService', () {
    test('duration start, statusLabel, and cancel', () {
      final service = SleepTimerService.instance;
      service.cancel();
      expect(service.isActive, isFalse);
      expect(service.statusLabel, isNull);

      service.startDuration(const Duration(minutes: 15));
      expect(service.isActive, isTrue);
      expect(service.mode, SleepTimerMode.duration);
      expect(service.statusLabel, isNotNull);

      service.startEndOfTrack();
      expect(service.mode, SleepTimerMode.endOfTrack);
      expect(service.statusLabel, equals('End of track'));

      service.cancel();
      expect(service.isActive, isFalse);
    });
  });

  group('BlockedArtistsStore', () {
    test('block, URI normalization, isTrackBlocked, and unblock', () async {
      final store = BlockedArtistsStore.instance;
      await store.blockArtist('spotify:artist:abc', name: 'Test Artist');
      expect(store.isArtistBlocked('abc'), isTrue);
      expect(store.isArtistBlocked('spotify:artist:abc'), isTrue);

      final track = GenericSong(
        id: 't1',
        source: 'spotify',
        title: 'Track',
        artists: [GenericSimpleArtist(id: 'abc', source: 'spotify', name: 'Test Artist', thumbnailUrl: '')],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 180,
      );
      expect(store.isTrackBlocked(track), isTrue);

      await store.unblockArtist('abc');
      expect(store.isTrackBlocked(track), isFalse);
    });
  });

  group('SidebarHiddenStore', () {
    test('hide, isHidden, unhide, and unhideAll', () async {
      final store = SidebarHiddenStore.instance;
      await store.unhideAll();
      expect(store.hasHiddenItems, isFalse);

      await store.hide(type: 'playlist', id: 'p1', label: 'Hidden PL');
      await store.hide(type: 'folder', id: 'f1', label: 'Hidden Folder');
      expect(store.isHidden(type: 'playlist', id: 'p1'), isTrue);
      expect(store.isHidden(type: 'folder', id: 'f1'), isTrue);
      expect(store.count, equals(2));

      await store.unhideItem(type: 'playlist', id: 'p1');
      expect(store.isHidden(type: 'playlist', id: 'p1'), isFalse);
      expect(store.count, equals(1));

      await store.unhideAll();
      expect(store.hasHiddenItems, isFalse);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/cache/entity_permissions_cache.dart';
import 'package:wisp/data/models/entity_permissions.dart';

void main() {
  group('EntityPermissionsCache', () {
    test('put, get, URI normalization, and TTL expiry', () {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final cache = EntityPermissionsCache(
        defaultTtl: const Duration(seconds: 60),
        clock: () => now,
      );

      final perms = PlaylistPermissions.fromState(
        isOwner: true,
        inLibrary: true,
      );
      cache.put<PlaylistPermissions>(
        cartridgeId: 'spotify',
        type: 'playlist',
        id: 'spotify:playlist:abc123',
        value: perms,
      );

      expect(
        cache.get<PlaylistPermissions>(
          cartridgeId: 'spotify',
          type: 'playlist',
          id: 'abc123',
        )?.canDelete,
        isTrue,
      );

      now = now.add(const Duration(seconds: 61));
      expect(
        cache.get<PlaylistPermissions>(
          cartridgeId: 'spotify',
          type: 'playlist',
          id: 'abc123',
        ),
        isNull,
      );
    });

    test('invalidate removes exact key and sub-keys, invalidateCartridge clears scope', () {
      final cache = EntityPermissionsCache();
      cache.put<TrackPermissions>(
        cartridgeId: 'spotify',
        type: 'track',
        id: 't1',
        value: const TrackPermissions(canLike: true),
      );
      cache.put<TrackPermissions>(
        cartridgeId: 'spotify',
        type: 'track',
        id: 't1',
        subKey: 'pl1',
        value: const TrackPermissions(canRemoveFromPlaylist: true),
      );
      cache.put<AlbumPermissions>(
        cartridgeId: 'tidal',
        type: 'album',
        id: 'a1',
        value: const AlbumPermissions(canSaveToLibrary: true),
      );

      cache.invalidate(cartridgeId: 'spotify', type: 'track', id: 't1');
      expect(
        cache.get<TrackPermissions>(cartridgeId: 'spotify', type: 'track', id: 't1'),
        isNull,
      );
      expect(
        cache.get<TrackPermissions>(
          cartridgeId: 'spotify',
          type: 'track',
          id: 't1',
          subKey: 'pl1',
        ),
        isNull,
      );
      expect(
        cache.get<AlbumPermissions>(cartridgeId: 'tidal', type: 'album', id: 'a1'),
        isNotNull,
      );

      cache.invalidateCartridge('tidal');
      expect(cache.length, equals(0));
    });
  });
}

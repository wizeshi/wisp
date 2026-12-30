import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/cache/metadata_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('wisp_locale_cache_test_');
    final cacheDir = await Directory('${tempDir.path}/cache').create();
    final supportDir = await Directory('${tempDir.path}/support').create();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async {
            if (call.method == 'getApplicationSupportDirectory') {
              return supportDir.path;
            }
            return cacheDir.path;
          },
        );
    await MetadataCacheStore.instance.clearAll();
  });

  tearDown(() async {
    await MetadataCacheStore.instance.clearAll();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  test('invalidateLocalizedEntries removes localized types and keeps others', () async {
    final store = MetadataCacheStore.instance;
    const ttl = Duration(days: 1);

    await store.writeEntry(
      cartridge: 'spotify',
      type: 'home',
      id: 'home',
      payload: {'sections': {}},
      ttl: ttl,
    );
    await store.writeEntry(
      cartridge: 'spotify',
      type: 'artist',
      id: 'artist_1',
      payload: {'name': 'Test'},
      ttl: ttl,
    );
    await store.writeEntry(
      cartridge: 'spotify',
      type: 'album',
      id: 'album_1',
      payload: {'title': 'Album'},
      ttl: ttl,
    );
    await store.writeEntry(
      cartridge: 'spotify',
      type: 'saved_tracks_all',
      id: 'liked',
      payload: {'items': []},
      ttl: ttl,
    );

    final removed = await store.invalidateLocalizedEntries();
    expect(removed, 3);

    expect(
      await store.readEntry(cartridge: 'spotify', type: 'home', id: 'home'),
      isNull,
    );
    expect(
      await store.readEntry(cartridge: 'spotify', type: 'artist', id: 'artist_1'),
      isNull,
    );
    expect(
      await store.readEntry(cartridge: 'spotify', type: 'album', id: 'album_1'),
      isNull,
    );
    expect(
      await store.readEntry(
        cartridge: 'spotify',
        type: 'saved_tracks_all',
        id: 'liked',
      ),
      isNotNull,
    );
  });
}

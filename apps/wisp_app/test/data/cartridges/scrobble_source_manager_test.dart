// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wisp/data/models/scrobble_models.dart';
import 'package:wisp/data/sources/cartridges/cartridge_package_model.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';

void main() {
  group('CartridgePackage scrobbling metadata', () {
    test('parses supportedSources, capabilities, and sorts after auth', () {
      final scrobbler = CartridgePackage.fromJson({
        'id': 'spotify',
        'name': 'Spotify',
        'version': '1.0.0',
        'type': 'scrobbling',
        'capabilities': ['scrobble', 'presence', 'play_history'],
        'supportedSources': ['spotify'],
      });
      final auth = CartridgePackage.fromJson({
        'id': 'spotify',
        'name': 'Spotify Auth',
        'version': '1.0.0',
        'type': 'auth',
      });

      expect(scrobbler.type, 'scrobbling');
      expect(scrobbler.supportedSources, ['spotify']);
      expect(scrobbler.effectiveCapabilityTier, 3);
      expect(CartridgePackage.comparePackages(auth, scrobbler), lessThan(0));
    });
  });

  group('ScrobbleSourceManager disk discovery', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wisp_scrobble_mgr_');
      ScrobbleSourceManager.instance.resetForTesting();
    });

    tearDown(() async {
      ScrobbleSourceManager.instance.resetForTesting();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('loads valid scrobbling cartridge manifest with capabilities & sources', () async {
      final pkgDir = Directory(p.join(tempDir.path, 'mock_scrobbler'));
      await pkgDir.create(recursive: true);
      await File(p.join(pkgDir.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'id': 'mock_scrobbler',
          'name': 'Mock Scrobbler',
          'version': '1.0.0',
          'type': 'scrobbling',
          'capabilities': ['scrobble', 'now_playing'],
          'supportedSources': ['spotify', 'youtube'],
          'priority': 10,
        }),
      );
      await File(p.join(pkgDir.path, 'index.js')).writeAsString(
        'module.exports = { scrobble: async () => ({ ok: true }) };',
      );

      await ScrobbleSourceManager.instance.loadDiskCartridgesForTesting([tempDir]);
      final loaded = ScrobbleSourceManager.instance.sources['mock_scrobbler'];
      expect(loaded, isNotNull);
      expect(loaded!.name, 'Mock Scrobbler');
      expect(loaded.capabilities, {
        ScrobbleCapability.scrobble,
        ScrobbleCapability.nowPlaying,
      });
      expect(loaded.supportsSource('spotify'), isTrue);
      expect(loaded.supportsSource('youtube'), isTrue);
      expect(loaded.supportsSource('qobuz'), isFalse);
      expect(loaded.supportsNowPlaying, isTrue);
    });
  });
}

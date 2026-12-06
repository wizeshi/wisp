// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/cartridges/js_cartridge_bridge.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Cartridge Bridge Security & Capability Scoping Tests', () {
    final runtime = SharedJsRuntime.instance;

    tearDown(() {
      runtime.unloadCartridge('lyrics_scoped', type: 'lyrics');
      runtime.unloadCartridge('meta_scoped', type: 'metadata');
      runtime.unloadCartridge('audio_scoped', type: 'audio');
    });

    test('denies access to undeclared service vault while permitting declared service', () async {
      await runtime.loadCartridge(
        id: 'lyrics_scoped',
        name: 'Scoped Lyrics',
        type: 'lyrics',
        serviceId: 'genius',
        allowedServices: const {'genius'},
        script: '''
          module.exports = {
            async getLyrics(query) {
              if (query && query.probe === 'forbidden') {
                return await wisp.service.getSession('spotify');
              }
              return { format: 'wlf', version: '1.0', syncType: 'unsynced', lines: [] };
            }
          };
        ''',
      );

      final allowed = await runtime.getLyrics('lyrics_scoped', {'title': 'Ok'});
      expect(allowed?['format'], 'wlf');

      await expectLater(
        () => runtime.getLyrics('lyrics_scoped', {'probe': 'forbidden'}),
        throwsA(
          predicate((e) => e.toString().contains('Permission denied')),
        ),
      );
    });

    test('isolates storage namespaces and capability tokens per type/id cartridge key', () async {
      await runtime.loadCartridge(
        id: 'meta_scoped',
        name: 'Acme Meta',
        type: 'metadata',
        serviceId: 'acme',
        allowedServices: const {'acme'},
        script: '''
          module.exports = {
            async search() { return { tracks: [], artists: [], albums: [], playlists: [] }; }
          };
        ''',
      );
      await runtime.loadCartridge(
        id: 'audio_scoped',
        name: 'Acme Audio',
        type: 'audio',
        serviceId: 'acme',
        allowedServices: const {'acme'},
        script: '''
          module.exports = {
            async searchAudio() { return []; },
            async getStreamUrl() { return { url: 'https://example.com/a.mp3' }; }
          };
        ''',
      );

      final tokenA = JsCartridgeBridge.registerCapabilityPolicy(
        runtime.runtime,
        CartridgeSecurityPolicy(
          cartridgeKey: 'metadata/acme',
          ownServiceId: 'acme',
          allowedServices: const {'acme'},
          storageNamespace: 'metadata/acme',
        ),
      );
      final tokenB = JsCartridgeBridge.registerCapabilityPolicy(
        runtime.runtime,
        CartridgeSecurityPolicy(
          cartridgeKey: 'audio/acme',
          ownServiceId: 'acme',
          allowedServices: const {'acme'},
          storageNamespace: 'audio/acme',
        ),
      );
      expect(tokenA, isNot(equals(tokenB)));
      expect(runtime.isCartridgeLoaded('meta_scoped', type: 'metadata'), isTrue);
      expect(runtime.isCartridgeLoaded('audio_scoped', type: 'audio'), isTrue);
    });
  });
}

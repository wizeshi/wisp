import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/cartridges/js_cartridge_bridge.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SharedJsRuntime Tests', () {
    final runtime = SharedJsRuntime.instance;

    test('Initializes lazily and loads cartridge on demand', () async {
      expect(runtime.isCartridgeLoaded('mock_test_audio'), isFalse);

      const mockScript = '''
        function searchAudio(query) {
          return [
            {
              mediaId: 'test_123',
              title: 'Test Song ' + (query.title || ''),
              artist: 'Test Artist',
              durationSecs: 180
            }
          ];
        }
        function getStreamUrl(mediaId, options) {
          return {
            url: 'https://cdn.example.com/' + mediaId + '.mp3',
            format: 'mp3',
            bitrate: 320
          };
        }
        module.exports = { searchAudio: searchAudio, getStreamUrl: getStreamUrl };
      ''';

      await runtime.loadCartridge(
        id: 'mock_test_audio',
        name: 'Mock Audio',
        script: mockScript,
      );

      expect(runtime.isCartridgeLoaded('mock_test_audio'), isTrue);

      // Search audio via shared runtime
      final searchResult = await runtime.searchAudio('mock_test_audio', {'title': 'Hello'});
      expect(searchResult, isA<List>());
      expect(searchResult.length, equals(1));
      expect(searchResult[0]['mediaId'], equals('test_123'));
      expect(searchResult[0]['title'], equals('Test Song Hello'));

      // Resolve stream URL via shared runtime
      final streamResult = await runtime.getStreamUrl('mock_test_audio', 'test_123', {'preferredQuality': 'high'});
      expect(streamResult, isA<Map>());
      expect(streamResult['url'], equals('https://cdn.example.com/test_123.mp3'));
      expect(streamResult['format'], equals('mp3'));
      expect(streamResult['bitrate'], equals(320));
    });

    test('Isolates multiple cartridges in the same runtime', () async {
      const cartridgeAScript = '''
        function getLyrics(query) {
          return { cartridge: 'A', title: query.title };
        }
        module.exports = { getLyrics: getLyrics };
      ''';

      const cartridgeBScript = '''
        function getLyrics(query) {
          return { cartridge: 'B', title: query.title };
        }
        module.exports = { getLyrics: getLyrics };
      ''';


      await runtime.loadCartridge(id: 'lyrics_a', name: 'Cartridge A', script: cartridgeAScript);
      await runtime.loadCartridge(id: 'lyrics_b', name: 'Cartridge B', script: cartridgeBScript);

      final resA = await runtime.getLyrics('lyrics_a', {'title': 'Song 1'});
      final resB = await runtime.getLyrics('lyrics_b', {'title': 'Song 2'});

      expect(resA!['cartridge'], equals('A'));
      expect(resA['title'], equals('Song 1'));
      expect(resB!['cartridge'], equals('B'));
      expect(resB['title'], equals('Song 2'));
    });

    test('Unloads cartridges cleanly', () {
      expect(runtime.isCartridgeLoaded('lyrics_a', type: 'lyrics'), isTrue);
      runtime.unloadCartridge('lyrics_a', type: 'lyrics');
      expect(runtime.isCartridgeLoaded('lyrics_a', type: 'lyrics'), isFalse);
    });

    test('Allows identical cartridge IDs across different subsystems without collision', () async {
      // Mock metadata cartridge with id 'spotify'
      const mockMetadataScript = '''
        function search(query) {
          return { from: 'metadata_cartridge', query: query };
        }
        module.exports = { search: search };
      ''';

      // Mock auth cartridge with id 'spotify'
      const mockAuthScript = '''
        function getTokens(force) {
          return { from: 'auth_cartridge', tokens: { accessToken: 'secret_tok' } };
        }
        module.exports = { getTokens: getTokens };
      ''';

      await runtime.loadCartridge(
        id: 'spotify',
        name: 'Spotify Metadata',
        script: mockMetadataScript,
        type: 'metadata',
      );

      await runtime.loadCartridge(
        id: 'spotify',
        name: 'Spotify Auth',
        script: mockAuthScript,
        type: 'auth',
      );

      expect(runtime.isCartridgeLoaded('spotify', type: 'metadata'), isTrue);
      expect(runtime.isCartridgeLoaded('spotify', type: 'auth'), isTrue);

      // Metadata call must reach metadata cartridge
      final metaRes = await runtime.invokeMetadata('spotify', 'search', ['hello']);
      expect(metaRes, isA<Map>());
      expect(metaRes['from'], equals('metadata_cartridge'));

      // Auth call must reach auth cartridge and resolve getTokens
      final authRes = await runtime.invokeAuth('spotify', 'getTokens', [false]);
      expect(authRes, isA<Map>());
      expect(authRes['from'], equals('auth_cartridge'));
      expect(authRes['tokens']['accessToken'], equals('secret_tok'));
    });

    test('Loads real Spotify auth cartridge and checks getTokens method', () async {
      final file = File('../../cartridges/auth/spotify/index.js');
      expect(file.existsSync(), isTrue);
      final script = await file.readAsString();
      await runtime.loadCartridge(
        id: 'spotify_real',
        name: 'Spotify Auth Real',
        script: script,
        serviceId: 'spotify',
        type: 'auth',
        permissions: const ['network', 'tcp'],
      );
      expect(runtime.isCartridgeLoaded('spotify_real', type: 'auth'), isTrue);

      // getTokens should execute cleanly without "not a function" error
      final res = await runtime.invokeAuth('spotify_real', 'getTokens', [false]);
      // If unauthenticated, it returns null or throws/logs not authenticated, but NOT "is not a function"
      expect(res, anyOf(isNull, isA<Map>()));
    });

    test('Does not fall back to globalThis[method] on invokeMetadata or invokeAuth', () async {
      const strictMetaScript = '''
        globalThis.secretGlobalFn = function() { return 'leaked'; };
        module.exports = {
          search: function(q) { return { ok: true, q: q }; }
        };
      ''';
      const strictAuthScript = '''
        globalThis.leakedAuthFn = function() { return 'leaked_auth'; };
        module.exports = {
          isAuthenticated: function() { return false; }
        };
      ''';

      await runtime.loadCartridge(
        id: 'strict_meta',
        name: 'Strict Meta',
        script: strictMetaScript,
        type: 'metadata',
      );
      await runtime.loadCartridge(
        id: 'strict_auth',
        name: 'Strict Auth',
        script: strictAuthScript,
        type: 'auth',
      );

      await expectLater(
        runtime.invokeMetadata('strict_meta', 'secretGlobalFn', []),
        throwsException,
      );
      await expectLater(
        runtime.invokeAuth('strict_auth', 'leakedAuthFn', []),
        throwsException,
      );
    });

    test('Scoped wisp.fetch attaches cartridge metadata and scoped console emits cartridge logs', () async {
      const scopedScript = '''
        console.info('hello from scoped console', { ok: true });
        module.exports = {
          search: function() {
            return {
              hasScopedFetch: typeof wisp.fetch === 'function',
              hasConsoleLog: typeof console.log === 'function'
            };
          }
        };
      ''';

      await runtime.loadCartridge(
        id: 'scoped_meta',
        name: 'Scoped Meta Cartridge',
        script: scopedScript,
        type: 'metadata',
      );

      final res = await runtime.invokeMetadata('scoped_meta', 'search', []);
      expect(res, equals({'hasScopedFetch': true, 'hasConsoleLog': true}));
    });

    test('pruneStaleCallbacks evicts expired callbacks and preserves non-expiring ones', () async {
      await runtime.ensureInitialized();
      final rt = runtime.runtime;

      final setupRes = rt.evaluate('''
        globalThis.__test_prune_events = [];
        globalThis.__wisp_register_callback(999991, function(res) {
          globalThis.__test_prune_events.push({ id: 999991, error: res && res.error });
        }, 1000);
        globalThis.__wisp_register_callback(999992, function(res) {
          globalThis.__test_prune_events.push({ id: 999992, error: res && res.error });
        }, 0);
        undefined;
      ''');
      if (rt is QuickJsRuntime2) {
        JSRef.freeRecursive(setupRes.rawResult);
      }

      final futureNow = DateTime.now().millisecondsSinceEpoch + 60000;
      final pruned = JsCartridgeBridge.pruneStaleCallbacks(rt, nowMs: futureNow);
      expect(pruned, equals(1));

      final stateRes = rt.evaluate('''
        (function() {
          var state = {
            events: globalThis.__test_prune_events,
            hasExpired: Boolean(globalThis.__wisp_pending_callbacks[999991]),
            hasExpiredDeadline: Boolean(globalThis.__wisp_pending_callback_deadlines[999991]),
            hasPersistent: Boolean(globalThis.__wisp_pending_callbacks[999992])
          };
          delete globalThis.__test_prune_events;
          delete globalThis.__wisp_pending_callbacks[999992];
          return JSON.stringify(state);
        })();
      ''');
      final decoded = jsonDecode(stateRes.stringResult) as Map<String, dynamic>;
      if (rt is QuickJsRuntime2) {
        JSRef.freeRecursive(stateRes.rawResult);
      }

      expect(decoded['hasExpired'], isFalse);
      expect(decoded['hasExpiredDeadline'], isFalse);
      expect(decoded['hasPersistent'], isTrue);
      final events = decoded['events'] as List<dynamic>;
      expect(events.length, equals(1));
      expect(events[0]['id'], equals(999991));
      expect(events[0]['error'], equals('JS bridge callback timed out'));
    });

    test('__wisp_run_refresh_fn reports missing callback via wisp_service_refresh_done', () async {
      await runtime.ensureInitialized();
      final rt = runtime.runtime;

      final res = rt.evaluate('''
        (function() {
          var sent = [];
          var origSend = globalThis.sendMessage;
          globalThis.sendMessage = function(channel, payload) {
            sent.push({ channel: channel, payload: JSON.parse(payload) });
          };
          try {
            globalThis.__wisp_run_refresh_fn(888888);
          } finally {
            globalThis.sendMessage = origSend;
          }
          return JSON.stringify(sent);
        })();
      ''');
      final sent = jsonDecode(res.stringResult) as List<dynamic>;
      if (rt is QuickJsRuntime2) {
        JSRef.freeRecursive(res.rawResult);
      }

      expect(sent.length, equals(1));
      expect(sent[0]['channel'], equals('wisp_service_refresh_done'));
      expect(sent[0]['payload']['cbId'], equals(888888));
      expect(sent[0]['payload']['error'], equals('Missing refresh callback'));
    });

    test('wisp.net.connect is denied without tcp permission', () async {
      const testScript = '''
        module.exports = {
          login: async function() {
            var err = '';
            try {
              await wisp.net.connect({ host: '127.0.0.1', port: 12345 });
            } catch (e) {
              err = String(e);
            }
            return { err: err };
          }
        };
      ''';

      await runtime.loadCartridge(
        id: 'tcp_denied_test',
        name: 'TCP Denied Test',
        script: testScript,
        type: 'auth',
      );

      final res = await runtime
          .invokeAuth('tcp_denied_test', 'login', [])
          .timeout(const Duration(seconds: 5));
      expect(res, isA<Map>());
      expect((res as Map)['err']?.toString() ?? '', contains('Permission denied'));
    });

    test('wisp.net and wisp.crypto binary helpers work with tcp permission', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((client) {
        client.listen((chunk) {
          client.add(chunk);
        }, onDone: () {
          unawaited(client.close());
        });
      });

      try {
        final port = server.port;
        final testScript = '''
          module.exports = {
            login: async function() {
              var key = new Uint8Array([0x4a, 0x65, 0x66, 0x65]); // "Jefe"
              var msgStr = 'what do ya want for nothing?';
              var msg = new Uint8Array(msgStr.length);
              for (var i = 0; i < msgStr.length; i++) msg[i] = msgStr.charCodeAt(i);
              var mac = await wisp.crypto.hmacSha1Bytes(key, msg);
              var macHex = '';
              for (var j = 0; j < mac.length; j++) {
                macHex += mac[j].toString(16).padStart(2, '0');
              }
              var modHex = await wisp.crypto.modPow('2', 'a', '3e8', 4);

              var sock = await wisp.net.connect({ host: '127.0.0.1', port: $port, timeoutMs: 3000 });
              var payload = new Uint8Array([0xde, 0xad, 0xbe, 0xef, 0x42]);
              var echoedHex = '';
              try {
                await wisp.net.write(sock, payload, { timeoutMs: 3000 });
                var echoed = await wisp.net.readExact(sock, payload.length, { timeoutMs: 3000 });
                for (var k = 0; k < echoed.length; k++) {
                  echoedHex += echoed[k].toString(16).padStart(2, '0');
                }
              } finally {
                await wisp.net.close(sock);
              }
              return { macHex: macHex, modHex: modHex, echoedHex: echoedHex };
            }
          };
        ''';

        await runtime.loadCartridge(
          id: 'tcp_allowed_test',
          name: 'TCP Allowed Test',
          script: testScript,
          type: 'auth',
          permissions: const ['tcp'],
        );

        final res = await runtime
            .invokeAuth('tcp_allowed_test', 'login', [])
            .timeout(const Duration(seconds: 10));
        expect(res, isA<Map>());
        final map = res as Map;
        expect(
          map['macHex'],
          equals('effcdf6ae5eb2fa2d27416d5f184df9c259a7c79'),
        );
        expect(map['modHex'], equals('00000018'));
        expect(map['echoedHex'], equals('deadbeef42'));
      } finally {
        await server.close();
      }
    });
  });
}



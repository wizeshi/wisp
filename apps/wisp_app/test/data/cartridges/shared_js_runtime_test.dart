import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/cartridges/crypto_bridge_utils.dart';
import 'package:wisp/data/sources/cartridges/js_cartridge_bridge.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';

class _AllowLocalHttpOverrides extends HttpOverrides {}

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

    test('wisp.crypto.sha1Bytes, invokeScrobbling, and real Spotify scrobbling cartridge work in QuickJS', () async {
      const shaScript = '''
        module.exports = {
          scrobble: async function() {
            var input = new Uint8Array([0xff, 0x80, 0x00, 0xfe, 0x61]);
            var digest = await wisp.crypto.sha1Bytes(input);
            var hex = '';
            for (var i = 0; i < digest.length; i++) {
              hex += digest[i].toString(16).padStart(2, '0');
            }
            return { ok: true, error: hex };
          }
        };
      ''';

      await runtime.loadCartridge(
        id: 'sha1_scrobble_test',
        name: 'SHA1 Scrobble Test',
        script: shaScript,
        type: 'scrobbling',
      );
      try {
        final shaRes = await runtime
            .invokeScrobbling('sha1_scrobble_test', 'scrobble', [{}])
            .timeout(const Duration(seconds: 10));
        expect(shaRes, isA<Map>());
        final expectedHex = CryptoBridgeUtils.sha1Bytes(
          Uint8List.fromList([0xff, 0x80, 0x00, 0xfe, 0x61]),
        ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        expect((shaRes as Map)['ok'], isTrue);
        expect(shaRes['error'], equals(expectedHex));
      } finally {
        runtime.unloadCartridge('sha1_scrobble_test', type: 'scrobbling');
      }

      // Load and invoke the real Spotify scrobbling cartridge (must load with no BigInt literals in flutter_js QuickJS).
      final spotifyFile = File('../../cartridges/scrobbling/spotify/index.js');
      expect(spotifyFile.existsSync(), isTrue);
      final spotifyScript = await spotifyFile.readAsString();
      await runtime.loadCartridge(
        id: 'spotify_real_test',
        name: 'Spotify Scrobbling Real',
        script: spotifyScript,
        type: 'scrobbling',
        serviceId: 'spotify',
        allowedServices: const ['spotify'],
      );
      try {
        final spRes = await runtime
            .invokeScrobbling('spotify_real_test', 'scrobble', [
              {'trackId': 'local', 'source': 'local'},
            ])
            .timeout(const Duration(seconds: 10));
        expect(spRes, isA<Map>());
        expect((spRes as Map)['ok'], isFalse);
        expect(spRes['retryable'], isFalse);
      } finally {
        runtime.unloadCartridge('spotify_real_test', type: 'scrobbling');
      }

      // Smoke-load the real ListenBrainz auth & scrobbling cartridges in flutter_js QuickJS.
      final lbAuthFile = File('../../cartridges/auth/listenbrainz/index.js');
      final lbScrobbleFile = File('../../cartridges/scrobbling/listenbrainz/index.js');
      expect(lbAuthFile.existsSync(), isTrue);
      expect(lbScrobbleFile.existsSync(), isTrue);
      await runtime.loadCartridge(
        id: 'listenbrainz_auth_real_test',
        name: 'ListenBrainz Auth Real',
        script: await lbAuthFile.readAsString(),
        type: 'auth',
        serviceId: 'listenbrainz',
      );
      await runtime.loadCartridge(
        id: 'listenbrainz_scrobble_real_test',
        name: 'ListenBrainz Scrobbling Real',
        script: await lbScrobbleFile.readAsString(),
        type: 'scrobbling',
        serviceId: 'listenbrainz',
        allowedServices: const ['listenbrainz'],
      );
      try {
        final lbConfigured = await runtime
            .invokeScrobbling('listenbrainz_scrobble_real_test', 'isConfigured', [])
            .timeout(const Duration(seconds: 10));
        expect(lbConfigured, isA<bool>());
      } finally {
        runtime.unloadCartridge('listenbrainz_scrobble_real_test', type: 'scrobbling');
        runtime.unloadCartridge('listenbrainz_auth_real_test', type: 'auth');
      }
    });

    test('wisp.crypto.gunzip, setTimeout, wisp.ws permission gate + echo, wisp.handoff.emit, and real Spotify Connect load in QuickJS', () async {
      // 1. gunzip + setTimeout + clearTimeout + handoff.emit
      final payloadBytes = utf8.encode('hello-gunzip-from-dart');
      final gzB64 = base64Encode(gzip.encode(payloadBytes));
      final emittedEvents = <Map<String, dynamic>>[];
      final eventSub = runtime.onHandoffEvent.listen(emittedEvents.add);

      final utilScript = '''
        module.exports = {
          start: async function() {
            var gzBytes = globalThis.__wisp_b64_to_bytes(${jsonEncode(gzB64)});
            var plain = await wisp.crypto.gunzip(gzBytes);
            var text = '';
            for (var i = 0; i < plain.length; i++) text += String.fromCharCode(plain[i]);

            var cancelledFired = false;
            var cancelledId = setTimeout(function() { cancelledFired = true; }, 20);
            clearTimeout(cancelledId);

            await new Promise(function(resolve) {
              setTimeout(resolve, 35);
            });

            wisp.handoff.emit({ type: 'status', data: { state: 'connected' } });
            return { ok: true, text: text, cancelledFired: cancelledFired };
          },
          stop: async function() { return { ok: true }; },
          transferTo: async function() { return { ok: true }; },
          sendCommand: async function() { return { ok: true }; }
        };
      ''';

      await runtime.loadCartridge(
        id: 'handoff_util_test',
        name: 'Handoff Util Test',
        script: utilScript,
        type: 'handoff',
      );
      try {
        final res = await runtime
            .invokeHandoff('handoff_util_test', 'start', [])
            .timeout(const Duration(seconds: 5));
        await Future<void>.delayed(Duration.zero);
        expect(res, isA<Map>());
        expect((res as Map)['text'], 'hello-gunzip-from-dart');
        expect(res['cancelledFired'], isFalse);
        expect(
          emittedEvents.any((e) => e['cartridgeKey'] == 'handoff/handoff_util_test'),
          isTrue,
        );
      } finally {
        await eventSub.cancel();
        runtime.unloadCartridge('handoff_util_test', type: 'handoff');
      }

      // 2. wisp.ws denied without websocket permission
      const wsDeniedScript = '''
        module.exports = {
          start: async function() {
            try {
              await wisp.ws.connect('ws://127.0.0.1:12345/');
              return { ok: true, denied: false };
            } catch (e) {
              return { ok: false, error: String(e) };
            }
          },
          stop: async function() { return { ok: true }; },
          transferTo: async function() { return { ok: true }; },
          sendCommand: async function() { return { ok: true }; }
        };
      ''';
      await runtime.loadCartridge(
        id: 'ws_denied_test',
        name: 'WS Denied Test',
        script: wsDeniedScript,
        type: 'handoff',
      );
      try {
        final res = await runtime
            .invokeHandoff('ws_denied_test', 'start', [])
            .timeout(const Duration(seconds: 5));
        expect((res as Map)['error']?.toString() ?? '', contains('Permission denied'));
      } finally {
        runtime.unloadCartridge('ws_denied_test', type: 'handoff');
      }

      // 3. wisp.ws allowed echo with websocket permission
      final wsServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      wsServer.transform(WebSocketTransformer()).listen((WebSocket client) {
        client.listen((dynamic data) => client.add(data));
      });
      try {
        final wsUrl = 'ws://127.0.0.1:${wsServer.port}/';
        final wsEchoScript = '''
          module.exports = {
            start: async function() {
              var echoed = '';
              var resolveMsg;
              var gotMsg = new Promise(function(r) { resolveMsg = r; });
              var wsId = await wisp.ws.connect(${jsonEncode(wsUrl)}, {
                onEvent: function(evt) {
                  if (evt && evt.type === 'message' && !evt.isBinary) {
                    echoed = evt.data;
                    resolveMsg();
                  }
                }
              });
              await wisp.ws.send(wsId, 'ping-from-qjs');
              await gotMsg;
              await wisp.ws.close(wsId);
              return { ok: true, echoed: echoed };
            },
            stop: async function() { return { ok: true }; },
            transferTo: async function() { return { ok: true }; },
            sendCommand: async function() { return { ok: true }; }
          };
        ''';
        await runtime.loadCartridge(
          id: 'ws_echo_test',
          name: 'WS Echo Test',
          script: wsEchoScript,
          type: 'handoff',
          permissions: const ['websocket'],
        );
        try {
          final res = await runtime
              .invokeHandoff('ws_echo_test', 'start', [])
              .timeout(const Duration(seconds: 10));
          expect((res as Map)['echoed'], 'ping-from-qjs');
        } finally {
          runtime.unloadCartridge('ws_echo_test', type: 'handoff');
        }
      } finally {
        await wsServer.close(force: true);
      }

      // 4. Smoke-load the real Spotify Connect handoff cartridge inside flutter_js QuickJS
      final spotifyHandoffFile = File('../../cartridges/handoff/spotify/index.js');
      expect(spotifyHandoffFile.existsSync(), isTrue);
      await runtime.loadCartridge(
        id: 'spotify_connect_real_test',
        name: 'Spotify Connect Real',
        script: await spotifyHandoffFile.readAsString(),
        type: 'handoff',
        serviceId: 'spotify',
        allowedServices: const ['spotify'],
        permissions: const ['network', 'websocket'],
      );
      try {
        final configured = await runtime
            .invokeHandoff('spotify_connect_real_test', 'isConfigured', [])
            .timeout(const Duration(seconds: 10));
        expect(configured, isA<bool>());
      } finally {
        runtime.unloadCartridge('spotify_connect_real_test', type: 'handoff');
      }
    });

    test('wisp.fetch handles >32 KiB binary PUT request and response without isolate capture error', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((HttpRequest req) async {
          final body = await req.fold<BytesBuilder>(
            BytesBuilder(copy: false),
            (b, chunk) => b..add(chunk),
          );
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType('application', 'x-protobuf');
          req.response.add(body.takeBytes());
          await req.response.close();
        });

        try {
          final url = 'http://127.0.0.1:${server.port}/devices/test';
          final testScript = '''
            module.exports = {
              start: async function() {
                var size = 40960; // 40 KiB (> 32 KiB isolate threshold)
                var payload = new Uint8Array(size);
                for (var i = 0; i < size; i++) payload[i] = (i * 37 + 13) & 0xff;
                var res = await wisp.fetch(${jsonEncode(url)}, {
                  method: 'PUT',
                  headers: { 'Content-Type': 'application/x-protobuf', 'Accept': 'application/x-protobuf' },
                  body: payload,
                  responseType: 'base64'
                });
                if (res.status !== 200) {
                  return { ok: false, status: res.status };
                }
                var echoed = await res.bytes();
                if (echoed.length !== size) {
                  return { ok: false, length: echoed.length };
                }
                var match = true;
                for (var j = 0; j < size; j++) {
                  if (echoed[j] !== payload[j]) { match = false; break; }
                }
                return { ok: true, status: res.status, length: echoed.length, match: match };
              },
              stop: async function() { return { ok: true }; },
              transferTo: async function() { return { ok: true }; },
              sendCommand: async function() { return { ok: true }; }
            };
          ''';

          await runtime.loadCartridge(
            id: 'large_binary_fetch_test',
            name: 'Large Binary Fetch Test',
            script: testScript,
            type: 'handoff',
            permissions: const ['network'],
          );
          try {
            final res = await runtime
                .invokeHandoff('large_binary_fetch_test', 'start', [])
                .timeout(const Duration(seconds: 15));
            expect(res, equals({'ok': true, 'status': 200, 'length': 40960, 'match': true}));
          } finally {
            runtime.unloadCartridge('large_binary_fetch_test', type: 'handoff');
          }
        } finally {
          await server.close(force: true);
        }
      }, _AllowLocalHttpOverrides());
    });
  });
}



// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_js/flutter_js.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/l10n/wisp_locale_info.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/cartridges/js_cartridge_bridge.dart';

/// Central singleton that hosts all modular JavaScript cartridges within a single
/// shared QuickJS runtime to minimize memory usage and overhead.
class SharedJsRuntime {
  static final SharedJsRuntime instance = SharedJsRuntime._();
  SharedJsRuntime._();

  JavascriptRuntime? _runtime;
  final Set<String> _loadedCartridges = {};
  final Map<String, Completer<void>> _loadCompleters = {};
  final Map<int, Completer<dynamic>> _pendingRequests = {};
  int _reqCounter = 0;
  bool _initializing = false;
  Completer<void>? _initCompleter;
  DateTime? _lastCallbackPruneAt;
  static const Duration _callbackPruneInterval = Duration(seconds: 60);
  final StreamController<Map<String, dynamic>> _handoffEventController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onHandoffEvent =>
      _handoffEventController.stream;

  bool isCartridgeLoaded(String cartridgeId, {String? type}) {
    final effectiveType = type?.trim().toLowerCase();
    if (effectiveType != null && effectiveType.isNotEmpty) {
      return _loadedCartridges.contains('$effectiveType/$cartridgeId') ||
          _loadedCartridges.contains(cartridgeId);
    }
    return _loadedCartridges.contains(cartridgeId) ||
        _loadedCartridges.contains('audio/$cartridgeId') ||
        _loadedCartridges.contains('auth/$cartridgeId') ||
        _loadedCartridges.contains('lyrics/$cartridgeId') ||
        _loadedCartridges.contains('metadata/$cartridgeId') ||
        _loadedCartridges.contains('scrobbling/$cartridgeId') ||
        _loadedCartridges.contains('handoff/$cartridgeId');
  }

  JavascriptRuntime get runtime {
    if (_runtime == null) {
      _initSync();
    }
    return _runtime!;
  }

  void _initSync() {
    if (_runtime != null) return;
    try {
      // Note: flutter_js's bundled Windows quickjs_c_bridge.dll does not export
      // jsSetMemoryLimit, so passing QuickJsRuntime2(memoryLimit: ...) throws
      // FFI symbol lookup error 127 at runtime.
      final rt = getJavascriptRuntime(xhr: false);
      if (rt is QuickJsRuntime2) {
        try {
          rt.port.listen((_) {});
        } catch (_) {}
      }
      _runtime = rt;
      _setupHostRuntime(rt);
    } catch (e) {
      logger.e('[SharedJsRuntime] Failed to initialize JavascriptRuntime: $e');
      rethrow;
    }
  }

  Future<void> ensureInitialized() async {
    if (_runtime != null) return;
    if (_initializing) {
      return _initCompleter?.future;
    }
    _initializing = true;
    _initCompleter = Completer<void>();
    try {
      _initSync();
      _initCompleter?.complete();
    } catch (e) {
      _initCompleter?.completeError(e);
      rethrow;
    } finally {
      _initializing = false;
    }
  }

  void _freeJsResultIfQuickJs(JavascriptRuntime rt, JsEvalResult res) {
    if (rt is QuickJsRuntime2) {
      JSRef.freeRecursive(res.rawResult);
    }
  }

  void drainMicrotasks() {
    final rt = _runtime;
    if (rt == null) return;
    try {
      while (rt.executePendingJob() > 0) {}
    } catch (_) {}
  }

  /// Propagates a new [WispLocaleInfo] snapshot to all loaded cartridges.
  void updateLocale([WispLocaleInfo? info]) {
    final rt = _runtime;
    if (rt == null) return;
    JsCartridgeBridge.updateLocale(
      rt,
      info ?? AppLocaleService.instance.current,
    );
  }

  void _maybePruneStaleCallbacks(
    JavascriptRuntime rt, {
    bool force = false,
  }) {
    final now = DateTime.now();
    if (!force &&
        _lastCallbackPruneAt != null &&
        now.difference(_lastCallbackPruneAt!) < _callbackPruneInterval) {
      return;
    }
    _lastCallbackPruneAt = now;
    JsCartridgeBridge.pruneStaleCallbacks(rt);
  }

  void _setupHostRuntime(JavascriptRuntime rt) {
    // 1. Setup host bridges (fetch, storage, auth, crypto, vault, log)
    JsCartridgeBridge.setupSharedBridge(rt);

    // 2. Setup audio search callback channel
    rt.onMessage('wisp_audio_search_result', (dynamic args) {
      _handleResultChannel('wisp_audio_search_result', args);
      return '';
    });

    // 3. Setup audio stream callback channel
    rt.onMessage('wisp_audio_stream_result', (dynamic args) {
      _handleResultChannel('wisp_audio_stream_result', args);
      return '';
    });

    // 4. Setup lyrics callback channel
    rt.onMessage('wisp_lyrics_result', (dynamic args) {
      _handleResultChannel('wisp_lyrics_result', args);
      return '';
    });

    // 5. Setup metadata callback channel
    rt.onMessage('wisp_metadata_result', (dynamic args) {
      _handleResultChannel('wisp_metadata_result', args);
      return '';
    });

    // 6. Setup auth callback channel
    rt.onMessage('wisp_auth_result', (dynamic args) {
      _handleResultChannel('wisp_auth_result', args);
      return '';
    });

    // 7. Setup scrobbling callback channel
    rt.onMessage('wisp_scrobbling_result', (dynamic args) {
      _handleResultChannel('wisp_scrobbling_result', args);
      return '';
    });

    // 8. Setup handoff callback and event channels
    rt.onMessage('wisp_handoff_result', (dynamic args) {
      _handleResultChannel('wisp_handoff_result', args);
      return '';
    });

    rt.onMessage('wisp_handoff_event', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args is Map
                  ? args.cast<String, dynamic>()
                  : const <String, dynamic>{});
        if (!_handoffEventController.isClosed) {
          _handoffEventController.add(map);
        }
      } catch (e) {
        logger.e('[SharedJsRuntime] Error handling wisp_handoff_event: $e');
      }
      return '';
    });

    // 7. Inject global invocation polyfills
    final polyRes = rt.evaluate(globalPolyfillsSource);
    final polyErr = polyRes.isError ? polyRes.stringResult : null;
    _freeJsResultIfQuickJs(rt, polyRes);
    if (polyErr != null) {
      throw StateError(
        'Failed to evaluate SharedJsRuntime globalPolyfills: $polyErr',
      );
    }
  }

  /// Global invocation polyfills evaluated into the shared QuickJS runtime.
  /// Stored as a raw Dart string so JS regex/escape sequences like
  /// `/[\u007f-\uffff]/g` and `'\\u'` reach QuickJS intact.
  @visibleForTesting
  static const String globalPolyfillsSource = r'''
      globalThis.__wisp_cartridges = globalThis.__wisp_cartridges || {};

      globalThis.__wisp_ascii_json = function(obj) {
        return JSON.stringify(obj).replace(/[\u007f-\uffff]/g, function(ch) {
          return '\\u' + ('0000' + ch.charCodeAt(0).toString(16)).slice(-4);
        });
      };

      globalThis.__wisp_resolve_cartridge = function(type, id) {
        var map = globalThis.__wisp_cartridges || {};
        return map[type + '/' + id]
            || map[id]
            || globalThis['__wisp_cartridge_' + type + '_' + id]
            || globalThis['__wisp_cartridge_' + id];
      };

      globalThis.__wisp_invoke_searchAudio = function(reqId, id, queryStr) {
        try {
          var query = typeof queryStr === 'string' ? JSON.parse(queryStr) : queryStr;
          var cartridge = globalThis.__wisp_resolve_cartridge('audio', id);
          if (!cartridge || typeof cartridge.searchAudio !== 'function') {
            sendMessage('wisp_audio_search_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Cartridge ' + id + '.searchAudio is not a function'
            }));
            return;
          }
          Promise.resolve(cartridge.searchAudio(query)).then(function(result) {
            sendMessage('wisp_audio_search_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result || []
            }));
          }).catch(function(err) {
            sendMessage('wisp_audio_search_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_audio_search_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };

      globalThis.__wisp_invoke_getStreamUrl = function(reqId, id, mediaId, optionsStr) {
        try {
          var options = typeof optionsStr === 'string' ? JSON.parse(optionsStr) : optionsStr;
          var cartridge = globalThis.__wisp_resolve_cartridge('audio', id);
          if (!cartridge || typeof cartridge.getStreamUrl !== 'function') {
            sendMessage('wisp_audio_stream_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Cartridge ' + id + '.getStreamUrl is not a function'
            }));
            return;
          }
          Promise.resolve(cartridge.getStreamUrl(mediaId, options)).then(function(result) {
            sendMessage('wisp_audio_stream_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result || null
            }));
          }).catch(function(err) {
            sendMessage('wisp_audio_stream_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_audio_stream_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };

      globalThis.__wisp_invoke_getLyrics = function(reqId, id, queryStr) {
        try {
          var query = typeof queryStr === 'string' ? JSON.parse(queryStr) : queryStr;
          var cartridge = globalThis.__wisp_resolve_cartridge('lyrics', id);
          if (!cartridge || typeof cartridge.getLyrics !== 'function') {
            sendMessage('wisp_lyrics_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Cartridge ' + id + '.getLyrics is not a function'
            }));
            return;
          }
          Promise.resolve(cartridge.getLyrics(query)).then(function(result) {
            sendMessage('wisp_lyrics_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result || null
            }));
          }).catch(function(err) {
            sendMessage('wisp_lyrics_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_lyrics_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };

      globalThis.__wisp_invoke_metadata = function(reqId, id, method, argsJson) {
        try {
          var args = typeof argsJson === 'string' ? JSON.parse(argsJson) : (argsJson || []);
          var cartridge = globalThis.__wisp_resolve_cartridge('metadata', id);
          var fn = (cartridge && cartridge[method]) || (cartridge && cartridge.default && cartridge.default[method]);
          if (typeof fn !== 'function') {
            sendMessage('wisp_metadata_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Method ' + method + ' on cartridge ' + id + ' is not a function'
            }));
            return;
          }
          Promise.resolve(fn.apply(cartridge || null, args)).then(function(result) {
            sendMessage('wisp_metadata_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result
            }));
          }).catch(function(err) {
            sendMessage('wisp_metadata_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_metadata_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };

      globalThis.__wisp_invoke_auth = function(reqId, id, method, argsJson) {
        try {
          var args = typeof argsJson === 'string' ? JSON.parse(argsJson) : (argsJson || []);
          var cartridge = globalThis.__wisp_resolve_cartridge('auth', id);
          var fn = (cartridge && cartridge[method]) || (cartridge && cartridge.default && cartridge.default[method]);
          if (typeof fn !== 'function') {
            sendMessage('wisp_auth_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Method ' + method + ' on cartridge ' + id + ' is not a function'
            }));
            return;
          }
          Promise.resolve(fn.apply(cartridge || null, args)).then(function(result) {
            sendMessage('wisp_auth_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result
            }));
          }).catch(function(err) {
            sendMessage('wisp_auth_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_auth_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };

      globalThis.__wisp_invoke_scrobbling = function(reqId, id, method, argsJson) {
        try {
          var args = typeof argsJson === 'string' ? JSON.parse(argsJson) : (argsJson || []);
          var cartridge = globalThis.__wisp_resolve_cartridge('scrobbling', id);
          var fn = (cartridge && cartridge[method]) || (cartridge && cartridge.default && cartridge.default[method]);
          if (typeof fn !== 'function') {
            sendMessage('wisp_scrobbling_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Method ' + method + ' on cartridge ' + id + ' is not a function'
            }));
            return;
          }
          Promise.resolve(fn.apply(cartridge || null, args)).then(function(result) {
            sendMessage('wisp_scrobbling_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result
            }));
          }).catch(function(err) {
            sendMessage('wisp_scrobbling_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_scrobbling_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };

      globalThis.__wisp_invoke_handoff = function(reqId, id, method, argsJson) {
        try {
          var args = typeof argsJson === 'string' ? JSON.parse(argsJson) : (argsJson || []);
          var cartridge = globalThis.__wisp_resolve_cartridge('handoff', id);
          var fn = (cartridge && cartridge[method]) || (cartridge && cartridge.default && cartridge.default[method]);
          if (typeof fn !== 'function') {
            sendMessage('wisp_handoff_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: 'Method ' + method + ' on cartridge ' + id + ' is not a function'
            }));
            return;
          }
          Promise.resolve(fn.apply(cartridge || null, args)).then(function(result) {
            sendMessage('wisp_handoff_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              result: result
            }));
          }).catch(function(err) {
            sendMessage('wisp_handoff_result', globalThis.__wisp_ascii_json({
              reqId: reqId,
              error: String(err)
            }));
          });
        } catch (e) {
          sendMessage('wisp_handoff_result', globalThis.__wisp_ascii_json({
            reqId: reqId,
            error: String(e)
          }));
        }
      };
    ''';

  void _handleResultChannel(String channel, dynamic args) {
    try {
      final map = args is String
          ? jsonDecode(args) as Map<String, dynamic>
          : (args is Map
                ? args.cast<String, dynamic>()
                : const <String, dynamic>{});
      final reqId = map['reqId'] as int?;
      if (reqId != null) {
        final completer = _pendingRequests.remove(reqId);
        if (completer != null && !completer.isCompleted) {
          if (map.containsKey('error') && map['error'] != null) {
            completer.completeError(Exception(map['error']));
          } else {
            completer.complete(map['result']);
          }
        }
      }
    } catch (e) {
      logger.e('[SharedJsRuntime] Error handling result on $channel: $e');
    }
  }

  /// Lazily evaluates a cartridge's JavaScript code into the shared runtime under
  /// its namespace, binding a capability-scoped `wisp` bridge.
  Future<void> loadCartridge({
    required String id,
    required String name,
    required String script,
    String? serviceId,
    String? type,
    Iterable<String> allowedServices = const [],
    Iterable<String> permissions = const [],
  }) async {
    final effectiveType = type?.trim().toLowerCase();
    final cartridgeKey = (effectiveType != null && effectiveType.isNotEmpty)
        ? '$effectiveType/$id'
        : id;

    if (_loadedCartridges.contains(cartridgeKey)) return;

    if (_loadCompleters.containsKey(cartridgeKey)) {
      return _loadCompleters[cartridgeKey]!.future;
    }

    final completer = Completer<void>();
    _loadCompleters[cartridgeKey] = completer;

    try {
      await ensureInitialized();
      final rt = runtime;

      final effectiveService =
          (serviceId != null && serviceId.trim().isNotEmpty)
          ? serviceId.trim()
          : id;
      final policyServices = <String>{
        effectiveService.toLowerCase(),
        id.toLowerCase(),
        ...allowedServices.map((s) => s.trim().toLowerCase()),
      }..removeWhere((s) => s.isEmpty);

      final capToken = JsCartridgeBridge.registerCapabilityPolicy(
        rt,
        CartridgeSecurityPolicy(
          cartridgeKey: cartridgeKey,
          ownServiceId: effectiveService,
          allowedServices: policyServices,
          permissions: permissions.toSet(),
          storageNamespace: cartridgeKey,
        ),
      );

      final encodedId = jsonEncode(id);
      final encodedKey = jsonEncode(cartridgeKey);
      final encodedName = jsonEncode(name);
      final encodedServiceId = jsonEncode(effectiveService);
      final encodedCapToken = jsonEncode(capToken);

      final wrappedScript = '''
        (function(wisp, console) {
          var exports = {};
          var module = { exports: exports };
          globalThis.__wisp_current_cartridge = $encodedKey;

          $script

          var finalExports = (module.exports && Object.keys(module.exports).length > 0)
              ? module.exports
              : exports;

          if (typeof searchAudio === 'function' && !finalExports.searchAudio) finalExports.searchAudio = searchAudio;
          if (typeof getStreamUrl === 'function' && !finalExports.getStreamUrl) finalExports.getStreamUrl = getStreamUrl;
          if (typeof getLyrics === 'function' && !finalExports.getLyrics) finalExports.getLyrics = getLyrics;
          if (typeof getTokens === 'function' && !finalExports.getTokens) finalExports.getTokens = getTokens;
          if (typeof login === 'function' && !finalExports.login) finalExports.login = login;
          if (typeof logout === 'function' && !finalExports.logout) finalExports.logout = logout;
          if (typeof isAuthenticated === 'function' && !finalExports.isAuthenticated) finalExports.isAuthenticated = isAuthenticated;
          if (typeof scrobble === 'function' && !finalExports.scrobble) finalExports.scrobble = scrobble;
          if (typeof updateNowPlaying === 'function' && !finalExports.updateNowPlaying) finalExports.updateNowPlaying = updateNowPlaying;
          if (typeof isConfigured === 'function' && !finalExports.isConfigured) finalExports.isConfigured = isConfigured;
          if (typeof start === 'function' && !finalExports.start) finalExports.start = start;
          if (typeof stop === 'function' && !finalExports.stop) finalExports.stop = stop;
          if (typeof refresh === 'function' && !finalExports.refresh) finalExports.refresh = refresh;
          if (typeof publishLocalState === 'function' && !finalExports.publishLocalState) finalExports.publishLocalState = publishLocalState;
          if (typeof transferTo === 'function' && !finalExports.transferTo) finalExports.transferTo = transferTo;
          if (typeof sendCommand === 'function' && !finalExports.sendCommand) finalExports.sendCommand = sendCommand;
          if (typeof setVolume === 'function' && !finalExports.setVolume) finalExports.setVolume = setVolume;

          globalThis.__wisp_cartridges = globalThis.__wisp_cartridges || {};
          globalThis.__wisp_cartridges[$encodedKey] = finalExports;
          globalThis['__wisp_cartridge_' + $encodedKey] = finalExports;

          var sanitizedKey = $encodedKey.replace(/[^a-zA-Z0-9_]/g, '_');
          globalThis['__wisp_cartridge_' + sanitizedKey] = finalExports;

          if (!globalThis.__wisp_cartridges[$encodedId]) {
            globalThis.__wisp_cartridges[$encodedId] = finalExports;
          }
        })(
          globalThis.wisp.createScope($encodedKey, $encodedName, $encodedServiceId, $encodedCapToken),
          globalThis.wisp.createConsole($encodedKey, $encodedName)
        );
      ''';

      final res = rt.evaluate('$wrappedScript; undefined;');
      _freeJsResultIfQuickJs(rt, res);
      if (res.isError) {
        JsCartridgeBridge.unregisterCapabilityForCartridge(rt, cartridgeKey);
        throw Exception(
          'Failed to evaluate cartridge "$cartridgeKey": ${res.stringResult}',
        );
      }
      drainMicrotasks();

      _loadedCartridges.add(cartridgeKey);
      logger.i(
        '[SharedJsRuntime] Evaluated and registered cartridge "$cartridgeKey"',
      );
      completer.complete();
    } catch (e, stack) {
      JsCartridgeBridge.unregisterCapabilityForCartridge(runtime, cartridgeKey);
      logger.e(
        '[SharedJsRuntime] Error loading cartridge "$cartridgeKey": $e',
        error: e,
        stackTrace: stack,
      );
      completer.completeError(e, stack);
      rethrow;
    } finally {
      _loadCompleters.remove(cartridgeKey);
    }
  }

  void unloadCartridge(String id, {String? type}) {
    final effectiveType = type?.trim().toLowerCase();
    final cartridgeKey = (effectiveType != null && effectiveType.isNotEmpty)
        ? '$effectiveType/$id'
        : id;
    if (!_loadedCartridges.contains(cartridgeKey) &&
        !_loadedCartridges.contains(id)) {
      return;
    }
    try {
      final rt = runtime;
      JsCartridgeBridge.unregisterCapabilityForCartridge(rt, cartridgeKey);
      final encodedKey = jsonEncode(cartridgeKey);
      final encodedId = jsonEncode(id);
      final res = rt.evaluate('''
        (function() {
          var sanitizedKey = $encodedKey.replace(/[^a-zA-Z0-9_]/g, '_');
          var map = globalThis.__wisp_cartridges;
          var target = (map && map[$encodedKey])
              || globalThis['__wisp_cartridge_' + $encodedKey]
              || globalThis['__wisp_cartridge_' + sanitizedKey];
          if (map) {
            delete map[$encodedKey];
            if (!target || map[$encodedId] === target) {
              delete map[$encodedId];
            }
          }
          delete globalThis['__wisp_cartridge_' + $encodedKey];
          delete globalThis['__wisp_cartridge_' + sanitizedKey];
          if (!target || globalThis['__wisp_cartridge_' + $encodedId] === target) {
            delete globalThis['__wisp_cartridge_' + $encodedId];
          }
          if (globalThis.__wisp_current_cartridge === $encodedKey ||
              globalThis.__wisp_current_cartridge === $encodedId) {
            delete globalThis.__wisp_current_cartridge;
          }
        })();
        undefined;
      ''');
      _freeJsResultIfQuickJs(rt, res);
      drainMicrotasks();
      _maybePruneStaleCallbacks(rt, force: true);
      _loadedCartridges.remove(cartridgeKey);
      _loadedCartridges.remove(id);
      logger.i('[SharedJsRuntime] Unloaded cartridge "$cartridgeKey"');
    } catch (e) {
      logger.w(
        '[SharedJsRuntime] Error unloading cartridge "$cartridgeKey": $e',
      );
    }
  }

  Future<dynamic> _invokeJs(
    String call, {
    Duration? timeout = const Duration(seconds: 25),
  }) async {
    final rt = runtime;
    final reqId = ++_reqCounter;
    final completer = Completer<dynamic>();
    _pendingRequests[reqId] = completer;

    final formattedCall = call.replaceFirst('__REQ_ID__', reqId.toString());
    final res = rt.evaluate('$formattedCall undefined;');
    _freeJsResultIfQuickJs(rt, res);
    if (res.isError) {
      _pendingRequests.remove(reqId);
      throw Exception('JS invocation error: ${res.stringResult}');
    }
    drainMicrotasks();

    try {
      if (timeout == null) {
        return await completer.future;
      }
      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          _pendingRequests.remove(reqId);
          _maybePruneStaleCallbacks(rt, force: true);
          throw TimeoutException('JS operation timed out after $timeout');
        },
      );
    } finally {
      drainMicrotasks();
      _maybePruneStaleCallbacks(rt);
    }
  }

  Future<dynamic> searchAudio(String cartridgeId, Map<String, dynamic> query) {
    return _invokeJs(
      'globalThis.__wisp_invoke_searchAudio(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(query)});',
      timeout: const Duration(seconds: 20),
    );
  }

  Future<dynamic> getStreamUrl(
    String cartridgeId,
    String mediaId,
    Map<String, dynamic> options,
  ) {
    return _invokeJs(
      'globalThis.__wisp_invoke_getStreamUrl(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(mediaId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(options)});',
      timeout: const Duration(seconds: 25),
    );
  }

  Future<dynamic> getLyrics(String cartridgeId, Map<String, dynamic> query) {
    return _invokeJs(
      'globalThis.__wisp_invoke_getLyrics(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(query)});',
      timeout: const Duration(seconds: 15),
    );
  }

  Future<dynamic> invokeMetadata(
    String cartridgeId,
    String method,
    List<dynamic> args, {
    Duration timeout = const Duration(seconds: 25),
  }) {
    return _invokeJs(
      'globalThis.__wisp_invoke_metadata(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(method)}, ${JsCartridgeBridge.toAsciiJsonLiteral(args)});',
      timeout: timeout,
    );
  }

  Future<dynamic> invokeAuth(
    String cartridgeId,
    String method,
    List<dynamic> args,
  ) {
    return _invokeJs(
      'globalThis.__wisp_invoke_auth(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(method)}, ${JsCartridgeBridge.toAsciiJsonLiteral(args)});',
      timeout: method == 'login' ? null : const Duration(seconds: 30),
    );
  }

  Future<dynamic> invokeScrobbling(
    String cartridgeId,
    String method,
    List<dynamic> args,
  ) {
    return _invokeJs(
      'globalThis.__wisp_invoke_scrobbling(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(method)}, ${JsCartridgeBridge.toAsciiJsonLiteral(args)});',
      timeout: const Duration(seconds: 20),
    );
  }

  Future<dynamic> invokeHandoff(
    String cartridgeId,
    String method,
    List<dynamic> args,
  ) {
    return _invokeJs(
      'globalThis.__wisp_invoke_handoff(__REQ_ID__, ${JsCartridgeBridge.toAsciiJsonLiteral(cartridgeId)}, ${JsCartridgeBridge.toAsciiJsonLiteral(method)}, ${JsCartridgeBridge.toAsciiJsonLiteral(args)});',
      timeout: const Duration(seconds: 20),
    );
  }

  void dispose() {
    _loadedCartridges.clear();
    _lastCallbackPruneAt = null;
    for (final completer in _pendingRequests.values) {
      if (!completer.isCompleted) {
        completer.completeError(Exception('SharedJsRuntime disposed'));
      }
    }
    _pendingRequests.clear();
    JsCartridgeBridge.closeSharedHttpClient();
    if (_runtime != null) {
      JsCartridgeBridge.clearCapabilitiesForRuntime(_runtime!);
    }
    try {
      _runtime?.dispose();
    } catch (_) {}
    _runtime = null;
  }
}

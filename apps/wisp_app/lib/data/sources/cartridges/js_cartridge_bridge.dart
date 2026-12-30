// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/l10n/wisp_locale_info.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'auth_device_code_dialog.dart';
import 'cartridge_tcp_bridge.dart';
import 'cartridge_ws_bridge.dart';
import 'auth_input_dialog.dart';
import 'auth_webview_dialog.dart';
import 'crypto_bridge_utils.dart';
import 'jumo_crypto_utils.dart';
import 'service_session_manager.dart';

/// Host-side capability policy restricting which service vaults and storage
/// namespaces a loaded cartridge is allowed to access.
class CartridgeSecurityPolicy {
  final String cartridgeKey;
  final String? ownServiceId;
  final Set<String> allowedServices;
  final Set<String> permissions;
  final String storageNamespace;

  CartridgeSecurityPolicy({
    required this.cartridgeKey,
    this.ownServiceId,
    required Set<String> allowedServices,
    Set<String> permissions = const {},
    required this.storageNamespace,
  }) : allowedServices = allowedServices
           .map((s) => s.trim().toLowerCase())
           .where((s) => s.isNotEmpty)
           .toSet(),
       permissions = permissions
           .map((p) => p.trim().toLowerCase())
           .where((p) => p.isNotEmpty)
           .toSet();

  bool allowsService(String serviceId) {
    final normalized = serviceId.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return allowedServices.contains(normalized);
  }

  bool hasPermission(String permission) {
    final normalized = permission.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return permissions.contains(normalized);
  }
}

/// Runs generic ECDH + HKDF-SHA256 + AES-GCM + optional gzip decode + optional JSON decode off the UI isolate.
dynamic _decryptEcdhAesGcmWorker(Map<String, dynamic> params) {
  final clientPrivHex = params['clientPrivHex'] as String;
  final serverPubKey = params['serverPubKey'] as String;
  final bodyB64 = params['bodyB64'] as String;
  final saltStr = params['salt'] as String? ?? '';
  final infoStr = params['info'] as String? ?? '';
  final aadStr = params['aad'] as String? ?? '';
  final gunzip = params['gunzip'] as bool? ?? true;
  final parseJson = params['parseJson'] as bool? ?? true;

  final sharedX =
      JumoCryptoUtils.deriveSharedSecretX(clientPrivHex, serverPubKey);
  final aesKey = JumoCryptoUtils.deriveAesGcmKey(
    sharedX,
    saltStr: saltStr,
    infoStr: infoStr,
  );

  var cleanB64 = bodyB64.replaceAll('-', '+').replaceAll('_', '/');
  while (cleanB64.length % 4 != 0) {
    cleanB64 += '=';
  }
  final bodyBytes = base64Decode(cleanB64);
  final iv = Uint8List.sublistView(bodyBytes, 0, 12);
  final ciphertext = Uint8List.sublistView(bodyBytes, 12);
  final aad = Uint8List.fromList(utf8.encode(aadStr));

  final decrypted = JumoCryptoUtils.decryptAesGcm(
    key: aesKey,
    iv: iv,
    ciphertextWithTag: ciphertext,
    aad: aad,
  );
  Uint8List finalBytes = decrypted;
  if (gunzip &&
      finalBytes.length >= 2 &&
      finalBytes[0] == 0x1f &&
      finalBytes[1] == 0x8b) {
    finalBytes = Uint8List.fromList(gzip.decode(finalBytes));
  }
  final decryptedText = utf8.decode(finalBytes);
  return parseJson ? jsonDecode(decryptedText) : decryptedText;
}

Future<String> _runCreateDpopProofIsolate({
  required String privateKeyHex,
  required String publicKeyB64Url,
  required String method,
  required String url,
  String? nonce,
}) {
  return Isolate.run(
    () => JumoCryptoUtils.createDpopProof(
      privateKeyHex: privateKeyHex,
      publicKeyB64Url: publicKeyB64Url,
      method: method,
      url: url,
      nonce: nonce,
    ),
  );
}

Future<dynamic> _runDecryptEcdhAesGcmIsolate(Map<String, dynamic> params) {
  return Isolate.run(() => _decryptEcdhAesGcmWorker(params));
}

Future<Uint8List> _runBase64DecodeIsolate(String data) {
  return Isolate.run(() => base64Decode(data));
}

Future<String> _runBase64EncodeIsolate(Uint8List bytes) {
  return Isolate.run(() => base64Encode(bytes));
}

/// Configures and installs the standardized `wisp.*` host bridges into a JavaScript runtime.
class JsCartridgeBridge {
  JsCartridgeBridge._();

  /// Decodes HTTP response bodies as UTF-8 when the server omits a charset
  /// or declares JSON (avoiding package:http's Latin-1 fallback mojibake).
  @visibleForTesting
  static String decodeResponseBody(http.Response response) {
    String contentType = '';
    for (final entry in response.headers.entries) {
      if (entry.key.toLowerCase() == 'content-type') {
        contentType = entry.value.toLowerCase();
        break;
      }
    }
    final match = RegExp(r'charset\s*=\s*([^\s;]+)').firstMatch(contentType);
    final charset = match?.group(1)?.replaceAll('"', '').replaceAll("'", '');
    if (charset == null ||
        charset.isEmpty ||
        charset == 'utf-8' ||
        charset == 'utf8' ||
        contentType.contains('json')) {
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    }
    return response.body;
  }

  static final Random _secureRandom = Random.secure();
  static final Expando<Map<String, CartridgeSecurityPolicy>> _runtimePolicies =
      Expando<Map<String, CartridgeSecurityPolicy>>('wispCartridgePolicies');
  static final Expando<bool> _strictScopingRuntimes =
      Expando<bool>('wispStrictScoping');
  static const int maxGunzipBytes = 4 * 1024 * 1024;
  static final Expando<CartridgeTcpBridge> _runtimeTcpBridges =
      Expando<CartridgeTcpBridge>('wispTcpBridges');
  static final Expando<CartridgeWebSocketBridge> _runtimeWsBridges =
      Expando<CartridgeWebSocketBridge>('wispWsBridges');
  static final Expando<Map<int, Timer>> _runtimeTimers =
      Expando<Map<int, Timer>>('wispTimers');

  static CartridgeTcpBridge _getTcpBridge(JavascriptRuntime runtime) {
    return _runtimeTcpBridges[runtime] ??= CartridgeTcpBridge();
  }

  static CartridgeWebSocketBridge _getWsBridge(JavascriptRuntime runtime) {
    return _runtimeWsBridges[runtime] ??= CartridgeWebSocketBridge();
  }

  static Map<int, Timer> _getTimers(JavascriptRuntime runtime) {
    return _runtimeTimers[runtime] ??= <int, Timer>{};
  }

  static Uint8List _gunzipBounded(Uint8List compressed, {int maxBytes = maxGunzipBytes}) {
    final builder = BytesBuilder(copy: false);
    final outSink = ChunkedConversionSink<List<int>>.withCallback((chunks) {
      for (final chunk in chunks) {
        if (builder.length + chunk.length > maxBytes) {
          throw RangeError('Gunzipped payload exceeds limit of $maxBytes bytes');
        }
        builder.add(chunk);
      }
    });
    final decoderSink = gzip.decoder.startChunkedConversion(outSink);
    decoderSink.add(compressed);
    decoderSink.close();
    return builder.takeBytes();
  }

  static String _generateCapabilityToken() {
    final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Enables strict capability-token enforcement on [runtime] and registers a policy.
  static String registerCapabilityPolicy(
    JavascriptRuntime runtime,
    CartridgeSecurityPolicy policy,
  ) {
    _strictScopingRuntimes[runtime] = true;
    final map = _runtimePolicies[runtime] ??= <String, CartridgeSecurityPolicy>{};
    map.removeWhere((_, existing) => existing.cartridgeKey == policy.cartridgeKey);
    final token = _generateCapabilityToken();
    map[token] = policy;
    return token;
  }

  static void unregisterCapabilityForCartridge(
    JavascriptRuntime runtime,
    String cartridgeKey,
  ) {
    final map = _runtimePolicies[runtime];
    map?.removeWhere((_, policy) => policy.cartridgeKey == cartridgeKey);
    _runtimeTcpBridges[runtime]?.closeAllForOwner(cartridgeKey);
    _runtimeWsBridges[runtime]?.closeAllForOwner(cartridgeKey);
  }

  static void clearCapabilitiesForRuntime(JavascriptRuntime runtime) {
    _runtimePolicies[runtime]?.clear();
    _strictScopingRuntimes[runtime] = false;
    _runtimeTcpBridges[runtime]?.closeAll();
    _runtimeWsBridges[runtime]?.closeAll();
    final timers = _runtimeTimers[runtime];
    if (timers != null) {
      for (final timer in timers.values) {
        timer.cancel();
      }
      timers.clear();
    }
  }

  /// Pushes an updated [WispLocaleInfo] snapshot into the live JS runtime and
  /// notifies any `wisp.locale.onChange` listeners registered by cartridges.
  static void updateLocale(JavascriptRuntime runtime, WispLocaleInfo info) {
    try {
      final safeJsonLiteral = toAsciiJsonLiteral(info.toJsJson());
      final res = runtime.evaluate(
        'if (typeof globalThis.__wisp_set_locale === "function") { globalThis.__wisp_set_locale($safeJsonLiteral); } undefined;',
      );
      if (runtime is QuickJsRuntime2) {
        JSRef.freeRecursive(res.rawResult);
      }
      _drainRuntimeJobs(runtime);
    } catch (e) {
      logger.d('[JsCartridgeBridge] Error updating JS locale: $e');
    }
  }

  static CartridgeSecurityPolicy? _resolvePolicy(
    JavascriptRuntime runtime,
    Map<String, dynamic> map,
  ) {
    final cap = map['__cap'] as String?;
    final policies = _runtimePolicies[runtime];
    if (cap != null && policies != null) {
      return policies[cap];
    }
    return null;
  }

  static ({CartridgeSecurityPolicy? policy, String? denialReason})
  _authorizeServiceAccess(
    JavascriptRuntime runtime,
    Map<String, dynamic> map,
    String targetService,
  ) {
    final isStrict = _strictScopingRuntimes[runtime] == true;
    final policy = _resolvePolicy(runtime, map);
    if (!isStrict && policy == null) {
      return (policy: null, denialReason: null);
    }
    if (policy == null) {
      return (
        policy: null,
        denialReason: 'Permission denied: missing or invalid cartridge capability token.',
      );
    }
    if (!policy.allowsService(targetService)) {
      return (
        policy: policy,
        denialReason:
            'Permission denied: cartridge "${policy.cartridgeKey}" cannot access service "$targetService". Declare it via "service" or "dependencies" in manifest.json.',
      );
    }
    return (policy: policy, denialReason: null);
  }

  static ({String? storageNamespace, String? denialReason})
  _authorizeStorageAccess(
    JavascriptRuntime runtime,
    Map<String, dynamic> map,
    String fallbackId,
  ) {
    final isStrict = _strictScopingRuntimes[runtime] == true;
    final policy = _resolvePolicy(runtime, map);
    if (!isStrict && policy == null) {
      final pId = map['cartridgeId'] as String? ?? fallbackId;
      return (storageNamespace: pId, denialReason: null);
    }
    if (policy == null) {
      return (
        storageNamespace: null,
        denialReason: 'Permission denied: missing or invalid cartridge capability token.',
      );
    }
    return (storageNamespace: policy.storageNamespace, denialReason: null);
  }

  static ({String? ownerKey, String? denialReason}) _authorizePermission(
    JavascriptRuntime runtime,
    Map<String, dynamic> map,
    String permission,
    String fallbackOwner,
  ) {
    final isStrict = _strictScopingRuntimes[runtime] == true;
    final policy = _resolvePolicy(runtime, map);
    if (!isStrict && policy == null) {
      final owner = map['cartridgeId'] as String? ?? fallbackOwner;
      return (ownerKey: owner, denialReason: null);
    }
    if (policy == null) {
      return (
        ownerKey: null,
        denialReason:
            'Permission denied: missing or invalid cartridge capability token.',
      );
    }
    if (!policy.hasPermission(permission)) {
      return (
        ownerKey: null,
        denialReason:
            'Permission denied: cartridge "${policy.cartridgeKey}" does not declare permission "$permission" in manifest.json.',
      );
    }
    return (ownerKey: policy.cartridgeKey, denialReason: null);
  }

  static final RegExp _opNameJsonRegex = RegExp(
    r'"operationName"\s*:\s*"([^"]+)"',
  );
  static final RegExp _gqlOpRegex = RegExp(
    r'"query"\s*:\s*"\s*(query|mutation|subscription)\s+([A-Za-z0-9_]+)',
  );

  static http.Client _getSharedHttpClient() {
    return AppHttpClient.instance.bridgeClient;
  }

  static void closeSharedHttpClient() {
    AppHttpClient.instance.closeBridgeClient();
  }

  static void _drainRuntimeJobs(JavascriptRuntime runtime) {
    try {
      while (runtime.executePendingJob() > 0) {}
    } catch (_) {}
  }

  /// Encodes [data] as a pure 7-bit ASCII JSON literal by escaping every
  /// code unit above `0x7F` as `\uXXXX` (including U+2028/U+2029). This
  /// guarantees lossless Unicode transport into QuickJS across platforms.
  static String toAsciiJsonLiteral(dynamic data) {
    final encoded = jsonEncode(data);
    final buffer = StringBuffer();
    for (var i = 0; i < encoded.length; i++) {
      final unit = encoded.codeUnitAt(i);
      if (unit > 0x7F) {
        buffer.write(r'\u');
        buffer.write(unit.toRadixString(16).padLeft(4, '0'));
      } else {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  static void resolveJsCallback(
    JavascriptRuntime runtime,
    int cbId,
    Map<String, dynamic> data,
  ) {
    try {
      final safeJsonLiteral = toAsciiJsonLiteral(data);
      final res = runtime.evaluate(
        'globalThis.__wisp_resolve_callback($cbId, $safeJsonLiteral); undefined;',
      );
      if (runtime is QuickJsRuntime2) {
        JSRef.freeRecursive(res.rawResult);
      }
      _drainRuntimeJobs(runtime);
    } catch (e) {
      logger.e('[JsCartridgeBridge] Error resolving callback $cbId: $e');
    }
  }

  static void dispatchWsEvent(
    JavascriptRuntime runtime,
    int wsId,
    Map<String, dynamic> event,
  ) {
    try {
      final safeJsonLiteral = toAsciiJsonLiteral(event);
      final res = runtime.evaluate(
        'globalThis.__wisp_dispatch_ws_event && globalThis.__wisp_dispatch_ws_event($wsId, $safeJsonLiteral); undefined;',
      );
      if (runtime is QuickJsRuntime2) {
        JSRef.freeRecursive(res.rawResult);
      }
      _drainRuntimeJobs(runtime);
    } catch (e) {
      logger.e('[JsCartridgeBridge] Error dispatching WS event for $wsId: $e');
    }
  }

  /// Prunes expired JS bridge callbacks from QuickJS to prevent orphaned
  /// closures from retaining C-heap memory across long sessions.
  static int pruneStaleCallbacks(JavascriptRuntime runtime, {int? nowMs}) {
    try {
      final effectiveNow = nowMs ?? DateTime.now().millisecondsSinceEpoch;
      final res = runtime.evaluate(
        'globalThis.__wisp_prune_stale_callbacks ? globalThis.__wisp_prune_stale_callbacks($effectiveNow) : 0;',
      );
      final pruned = int.tryParse(res.stringResult.trim()) ?? 0;
      if (runtime is QuickJsRuntime2) {
        JSRef.freeRecursive(res.rawResult);
      }
      runtime.executePendingJob();
      return pruned;
    } catch (e) {
      logger.d('[JsCartridgeBridge] Error pruning stale callbacks: $e');
      return 0;
    }
  }

  static bool _shouldIncludeBase64({
    required String? responseType,
    required Map<String, String> headers,
  }) {
    final rt = responseType?.trim().toLowerCase();
    if (rt == 'base64' ||
        rt == 'bytes' ||
        rt == 'arraybuffer' ||
        rt == 'binary') {
      return true;
    }
    if (rt == 'json' || rt == 'text') {
      return false;
    }
    final contentType =
        (headers['content-type'] ?? headers['Content-Type'] ?? '')
            .toLowerCase();
    if (contentType.contains('json') ||
        contentType.contains('text/') ||
        contentType.contains('xml') ||
        contentType.contains('javascript') ||
        contentType.contains('html') ||
        contentType.contains('urlencoded')) {
      return false;
    }
    return true;
  }

  /// Sets up shared host bridges on a centralized JavascriptRuntime.
  static void setupSharedBridge(JavascriptRuntime runtime) {
    _strictScopingRuntimes[runtime] = true;
    setupBridge(
      runtime,
      cartridgeId: 'shared',
      cartridgeName: 'Shared',
      serviceId: 'wisp',
    );
  }

  /// Sets up all `wisp.*` host bridges (fetch, service vault, crypto, auth, storage, logging).
  static void setupBridge(
    JavascriptRuntime runtime, {
    required String cartridgeId,
    required String cartridgeName,
    String? serviceId,
  }) {
    final effectiveServiceId = serviceId ?? cartridgeId;
    final Map<int, Completer<Map<String, dynamic>?>> refreshFnCompleters = {};

    // 1. Logging
    runtime.onMessage('wisp_log', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final pName = map['cartridgeName'] as String? ??
            map['cartridgeId'] as String? ??
            cartridgeName;
        final level = map['level'] as String? ?? 'info';
        final msg = map['msg'] as String? ?? '';
        if (level == 'error') {
          logger.e('[JS/$pName] $msg');
        } else if (level == 'warn') {
          logger.w('[JS/$pName] $msg');
        } else {
          logger.i('[JS/$pName] $msg');
        }
      } catch (_) {}
      return '';
    });

    // 2. HTTP Fetch
    runtime.onMessage('wisp_fetch', (dynamic args) {
      unawaited(() async {
        int? cbId;
        String? url;
        String descriptor = '';
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          url = map['url'] as String?;
          final method = (map['method'] as String?)?.toUpperCase() ?? 'GET';
          final headers =
              (map['headers'] as Map?)?.cast<String, String>() ?? {};
          final body = map['body'] as String?;
          final bodyBase64 = map['bodyBase64'] as String?;
          final responseType = map['responseType'] as String?;
          final label = map['label'] as String?;
          final redirect = (map['redirect'] as String?)?.toLowerCase();
          final followRedirectsFlag = map['followRedirects'] as bool?;
          final followRedirects = redirect == 'manual'
              ? false
              : (followRedirectsFlag ?? true);

          if (url == null || cbId == null) {
            throw ArgumentError('url and cbId are required for wisp_fetch');
          }

          String? operationName;
          if (kDebugMode) {
            if (body != null && body.isNotEmpty) {
              final scanSlice =
                  body.length > 512 ? body.substring(0, 512) : body;
              final opMatch = _opNameJsonRegex.firstMatch(scanSlice);
              if (opMatch != null) {
                operationName = opMatch.group(1);
              } else {
                final gqlMatch = _gqlOpRegex.firstMatch(scanSlice);
                if (gqlMatch != null) {
                  operationName = '${gqlMatch.group(1)} ${gqlMatch.group(2)}';
                }
              }
            }
            if (operationName == null) {
              final uri = Uri.tryParse(url);
              final opParam = uri?.queryParameters['operationName'];
              if (opParam != null && opParam.isNotEmpty) {
                operationName = opParam;
              }
            }
          }

          final pName = map['cartridgeName'] as String? ??
              map['cartridgeId'] as String? ??
              cartridgeName;
          if (operationName != null && operationName.isNotEmpty) {
            descriptor = ' [$operationName]';
          } else if (label != null && label.isNotEmpty) {
            descriptor = ' [$label]';
          }

          logger.d('[JS/$pName HTTP] -> $method $url$descriptor');
          final uri = Uri.parse(url);
          final client = _getSharedHttpClient();
          final request = http.Request(method, uri);
          request.followRedirects = followRedirects;
          request.headers.addAll(headers);
          if (bodyBase64 != null && bodyBase64.isNotEmpty) {
            request.bodyBytes = bodyBase64.length > 32768
                ? await _runBase64DecodeIsolate(bodyBase64)
                : base64Decode(bodyBase64);
          } else if (body != null) {
            request.body = body;
          }
          final timeoutMs = ((map['timeoutMs'] as num?)?.toInt() ?? 30000)
              .clamp(1000, 120000);
          final requestTimeout = Duration(milliseconds: timeoutMs);
          final streamedResponse = await client.send(request).timeout(
                requestTimeout,
              );
          final response = await http.Response.fromStream(streamedResponse)
              .timeout(requestTimeout);
          logger.d(
            '[JS/$pName HTTP] <- $method $url$descriptor: status=${response.statusCode}',
          );

          final includeBase64 = _shouldIncludeBase64(
            responseType: responseType,
            headers: response.headers,
          );
          String? encodedBodyBase64;
          if (includeBase64) {
            final bytes = response.bodyBytes;
            encodedBodyBase64 = bytes.length > 32768
                ? await _runBase64EncodeIsolate(bytes)
                : base64Encode(bytes);
          }

          resolveJsCallback(runtime, cbId, {
            'status': response.statusCode,
            'body': includeBase64 ? '' : decodeResponseBody(response),
            'bodyBase64': ?encodedBodyBase64,
            'headers': response.headers,
          });
        } catch (e) {
          logger.e('[JS/$cartridgeName HTTP] Error requesting $url$descriptor: $e');
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'status': 500,
              'body': '',
              'bodyBase64': '',
              'error': e.toString(),
              'headers': {},
            });
          }
        }
      }());
      return '';
    });

    // 3. Service Session Vault
    runtime.onMessage('wisp_service_get_session', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;
          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'session': null,
                'error': authz.denialReason,
              });
            }
            return;
          }
          final session = await ServiceSessionManager.instance.getSession(sId);
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'session': session});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'session': null, 'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_service_set_session', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;
          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'success': false,
                'error': authz.denialReason,
              });
            }
            return;
          }
          final session = (map['session'] as Map?)?.cast<String, dynamic>() ?? {};
          await ServiceSessionManager.instance.setSession(sId, session);
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': true});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': false, 'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_service_clear_session', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;
          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'success': false,
                'error': authz.denialReason,
              });
            }
            return;
          }
          await ServiceSessionManager.instance.clearSession(sId);
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': true});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': false, 'error': e.toString()});
          }
        }
      }());
      return '';
    });

    // 4. Refresh Lock (Host-level Mutex)
    runtime.onMessage('wisp_service_refresh_lock', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;

          if (cbId == null) return;

          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            resolveJsCallback(runtime, cbId, {'error': authz.denialReason});
            return;
          }

          logger.i('[JS/$cartridgeName] Requesting refresh lock for service "$sId"...');
          final result = await ServiceSessionManager.instance.withRefreshLock(
            sId,
            () async {
              // Execute the callback in JS
              final fnCompleter = Completer<Map<String, dynamic>?>();
              refreshFnCompleters[cbId!] = fnCompleter;
              try {
                final evalRes = runtime.evaluate(
                  'globalThis.__wisp_run_refresh_fn($cbId); undefined;',
                );
                if (runtime is QuickJsRuntime2) {
                  JSRef.freeRecursive(evalRes.rawResult);
                }
                if (evalRes.isError) {
                  throw Exception(
                    'JS refresh callback error: ${evalRes.stringResult}',
                  );
                }
                runtime.executePendingJob();
                return await fnCompleter.future.timeout(
                  const Duration(seconds: 60),
                  onTimeout: () => throw TimeoutException(
                    'JS refresh callback timed out after 60s',
                  ),
                );
              } finally {
                refreshFnCompleters.remove(cbId);
              }
            },
          );

          resolveJsCallback(runtime, cbId, {'session': result});
        } catch (e) {
          logger.e('[JS/$cartridgeName] Error in withRefreshLock: $e');
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_service_refresh_done', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final cbId = map['cbId'] as int?;
        if (cbId != null) {
          final fnCompleter = refreshFnCompleters.remove(cbId);
          if (fnCompleter != null && !fnCompleter.isCompleted) {
            if (map.containsKey('error') && map['error'] != null) {
              fnCompleter.completeError(Exception(map['error']));
            } else {
              final result = map['result'] as Map?;
              fnCompleter.complete(result?.cast<String, dynamic>());
            }
          }
        }
      } catch (e) {
        logger.e('[JS/$cartridgeName] Error in refresh_done: $e');
      }
      return '';
    });

    // 5. Crypto Bridges
    runtime.onMessage('wisp_crypto_totp', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final secret = map['secret'] as String? ?? '';
        final digits = map['digits'] as int? ?? 6;
        final interval = map['interval'] as int? ?? 30;
        final otp = CryptoBridgeUtils.generateTotp(
          secret,
          digits: digits,
          interval: interval,
        );
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'otp': otp}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'otp': '',
              'error': err,
            }),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_md5', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final text = map['text'] as String? ?? '';
        final hash = CryptoBridgeUtils.md5Hex(text);
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'hash': hash}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'hash': '',
              'error': err,
            }),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_sha1', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final text = map['text'] as String? ?? '';
        final hash = CryptoBridgeUtils.sha1Hex(text);
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'hash': hash}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'hash': '',
              'error': err,
            }),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_sha256', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final text = map['text'] as String? ?? '';
        final hash = CryptoBridgeUtils.sha256Hex(text);
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'hash': hash}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'hash': '',
              'error': err,
            }),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_hmac_sha1', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final key = map['key'] as String? ?? '';
        final data = map['data'] as String? ?? '';
        final hash = CryptoBridgeUtils.hmacSha1Hex(key, data);
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'hash': hash}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'hash': '',
              'error': err,
            }),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_random_hex', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final length = map['length'] as int? ?? 32;
        final hex = CryptoBridgeUtils.randomHex(length);
        if (cbId != null) {
          resolveJsCallback(runtime, cbId, {'hex': hex});
        }
      } catch (e) {
        if (cbId != null) {
          resolveJsCallback(runtime, cbId, {'hex': '', 'error': e.toString()});
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_generate_p256_keypair', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final res = await Isolate.run(JumoCryptoUtils.generateP256KeyPair);
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, res);
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_crypto_create_dpop_proof', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final privateKeyHex = map['privateKeyHex'] as String;
          final publicKey = map['publicKey'] as String;
          final method = (map['method'] as String?) ?? 'POST';
          final url = map['url'] as String;
          final nonce = map['nonce'] as String?;
          final proof = await _runCreateDpopProofIsolate(
            privateKeyHex: privateKeyHex,
            publicKeyB64Url: publicKey,
            method: method,
            url: url,
            nonce: nonce,
          );
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'proof': proof});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_crypto_decrypt_ecdh_aes_gcm', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final params = <String, dynamic>{
            'clientPrivHex': map['clientPrivHex'] as String,
            'serverPubKey': map['serverPubKey'] as String,
            'bodyB64': map['bodyB64'] as String,
            'salt': map['salt'] as String? ?? '',
            'info': map['info'] as String? ?? '',
            'aad': map['aad'] as String? ?? '',
            'gunzip': map['gunzip'] as bool? ?? true,
            'parseJson': map['parseJson'] as bool? ?? true,
          };

          final result = await _runDecryptEcdhAesGcmIsolate(params);

          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'result': result});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    // 6. Generic Auth Webview Dialog
    runtime.onMessage('wisp_auth_open_login', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final url = map['url'] as String?;
          final title = map['title'] as String? ?? 'Login';
          final targetCookies =
              (map['targetCookies'] as List?)?.map((e) => e.toString()).toList() ??
                  [];
          final redirectUrlPrefix = map['redirectUrlPrefix'] as String?;
          final requiredHost = map['requiredHost'] as String?;
          final cookieUrls =
              (map['cookieUrls'] as List?)?.map((e) => e.toString()).toList() ??
                  const <String>[];

          if (url == null || cbId == null) {
            throw ArgumentError('url and cbId are required for wisp_auth_open_login');
          }

          final isMobile = isMobilePlatform;
          final navigator = isMobile
              ? (NavigationHistory.instance.rootNavigatorKey.currentState ??
                  NavigationHistory.instance.navigatorKey.currentState)
              : (NavigationHistory.instance.navigatorKey.currentState ??
                  NavigationHistory.instance.rootNavigatorKey.currentState);
          if (navigator == null) {
            throw StateError('No navigator available for login modal');
          }

          final result = await navigator.push<Map<String, dynamic>>(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => AuthWebviewDialog(
                initialUrl: url,
                title: title,
                targetCookies: targetCookies,
                redirectUrlPrefix: redirectUrlPrefix,
                requiredHost: requiredHost,
                cookieUrls: cookieUrls,
              ),
            ),
          );

          resolveJsCallback(runtime, cbId, result ?? {});
        } catch (e) {
          logger.e('[JS/$cartridgeName] Error opening login webview: $e');
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_auth_prompt_input', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final title = map['title'] as String? ?? 'Input';
          final description = map['description'] as String?;
          final label = map['label'] as String? ?? 'Key';
          final hint = map['hint'] as String?;
          final defaultValue = map['defaultValue'] as String?;
          final link = map['link'] as String?;
          final linkText = map['linkText'] as String?;
          final isSecret = map['isSecret'] == true;

          final navContext =
              NavigationHistory.instance.rootNavigatorKey.currentContext ??
              NavigationHistory.instance.navigatorKey.currentContext;
          if (navContext == null) {
            throw StateError('No navigation context available for input dialog');
          }

          final result = await showDialog<String>(
            context: navContext,
            builder: (_) => AuthInputDialog(
              title: title,
              description: description,
              label: label,
              hint: hint,
              defaultValue: defaultValue,
              link: link,
              linkText: linkText,
              isSecret: isSecret,
            ),
          );

          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'value': result,
              'cancelled': result == null,
            });
          }
        } catch (e) {
          logger.e('[JS/$cartridgeName] Error opening input dialog: $e');
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString(), 'cancelled': true});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_auth_device_login', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final title = map['title'] as String? ?? 'Log in';
          final userCode = map['userCode'] as String? ?? '';
          final verificationUri = map['verificationUri'] as String? ?? '';
          final verificationUriComplete = map['verificationUriComplete'] as String?;
          final tokenUrl = map['tokenUrl'] as String? ?? '';
          final deviceCode = map['deviceCode'] as String? ?? '';
          final clientId = map['clientId'] as String? ?? '';
          final intervalSecs = (map['intervalSecs'] as num?)?.toInt() ?? 5;
          final expiresInSecs = (map['expiresInSecs'] as num?)?.toInt() ?? 300;
          final userAgent = map['userAgent'] as String? ?? 'wisp';
          final description = map['description'] as String?;
          final clientToken = map['clientToken'] as String?;
          final dpopPrivateKeyHex = map['dpopPrivateKeyHex'] as String?;
          final dpopPublicKey = map['dpopPublicKey'] as String?;

          if (userCode.isEmpty ||
              verificationUri.isEmpty ||
              tokenUrl.isEmpty ||
              deviceCode.isEmpty ||
              clientId.isEmpty) {
            throw ArgumentError('Missing required fields for wisp_auth_device_login');
          }

          final navContext =
              NavigationHistory.instance.rootNavigatorKey.currentContext ??
              NavigationHistory.instance.navigatorKey.currentContext;
          if (navContext == null) {
            throw StateError('No navigation context available for device login dialog');
          }

          final result = await showDialog<Map<String, dynamic>>(
            context: navContext,
            barrierDismissible: false,
            builder: (_) => AuthDeviceCodeDialog(
              title: title,
              userCode: userCode,
              verificationUri: verificationUri,
              verificationUriComplete: verificationUriComplete,
              tokenUrl: tokenUrl,
              deviceCode: deviceCode,
              clientId: clientId,
              intervalSecs: intervalSecs,
              expiresInSecs: expiresInSecs,
              userAgent: userAgent,
              description: description,
              clientToken: clientToken,
              dpopPrivateKeyHex: dpopPrivateKeyHex,
              dpopPublicKey: dpopPublicKey,
            ),
          );

          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'result': result,
              'cancelled': result == null,
            });
          }
        } catch (e) {
          logger.e('[JS/$cartridgeName] Error opening device login dialog: $e');
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString(), 'cancelled': true});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_crypto_sha1_bytes', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final dataB64 = map['dataBase64'] as String? ?? '';
        final dataBytes = dataB64.isEmpty ? Uint8List(0) : base64Decode(dataB64);
        final digest = CryptoBridgeUtils.sha1Bytes(dataBytes);
        if (cbId != null) {
          final targetCbId = cbId;
          final digestB64 = base64Encode(digest);
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'bytesBase64': digestB64,
            }),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'error': err}),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_hmac_sha1_bytes', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final keyB64 = map['keyBase64'] as String? ?? '';
        final dataB64 = map['dataBase64'] as String? ?? '';
        final keyBytes = keyB64.isEmpty ? Uint8List(0) : base64Decode(keyB64);
        final dataBytes = dataB64.isEmpty ? Uint8List(0) : base64Decode(dataB64);
        final mac = CryptoBridgeUtils.hmacSha1Bytes(keyBytes, dataBytes);
        if (cbId != null) {
          final targetCbId = cbId;
          final macB64 = base64Encode(mac);
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'bytesBase64': macB64}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'error': err}),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_mod_pow', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final baseHex = map['baseHex'] as String? ?? '';
        final expHex = map['expHex'] as String? ?? '';
        final modHex = map['modHex'] as String? ?? '';
        final padBytes = (map['padBytes'] as num?)?.toInt();
        final hex = CryptoBridgeUtils.modPowHex(
          baseHex,
          expHex,
          modHex,
          padBytes: padBytes,
        );
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'hex': hex}),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'error': err}),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_crypto_gunzip', (dynamic args) {
      int? cbId;
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        cbId = map['cbId'] as int?;
        final dataB64 = map['dataBase64'] as String? ?? '';
        final compressed =
            dataB64.isEmpty ? Uint8List(0) : base64Decode(dataB64);
        final decoded = _gunzipBounded(compressed);
        if (cbId != null) {
          final targetCbId = cbId;
          final decodedB64 = base64Encode(decoded);
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {
              'bytesBase64': decodedB64,
            }),
          );
        }
      } catch (e) {
        if (cbId != null) {
          final targetCbId = cbId;
          final err = e.toString();
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'error': err}),
          );
        }
      }
      return '';
    });

    runtime.onMessage('wisp_timer_set', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final timerId = (map['timerId'] as num?)?.toInt();
        final delayMs = ((map['delayMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000);
        if (timerId == null) return '';
        final timers = _getTimers(runtime);
        timers.remove(timerId)?.cancel();
        timers[timerId] = Timer(Duration(milliseconds: delayMs), () {
          timers.remove(timerId);
          try {
            final res = runtime.evaluate(
              'globalThis.__wisp_fire_timer && globalThis.__wisp_fire_timer($timerId); undefined;',
            );
            if (runtime is QuickJsRuntime2) {
              JSRef.freeRecursive(res.rawResult);
            }
            _drainRuntimeJobs(runtime);
          } catch (e) {
            logger.e('[JsCartridgeBridge] Error firing timer $timerId: $e');
          }
        });
      } catch (e) {
        logger.e('[JsCartridgeBridge] Error scheduling timer: $e');
      }
      return '';
    });

    runtime.onMessage('wisp_timer_clear', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final timerId = (map['timerId'] as num?)?.toInt();
        if (timerId != null) {
          _getTimers(runtime).remove(timerId)?.cancel();
        }
      } catch (_) {}
      return '';
    });

    runtime.onMessage('wisp_ws_connect', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final authz =
              _authorizePermission(runtime, map, 'websocket', cartridgeId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {'error': authz.denialReason});
            }
            return;
          }
          final url = map['url'] as String? ?? '';
          final headers =
              (map['headers'] as Map?)?.cast<String, String>() ?? const {};
          final timeoutMs = ((map['timeoutMs'] as num?)?.toInt() ?? 15000)
              .clamp(1000, 30000);
          final targetCbId = cbId;
          await _getWsBridge(runtime).connect(
            ownerKey: authz.ownerKey!,
            url: url,
            headers: headers,
            timeout: Duration(milliseconds: timeoutMs),
            onConnected: (wsId) {
              if (targetCbId != null) {
                resolveJsCallback(runtime, targetCbId, {'wsId': wsId});
              }
            },
            onEvent: (wsId, event) {
              dispatchWsEvent(runtime, wsId, event);
            },
          );
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_ws_send', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final cbId = map['cbId'] as int?;
        final authz =
            _authorizePermission(runtime, map, 'websocket', cartridgeId);
        if (authz.denialReason != null) {
          logger.w('[JsCartridgeBridge] ${authz.denialReason}');
          if (cbId != null) {
            final targetCbId = cbId;
            final reason = authz.denialReason;
            scheduleMicrotask(
              () => resolveJsCallback(runtime, targetCbId, {'error': reason}),
            );
          }
          return '';
        }
        final wsId = (map['wsId'] as num?)?.toInt() ?? -1;
        final data = map['data'] as String?;
        final dataB64 = map['dataBase64'] as String?;
        final bytes =
            (dataB64 != null && dataB64.isNotEmpty) ? base64Decode(dataB64) : null;
        _getWsBridge(runtime).send(
          ownerKey: authz.ownerKey!,
          wsId: wsId,
          data: bytes == null ? data : null,
          bytes: bytes,
        );
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'success': true}),
          );
        }
      } catch (e) {
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          final cbId = map['cbId'] as int?;
          if (cbId != null) {
            final targetCbId = cbId;
            final err = e.toString();
            scheduleMicrotask(
              () => resolveJsCallback(runtime, targetCbId, {'error': err}),
            );
          }
        } catch (_) {}
      }
      return '';
    });

    runtime.onMessage('wisp_ws_close', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final cbId = map['cbId'] as int?;
        final authz =
            _authorizePermission(runtime, map, 'websocket', cartridgeId);
        if (authz.denialReason != null) {
          logger.w('[JsCartridgeBridge] ${authz.denialReason}');
          if (cbId != null) {
            final targetCbId = cbId;
            final reason = authz.denialReason;
            scheduleMicrotask(
              () => resolveJsCallback(runtime, targetCbId, {'error': reason}),
            );
          }
          return '';
        }
        final wsId = (map['wsId'] as num?)?.toInt() ?? -1;
        final code = (map['code'] as num?)?.toInt();
        final reason = map['reason'] as String?;
        _getWsBridge(runtime).close(
          ownerKey: authz.ownerKey!,
          wsId: wsId,
          code: code,
          reason: reason,
        );
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'success': true}),
          );
        }
      } catch (e) {
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          final cbId = map['cbId'] as int?;
          if (cbId != null) {
            final targetCbId = cbId;
            final err = e.toString();
            scheduleMicrotask(
              () => resolveJsCallback(runtime, targetCbId, {'error': err}),
            );
          }
        } catch (_) {}
      }
      return '';
    });

    runtime.onMessage('wisp_net_connect', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final authz = _authorizePermission(runtime, map, 'tcp', cartridgeId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {'error': authz.denialReason});
            }
            return;
          }
          final host = map['host'] as String? ?? '';
          final port = (map['port'] as num?)?.toInt() ?? 0;
          final timeoutMs = ((map['timeoutMs'] as num?)?.toInt() ?? 10000)
              .clamp(1000, 25000);
          final socketId = await _getTcpBridge(runtime).connect(
            ownerKey: authz.ownerKey!,
            host: host,
            port: port,
            timeout: Duration(milliseconds: timeoutMs),
          );
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'socketId': socketId});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_net_write', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final authz = _authorizePermission(runtime, map, 'tcp', cartridgeId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {'error': authz.denialReason});
            }
            return;
          }
          final socketId = (map['socketId'] as num?)?.toInt() ?? -1;
          final dataB64 = map['dataBase64'] as String? ?? '';
          final timeoutMs = ((map['timeoutMs'] as num?)?.toInt() ?? 5000)
              .clamp(500, 25000);
          final bytes = dataB64.isEmpty ? Uint8List(0) : base64Decode(dataB64);
          await _getTcpBridge(runtime).write(
            ownerKey: authz.ownerKey!,
            socketId: socketId,
            bytes: bytes,
            timeout: Duration(milliseconds: timeoutMs),
          );
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': true});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_net_read_exact', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final authz = _authorizePermission(runtime, map, 'tcp', cartridgeId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {'error': authz.denialReason});
            }
            return;
          }
          final socketId = (map['socketId'] as num?)?.toInt() ?? -1;
          final length = (map['length'] as num?)?.toInt() ?? 0;
          final timeoutMs = ((map['timeoutMs'] as num?)?.toInt() ?? 10000)
              .clamp(500, 25000);
          final bytes = await _getTcpBridge(runtime).readExact(
            ownerKey: authz.ownerKey!,
            socketId: socketId,
            length: length,
            timeout: Duration(milliseconds: timeoutMs),
          );
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'dataBase64': base64Encode(bytes),
            });
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_net_close', (dynamic args) {
      try {
        final map = args is String
            ? jsonDecode(args) as Map<String, dynamic>
            : (args as Map).cast<String, dynamic>();
        final cbId = map['cbId'] as int?;
        final authz = _authorizePermission(runtime, map, 'tcp', cartridgeId);
        if (authz.denialReason != null) {
          logger.w('[JsCartridgeBridge] ${authz.denialReason}');
          if (cbId != null) {
            final targetCbId = cbId;
            final reason = authz.denialReason;
            scheduleMicrotask(
              () => resolveJsCallback(runtime, targetCbId, {'error': reason}),
            );
          }
          return '';
        }
        final socketId = (map['socketId'] as num?)?.toInt() ?? -1;
        _getTcpBridge(runtime).close(
          ownerKey: authz.ownerKey!,
          socketId: socketId,
        );
        if (cbId != null) {
          final targetCbId = cbId;
          scheduleMicrotask(
            () => resolveJsCallback(runtime, targetCbId, {'success': true}),
          );
        }
      } catch (e) {
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          final cbId = map['cbId'] as int?;
          if (cbId != null) {
            final targetCbId = cbId;
            final err = e.toString();
            scheduleMicrotask(
              () => resolveJsCallback(runtime, targetCbId, {'error': err}),
            );
          }
        } catch (_) {}
      }
      return '';
    });

    // 7. Generic Storage
    runtime.onMessage('wisp_storage_get', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final key = map['key'] as String?;
          final storageAuthz = _authorizeStorageAccess(runtime, map, cartridgeId);
          if (storageAuthz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${storageAuthz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'value': null,
                'error': storageAuthz.denialReason,
              });
            }
            return;
          }
          final pId = storageAuthz.storageNamespace ?? cartridgeId;
          if (key != null && cbId != null) {
            final prefs = await SharedPreferences.getInstance();
            final val = prefs.getString('wisp_storage_${pId}_$key');
            resolveJsCallback(runtime, cbId, {'value': val});
          } else if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'value': null,
              'error': 'Invalid storage key',
            });
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'value': null, 'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_storage_set', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final key = map['key'] as String?;
          final value = map['value'] as String?;
          final storageAuthz = _authorizeStorageAccess(runtime, map, cartridgeId);
          if (storageAuthz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${storageAuthz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'success': false,
                'error': storageAuthz.denialReason,
              });
            }
            return;
          }
          final pId = storageAuthz.storageNamespace ?? cartridgeId;
          if (key != null && value != null && cbId != null) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('wisp_storage_${pId}_$key', value);
            resolveJsCallback(runtime, cbId, {'success': true});
          } else if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'success': false,
              'error': 'Invalid storage key or value',
            });
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': false, 'error': e.toString()});
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_storage_delete', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final key = map['key'] as String?;
          final storageAuthz = _authorizeStorageAccess(runtime, map, cartridgeId);
          if (storageAuthz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${storageAuthz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'success': false,
                'error': storageAuthz.denialReason,
              });
            }
            return;
          }
          final pId = storageAuthz.storageNamespace ?? cartridgeId;
          if (key != null && cbId != null) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove('wisp_storage_${pId}_$key');
            resolveJsCallback(runtime, cbId, {'success': true});
          } else if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'success': false,
              'error': 'Invalid storage key',
            });
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': false, 'error': e.toString()});
          }
        }
      }());
      return '';
    });

    // 7. Auth Delegation Bridges
    runtime.onMessage('wisp_auth_get_tokens', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;
          final forceRefresh = map['forceRefresh'] == true;
          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'tokens': null,
                'error': authz.denialReason,
              });
            }
            return;
          }

          final tokens = await AuthSourceManager.instance.getTokens(
            sId,
            forceRefresh: forceRefresh,
          );
          if (cbId != null) {
            if (tokens != null) {
              resolveJsCallback(runtime, cbId, {'tokens': tokens});
            } else {
              final session =
                  await ServiceSessionManager.instance.getSession(sId);
              if (session != null && session['accessToken'] != null) {
                resolveJsCallback(runtime, cbId, {'tokens': session});
              } else {
                resolveJsCallback(runtime, cbId, {
                  'tokens': null,
                  'error': 'Failed to obtain tokens for $sId',
                });
              }
            }
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'tokens': null,
              'error': e.toString(),
            });
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_auth_login', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;
          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'success': false,
                'error': authz.denialReason,
              });
            }
            return;
          }
          await AuthSourceManager.instance.login(sId);
          final session = await ServiceSessionManager.instance.getSession(sId);
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'success': session != null,
              'session': session,
            });
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'success': false,
              'error': e.toString(),
            });
          }
        }
      }());
      return '';
    });

    runtime.onMessage('wisp_auth_logout', (dynamic args) {
      unawaited(() async {
        int? cbId;
        try {
          final map = args is String
              ? jsonDecode(args) as Map<String, dynamic>
              : (args as Map).cast<String, dynamic>();
          cbId = map['cbId'] as int?;
          final sId = map['serviceId'] as String? ?? effectiveServiceId;
          final authz = _authorizeServiceAccess(runtime, map, sId);
          if (authz.denialReason != null) {
            logger.w('[JsCartridgeBridge] ${authz.denialReason}');
            if (cbId != null) {
              resolveJsCallback(runtime, cbId, {
                'success': false,
                'error': authz.denialReason,
              });
            }
            return;
          }
          await AuthSourceManager.instance.logout(sId);
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {'success': true});
          }
        } catch (e) {
          if (cbId != null) {
            resolveJsCallback(runtime, cbId, {
              'success': false,
              'error': e.toString(),
            });
          }
        }
      }());
      return '';
    });

    // 9. Inject standard global environment and polyfills
    final initEvalRes = runtime.evaluate('''
      globalThis.__wisp_pending_callbacks = {};
      globalThis.__wisp_pending_callback_deadlines = {};
      globalThis.__wisp_pending_refresh_fns = {};
      globalThis.__wisp_callback_counter = 0;

      globalThis.__wisp_register_callback = function(cbId, fn, ttlMs) {
        globalThis.__wisp_pending_callbacks[cbId] = fn;
        if (typeof ttlMs === 'number' && ttlMs > 0) {
          globalThis.__wisp_pending_callback_deadlines[cbId] = Date.now() + ttlMs;
        }
      };

      globalThis.__wisp_resolve_callback = function(cbId, dataStr) {
        try {
          delete globalThis.__wisp_pending_callback_deadlines[cbId];
          delete globalThis.__wisp_pending_refresh_fns[cbId];
          var cb = globalThis.__wisp_pending_callbacks[cbId];
          if (cb) {
            delete globalThis.__wisp_pending_callbacks[cbId];
            var data = typeof dataStr === 'string' ? JSON.parse(dataStr) : dataStr;
            cb(data);
          }
        } catch (e) {
          console.error('Error in __wisp_resolve_callback: ' + e);
        }
      };

      globalThis.__wisp_prune_stale_callbacks = function(nowMs) {
        var now = typeof nowMs === 'number' ? nowMs : Date.now();
        var deadlines = globalThis.__wisp_pending_callback_deadlines;
        if (!deadlines) return 0;
        var keys = Object.keys(deadlines);
        var pruned = 0;
        for (var i = 0; i < keys.length; i++) {
          var key = keys[i];
          if (deadlines[key] <= now) {
            delete deadlines[key];
            delete globalThis.__wisp_pending_refresh_fns[key];
            var cb = globalThis.__wisp_pending_callbacks[key];
            delete globalThis.__wisp_pending_callbacks[key];
            pruned++;
            if (typeof cb === 'function') {
              try {
                cb({ error: 'JS bridge callback timed out' });
              } catch (_) {}
            }
          }
        }
        return pruned;
      };

      globalThis.__wisp_run_refresh_fn = function(cbId) {
        try {
          var fn = globalThis.__wisp_pending_refresh_fns[cbId];
          if (fn) {
            delete globalThis.__wisp_pending_refresh_fns[cbId];
            Promise.resolve(fn()).then(function(result) {
              sendMessage('wisp_service_refresh_done', JSON.stringify({ cbId: cbId, result: result }));
            }).catch(function(err) {
              sendMessage('wisp_service_refresh_done', JSON.stringify({ cbId: cbId, error: String(err) }));
            });
          } else {
            sendMessage('wisp_service_refresh_done', JSON.stringify({ cbId: cbId, error: 'Missing refresh callback' }));
          }
        } catch (e) {
          sendMessage('wisp_service_refresh_done', JSON.stringify({ cbId: cbId, error: String(e) }));
        }
      };

      globalThis.console = {
        log: function(msg) { sendMessage('wisp_log', JSON.stringify({ level: 'info', msg: String(msg) })); },
        error: function(msg) { sendMessage('wisp_log', JSON.stringify({ level: 'error', msg: String(msg) })); },
        warn: function(msg) { sendMessage('wisp_log', JSON.stringify({ level: 'warn', msg: String(msg) })); },
        debug: function(msg) { sendMessage('wisp_log', JSON.stringify({ level: 'debug', msg: String(msg) })); }
      };

      if (typeof atob === 'undefined') {
        globalThis.atob = (function() {
          var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
          var lookup = new Int16Array(128);
          for (var i = 0; i < 128; i++) lookup[i] = -1;
          for (var j = 0; j < chars.length; j++) lookup[chars.charCodeAt(j)] = j;
          return function(b64) {
            var str = String(b64).replace(/[\\s=]+\$/g, '');
            var parts = [];
            var chunk = [];
            var bc = 0, bs = 0;
            for (var idx = 0; idx < str.length; idx++) {
              var code = str.charCodeAt(idx);
              var buffer = code < 128 ? lookup[code] : -1;
              if (buffer === -1) continue;
              bs = (bc % 4) ? (bs * 64 + buffer) : buffer;
              if (bc++ % 4) {
                chunk.push(255 & (bs >> ((-2 * bc) & 6)));
                if (chunk.length >= 4096) {
                  parts.push(String.fromCharCode.apply(null, chunk));
                  chunk.length = 0;
                }
              }
            }
            if (chunk.length > 0) {
              parts.push(String.fromCharCode.apply(null, chunk));
            }
            return parts.join('');
          };
        })();
      }

      if (typeof btoa === 'undefined') {
        globalThis.btoa = (function() {
          var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
          return function(bin) {
            var str = String(bin);
            var len = str.length;
            var parts = [];
            var chunk = [];
            for (var i = 0; i < len; i += 3) {
              var c1 = str.charCodeAt(i);
              if (c1 > 0xFF) throw new Error('btoa failed: character outside Latin1');
              var has2 = i + 1 < len;
              var has3 = i + 2 < len;
              var c2 = has2 ? str.charCodeAt(i + 1) : 0;
              var c3 = has3 ? str.charCodeAt(i + 2) : 0;
              if (c2 > 0xFF || c3 > 0xFF) throw new Error('btoa failed: character outside Latin1');
              var n = (c1 << 16) | (c2 << 8) | c3;
              chunk.push(
                chars.charAt((n >> 18) & 63),
                chars.charAt((n >> 12) & 63),
                has2 ? chars.charAt((n >> 6) & 63) : '=',
                has3 ? chars.charAt(n & 63) : '='
              );
              if (chunk.length >= 4096) {
                parts.push(chunk.join(''));
                chunk.length = 0;
              }
            }
            if (chunk.length > 0) {
              parts.push(chunk.join(''));
            }
            return parts.join('');
          };
        })();
      }

      globalThis.__wisp_b64_to_utf8 = function(b64) {
        if (!b64) return '';
        var raw = atob(String(b64));
        var len = raw.length;
        var out = '';
        var rep = String.fromCharCode(0xFFFD);
        var i = 0;
        while (i < len) {
          var b0 = raw.charCodeAt(i++) & 0xFF;
          if (b0 < 0x80) {
            out += String.fromCharCode(b0);
          } else if ((b0 & 0xE0) === 0xC0) {
            if (i >= len) { out += rep; break; }
            var b1 = raw.charCodeAt(i) & 0xFF;
            if ((b1 & 0xC0) !== 0x80) { out += rep; continue; }
            i++;
            var cp2 = ((b0 & 0x1F) << 6) | (b1 & 0x3F);
            out += cp2 < 0x80 ? rep : String.fromCharCode(cp2);
          } else if ((b0 & 0xF0) === 0xE0) {
            if (i + 1 >= len) { out += rep; break; }
            var c1 = raw.charCodeAt(i) & 0xFF;
            var c2 = raw.charCodeAt(i + 1) & 0xFF;
            if ((c1 & 0xC0) !== 0x80 || (c2 & 0xC0) !== 0x80) { out += rep; continue; }
            i += 2;
            var cp3 = ((b0 & 0x0F) << 12) | ((c1 & 0x3F) << 6) | (c2 & 0x3F);
            if (cp3 < 0x800 || (cp3 >= 0xD800 && cp3 <= 0xDFFF)) {
              out += rep;
            } else {
              out += String.fromCharCode(cp3);
            }
          } else if ((b0 & 0xF8) === 0xF0) {
            if (i + 2 >= len) { out += rep; break; }
            var d1 = raw.charCodeAt(i) & 0xFF;
            var d2 = raw.charCodeAt(i + 1) & 0xFF;
            var d3 = raw.charCodeAt(i + 2) & 0xFF;
            if ((d1 & 0xC0) !== 0x80 || (d2 & 0xC0) !== 0x80 || (d3 & 0xC0) !== 0x80) { out += rep; continue; }
            i += 3;
            var cp4 = ((b0 & 0x07) << 18) | ((d1 & 0x3F) << 12) | ((d2 & 0x3F) << 6) | (d3 & 0x3F);
            if (cp4 < 0x10000 || cp4 > 0x10FFFF) {
              out += rep;
            } else {
              cp4 -= 0x10000;
              out += String.fromCharCode(0xD800 + (cp4 >> 10), 0xDC00 + (cp4 & 0x3FF));
            }
          } else {
            out += rep;
          }
        }
        return out;
      };

      globalThis.__wisp_utf8_to_b64 = function(str) {
        if (str === null || str === undefined) return '';
        var s = String(str);
        var bytes = [];
        for (var i = 0; i < s.length; i++) {
          var cp = s.charCodeAt(i);
          if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < s.length) {
            var next = s.charCodeAt(i + 1);
            if (next >= 0xDC00 && next <= 0xDFFF) {
              cp = 0x10000 + (((cp - 0xD800) << 10) | (next - 0xDC00));
              i++;
            } else {
              cp = 0xFFFD;
            }
          } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
            cp = 0xFFFD;
          }
          if (cp < 0x80) {
            bytes.push(cp);
          } else if (cp < 0x800) {
            bytes.push(0xC0 | (cp >> 6), 0x80 | (cp & 0x3F));
          } else if (cp < 0x10000) {
            bytes.push(0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
          } else {
            bytes.push(
              0xF0 | (cp >> 18),
              0x80 | ((cp >> 12) & 0x3F),
              0x80 | ((cp >> 6) & 0x3F),
              0x80 | (cp & 0x3F)
            );
          }
        }
        var parts = [];
        for (var j = 0; j < bytes.length; j += 4096) {
          var end = j + 4096 < bytes.length ? j + 4096 : bytes.length;
          parts.push(String.fromCharCode.apply(null, bytes.slice(j, end)));
        }
        return btoa(parts.join(''));
      };

      if (typeof Intl === 'undefined') {
        globalThis.Intl = {
          DateTimeFormat: function() {
            return {
              resolvedOptions: function() {
                var loc = globalThis.__wisp_locale || {};
                return {
                  timeZone: loc.timezone || 'UTC',
                  locale: loc.tag || 'en-US'
                };
              }
            };
          }
        };
      }

      if (typeof URL === 'undefined') {
        globalThis.URL = function(url, base) {
          var full = url;
          if (base) {
            var b = String(base).replace(/\\/+\$/, '');
            var u = String(url).replace(/^\\/+/, '');
            if (!String(url).match(/^https?:\\/\\//i)) {
              full = b + '/' + u;
            }
          }
          this.href = full;
          var match = full.match(/^(https?:\\/\\/[^\\/?#]+)([^?#]*)(\\?[^#]*)?(#.*)?/i);
          if (match) {
            this.origin = match[1];
            this.pathname = match[2] || '/';
            this.search = match[3] || '';
            this.hash = match[4] || '';
          } else {
            this.origin = '';
            this.pathname = full;
            this.search = '';
            this.hash = '';
          }
          this.toString = function() { return this.href; };
        };
      }

      if (typeof URLSearchParams === 'undefined') {
        globalThis.URLSearchParams = function(init) {
          var params = {};
          if (typeof init === 'string') {
            var str = init.replace(/^\\?/, '');
            var pairs = str.split('&');
            for (var i = 0; i < pairs.length; i++) {
              if (!pairs[i]) continue;
              var parts = pairs[i].split('=');
              params[decodeURIComponent(parts[0])] = decodeURIComponent(parts.slice(1).join('='));
            }
          } else if (init && typeof init === 'object') {
            for (var k in init) params[k] = String(init[k]);
          }
          this.get = function(name) { return params[name] !== undefined ? params[name] : null; };
          this.set = function(name, val) { params[name] = String(val); };
          this.toString = function() {
            var res = [];
            for (var k in params) res.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k]));
            return res.join('&');
          };
        };
      }

      globalThis.__wisp_bytes_to_b64 = function(bytes) {
        if (!bytes || bytes.length === 0) return '';
        if (typeof bytes === 'string') return bytes;
        var arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
        var parts = [];
        for (var i = 0; i < arr.length; i += 4096) {
          var end = i + 4096 < arr.length ? i + 4096 : arr.length;
          parts.push(String.fromCharCode.apply(null, arr.subarray(i, end)));
        }
        return btoa(parts.join(''));
      };

      globalThis.__wisp_b64_to_bytes = function(b64) {
        if (!b64) return new Uint8Array(0);
        var raw = atob(String(b64));
        var arr = new Uint8Array(raw.length);
        for (var i = 0; i < raw.length; i++) arr[i] = raw.charCodeAt(i) & 0xff;
        return arr;
      };

      globalThis.__wisp_timer_counter = globalThis.__wisp_timer_counter || 0;
      globalThis.__wisp_timers = globalThis.__wisp_timers || {};
      globalThis.__wisp_fire_timer = function(timerId) {
        var fn = globalThis.__wisp_timers[timerId];
        if (!fn) return;
        delete globalThis.__wisp_timers[timerId];
        try { fn(); } catch (e) { console.error('Error in setTimeout callback: ' + e); }
      };
      // Always override flutter_js's built-in setTimeout stub (which lacks
      // clearTimeout, timer IDs, and microtask draining).
      globalThis.setTimeout = function(fn, delayMs) {
        if (typeof fn !== 'function') return 0;
        var timerId = ++globalThis.__wisp_timer_counter;
        globalThis.__wisp_timers[timerId] = fn;
        sendMessage('wisp_timer_set', JSON.stringify({
          timerId: timerId,
          delayMs: Number(delayMs) || 0
        }));
        return timerId;
      };
      globalThis.clearTimeout = function(timerId) {
        if (!timerId) return;
        delete globalThis.__wisp_timers[timerId];
        sendMessage('wisp_timer_clear', JSON.stringify({ timerId: Number(timerId) }));
      };

      globalThis.__wisp_ws_listeners = globalThis.__wisp_ws_listeners || {};
      globalThis.__wisp_dispatch_ws_event = function(wsId, event) {
        var evt = typeof event === 'string' ? JSON.parse(event) : event;
        var list = globalThis.__wisp_ws_listeners[wsId];
        if (!list) return;
        var copy = list.slice();
        for (var i = 0; i < copy.length; i++) {
          try { copy[i](evt); } catch (e) { console.error('Error in ws listener: ' + e); }
        }
        if (evt && evt.type === 'close') {
          delete globalThis.__wisp_ws_listeners[wsId];
        }
      };

      globalThis.__wisp_locale = ${toAsciiJsonLiteral(AppLocaleService.instance.current.toJsJson())};
      globalThis.__wisp_locale_listeners = globalThis.__wisp_locale_listeners || [];
      globalThis.__wisp_set_locale = function(next) {
        if (!next || typeof next !== 'object') return;
        globalThis.__wisp_locale = {
          tag: String(next.tag || 'en-US'),
          language: String(next.language || 'en'),
          region: String(next.region || ''),
          market: String(next.market || ''),
          timezone: String(next.timezone || 'UTC'),
          acceptLanguage: String(next.acceptLanguage || 'en-US,en;q=0.9'),
          systemTag: String(next.systemTag || 'en-US'),
          isRtl: Boolean(next.isRtl)
        };
        var snapshot = Object.assign({}, globalThis.__wisp_locale);
        var list = globalThis.__wisp_locale_listeners.slice();
        for (var i = 0; i < list.length; i++) {
          try { list[i](snapshot); } catch (e) {
            if (typeof console !== 'undefined' && console.warn) {
              console.warn('[wisp.locale] onChange listener error: ' + e);
            }
          }
        }
      };

      globalThis.wisp = {
        locale: {
          get tag() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.tag) || 'en-US'; },
          get language() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.language) || 'en'; },
          get region() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.region) || ''; },
          get market() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.market) || ''; },
          get timezone() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.timezone) || 'UTC'; },
          get acceptLanguage() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.acceptLanguage) || 'en-US,en;q=0.9'; },
          get systemTag() { return (globalThis.__wisp_locale && globalThis.__wisp_locale.systemTag) || 'en-US'; },
          get isRtl() { return Boolean(globalThis.__wisp_locale && globalThis.__wisp_locale.isRtl); },
          get: function() {
            return Object.assign({}, globalThis.__wisp_locale || {});
          },
          onChange: function(listener) {
            if (typeof listener !== 'function') return function() {};
            globalThis.__wisp_locale_listeners.push(listener);
            return function() {
              var idx = globalThis.__wisp_locale_listeners.indexOf(listener);
              if (idx >= 0) globalThis.__wisp_locale_listeners.splice(idx, 1);
            };
          }
        },
        fetch: function(url, options) {
          return new Promise(function(resolve) {
            var cbId = ++globalThis.__wisp_callback_counter;
            globalThis.__wisp_register_callback(cbId, function(res) {
              if (!res) res = { status: 500, headers: {}, body: '', bodyBase64: '' };
              resolve({
                status: res.status || 500,
                ok: (res.status >= 200 && res.status < 300),
                headers: res.headers || {},
                text: async function() {
                  if (res.body) return res.body;
                  if (res.bodyBase64) return globalThis.__wisp_b64_to_utf8(res.bodyBase64);
                  return '';
                },
                json: async function() {
                  var txt = res.body || (res.bodyBase64 ? globalThis.__wisp_b64_to_utf8(res.bodyBase64) : '{}');
                  return JSON.parse(txt || '{}');
                },
                base64: async function() {
                  if (res.bodyBase64) return res.bodyBase64;
                  if (res.body) return globalThis.__wisp_utf8_to_b64(res.body);
                  return '';
                },
                bytes: async function() {
                  var b64 = res.bodyBase64 || (res.body ? globalThis.__wisp_utf8_to_b64(res.body) : '');
                  if (!b64) return new Uint8Array(0);
                  var raw = atob(b64);
                  var arr = new Uint8Array(raw.length);
                  for (var i = 0; i < raw.length; i++) arr[i] = raw.charCodeAt(i);
                  return arr;
                }
              });
            }, 150000);
            var body = (options && options.body) || null;
            var bodyBase64 = (options && options.bodyBase64) || null;
            if (body && typeof Uint8Array !== 'undefined' && body instanceof Uint8Array) {
              var bParts = [];
              var bLen = body.length;
              for (var i = 0; i < bLen; i += 4096) {
                var end = i + 4096 < bLen ? i + 4096 : bLen;
                bParts.push(String.fromCharCode.apply(null, body.subarray(i, end)));
              }
              bodyBase64 = btoa(bParts.join(''));
              body = null;
            }
            var payload = {
              cbId: cbId,
              url: url,
              method: (options && options.method) || 'GET',
              headers: (options && options.headers) || {},
              body: body,
              bodyBase64: bodyBase64,
              responseType: (options && options.responseType) || null,
              label: (options && options.label) || null,
              redirect: (options && options.redirect) || null,
              followRedirects: (options && typeof options.followRedirects === 'boolean') ? options.followRedirects : null,
              timeoutMs: (options && options.timeoutMs) || null,
              cartridgeId: (options && options.__cartridgeId) || null,
              cartridgeName: (options && options.__cartridgeName) || null
            };
            sendMessage('wisp_fetch', JSON.stringify(payload));
          });
        },

        service: {
          getSession: function(serviceId, capToken) {
            var targetService = serviceId || '$effectiveServiceId';
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.session : null);
              }, 60000);
              sendMessage('wisp_service_get_session', JSON.stringify({ serviceId: targetService, __cap: capToken || null, cbId: cbId }));
            });
          },

          setSession: function(serviceId, sessionData, capToken) {
            var targetService = (typeof serviceId === 'string' && sessionData !== undefined) ? serviceId : '$effectiveServiceId';
            var data = sessionData !== undefined ? sessionData : serviceId;
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.success : false);
              }, 60000);
              sendMessage('wisp_service_set_session', JSON.stringify({ serviceId: targetService, session: data, __cap: capToken || null, cbId: cbId }));
            });
          },

          clearSession: function(serviceId, capToken) {
            var targetService = serviceId || '$effectiveServiceId';
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.success : false);
              }, 60000);
              sendMessage('wisp_service_clear_session', JSON.stringify({ serviceId: targetService, __cap: capToken || null, cbId: cbId }));
            });
          },

          withRefreshLock: function(serviceId, refreshCallback, capToken) {
            var targetService = (typeof serviceId === 'string' && typeof refreshCallback === 'function') ? serviceId : '$effectiveServiceId';
            var callback = typeof serviceId === 'function' ? serviceId : refreshCallback;
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_pending_refresh_fns[cbId] = callback;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) {
                  reject(new Error(res.error));
                } else {
                  resolve(res ? res.session : null);
                }
              }, 90000);
              sendMessage('wisp_service_refresh_lock', JSON.stringify({ serviceId: targetService, __cap: capToken || null, cbId: cbId }));
            });
          },

          getTokens: function(serviceId, options) {
            var targetService = (typeof serviceId === 'string' && options !== undefined) ? serviceId : '$effectiveServiceId';
            var opts = (typeof serviceId === 'object' && options === undefined) ? serviceId : (options || {});
            return globalThis.wisp.auth.getTokens(Object.assign({ serviceId: targetService }, opts));
          }
        },

        crypto: {
          generateTotp: function(base32Secret, options) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res ? res.otp : '');
              }, 60000);
              sendMessage('wisp_crypto_totp', JSON.stringify({
                cbId: cbId,
                secret: base32Secret,
                digits: (options && options.digits) || 6,
                interval: (options && options.interval) || 30
              }));
            });
          },
          totp: function(base32Secret, options) {
            return this.generateTotp(base32Secret, options);
          },
          hmacSha1: function(key, data) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res ? res.hash : '');
              }, 60000);
              sendMessage('wisp_crypto_hmac_sha1', JSON.stringify({ cbId: cbId, key: key, data: data }));
            });
          },
          sha1Bytes: function(data) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(globalThis.__wisp_b64_to_bytes(res ? res.bytesBase64 : ''));
              }, 30000);
              sendMessage('wisp_crypto_sha1_bytes', JSON.stringify({
                cbId: cbId,
                dataBase64: globalThis.__wisp_bytes_to_b64(data)
              }));
            });
          },
          gunzip: function(data) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(globalThis.__wisp_b64_to_bytes(res ? res.bytesBase64 : ''));
              }, 30000);
              sendMessage('wisp_crypto_gunzip', JSON.stringify({
                cbId: cbId,
                dataBase64: globalThis.__wisp_bytes_to_b64(data)
              }));
            });
          },
          hmacSha1Bytes: function(key, data) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(globalThis.__wisp_b64_to_bytes(res ? res.bytesBase64 : ''));
              }, 30000);
              sendMessage('wisp_crypto_hmac_sha1_bytes', JSON.stringify({
                cbId: cbId,
                keyBase64: globalThis.__wisp_bytes_to_b64(key),
                dataBase64: globalThis.__wisp_bytes_to_b64(data)
              }));
            });
          },
          modPow: function(baseHex, expHex, modHex, padBytes) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.hex : '');
              }, 30000);
              sendMessage('wisp_crypto_mod_pow', JSON.stringify({
                cbId: cbId,
                baseHex: String(baseHex || ''),
                expHex: String(expHex || ''),
                modHex: String(modHex || ''),
                padBytes: (padBytes !== undefined && padBytes !== null) ? Number(padBytes) : null
              }));
            });
          },
          md5: function(text) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res ? res.hash : '');
              }, 60000);
              sendMessage('wisp_crypto_md5', JSON.stringify({ cbId: cbId, text: text }));
            });
          },
          sha1: function(text) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res ? res.hash : '');
              }, 60000);
              sendMessage('wisp_crypto_sha1', JSON.stringify({ cbId: cbId, text: text }));
            });
          },
          sha256: function(text) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res ? res.hash : '');
              }, 60000);
              sendMessage('wisp_crypto_sha256', JSON.stringify({ cbId: cbId, text: text }));
            });
          },
          randomHex: function(length) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res ? res.hex : '');
              }, 60000);
              sendMessage('wisp_crypto_random_hex', JSON.stringify({ cbId: cbId, length: length || 32 }));
            });
          },
          generateP256KeyPair: function() {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res);
              }, 60000);
              sendMessage('wisp_crypto_generate_p256_keypair', JSON.stringify({ cbId: cbId }));
            });
          },
          createDpopProof: function(options) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.proof : '');
              }, 60000);
              sendMessage('wisp_crypto_create_dpop_proof', JSON.stringify({
                cbId: cbId,
                privateKeyHex: options && options.privateKeyHex,
                publicKey: options && options.publicKey,
                method: (options && options.method) || 'POST',
                url: options && options.url,
                nonce: (options && options.nonce) || null
              }));
            });
          },
          decryptEcdhAesGcm: function(options) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.result : null);
              }, 60000);
              sendMessage('wisp_crypto_decrypt_ecdh_aes_gcm', JSON.stringify({
                cbId: cbId,
                clientPrivHex: options.clientPrivHex,
                serverPubKey: options.serverPubKey,
                bodyB64: options.bodyB64,
                salt: options.salt || '',
                info: options.info || '',
                aad: options.aad || '',
                gunzip: options.gunzip !== undefined ? Boolean(options.gunzip) : true,
                parseJson: options.parseJson !== undefined ? Boolean(options.parseJson) : true
              }));
            });
          },
          decryptJumoPayload: function(options) {
            return globalThis.wisp.crypto.decryptEcdhAesGcm({
              clientPrivHex: options.clientPrivHex,
              serverPubKey: options.serverPubKey,
              bodyB64: options.bodyB64,
              salt: 'jumo-response-v1',
              info: 'fetch-json',
              aad: (options.url || '') + '\\n' + (options.nonce || ''),
              gunzip: true,
              parseJson: true
            });
          }
        },

        createConsole: function(cartridgeId, cartridgeName) {
          var formatArgs = function(args) {
            var parts = [];
            for (var i = 0; i < args.length; i++) {
              var v = args[i];
              if (typeof v === 'object' && v !== null) {
                try { parts.push(JSON.stringify(v)); } catch (_) { parts.push(String(v)); }
              } else {
                parts.push(String(v));
              }
            }
            return parts.join(' ');
          };
          var emit = function(level, args) {
            sendMessage('wisp_log', JSON.stringify({
              level: level,
              msg: formatArgs(args),
              cartridgeId: cartridgeId,
              cartridgeName: cartridgeName
            }));
          };
          return {
            log: function() { emit('info', arguments); },
            info: function() { emit('info', arguments); },
            warn: function() { emit('warn', arguments); },
            error: function() { emit('error', arguments); },
            debug: function() { emit('debug', arguments); }
          };
        },

        createScope: function(cartridgeId, cartridgeName, serviceId, capToken) {
          var scope = Object.create(globalThis.wisp);
          scope.fetch = function(url, options) {
            var merged = Object.assign({}, options || {}, {
              __cartridgeId: cartridgeId,
              __cartridgeName: cartridgeName
            });
            return globalThis.wisp.fetch(url, merged);
          };
          scope.storage = {
            get: function(key) {
              return globalThis.wisp.storage.get(key, cartridgeId, capToken);
            },
            set: function(key, val) {
              return globalThis.wisp.storage.set(key, val, cartridgeId, capToken);
            },
            delete: function(key) {
              return globalThis.wisp.storage.delete(key, cartridgeId, capToken);
            }
          };
          scope.net = {
            connect: function(options) {
              return globalThis.wisp.net.connect(options, capToken);
            },
            write: function(socketId, bytes, options) {
              return globalThis.wisp.net.write(socketId, bytes, options, capToken);
            },
            readExact: function(socketId, length, options) {
              return globalThis.wisp.net.readExact(socketId, length, options, capToken);
            },
            close: function(socketId) {
              return globalThis.wisp.net.close(socketId, capToken);
            }
          };
          scope.ws = {
            connect: function(url, options) {
              return globalThis.wisp.ws.connect(url, options, capToken);
            },
            send: function(wsId, data) {
              return globalThis.wisp.ws.send(wsId, data, capToken);
            },
            close: function(wsId, code, reason) {
              return globalThis.wisp.ws.close(wsId, code, reason, capToken);
            },
            onEvent: function(wsId, listener) {
              return globalThis.wisp.ws.onEvent(wsId, listener);
            }
          };
          scope.handoff = {
            emit: function(event) {
              return globalThis.wisp.handoff.emit(cartridgeId, event);
            }
          };
          scope.auth = Object.create(globalThis.wisp.auth);
          scope.auth.getTokens = function(opts) {
            var nextOpts = Object.assign({}, opts || {});
            nextOpts.serviceId = nextOpts.serviceId || serviceId || cartridgeId;
            nextOpts.__cap = capToken || null;
            return globalThis.wisp.auth.getTokens(nextOpts);
          };
          scope.auth.login = function(sId) {
            return globalThis.wisp.auth.login(sId || serviceId || cartridgeId, capToken);
          };
          scope.auth.logout = function(sId) {
            return globalThis.wisp.auth.logout(sId || serviceId || cartridgeId, capToken);
          };
          scope.service = Object.create(globalThis.wisp.service);
          scope.service.getSession = function(sId) {
            return globalThis.wisp.service.getSession(sId || serviceId || cartridgeId, capToken);
          };
          scope.service.setSession = function(sId, data) {
            if (typeof sId === 'string' && data !== undefined) {
              return globalThis.wisp.service.setSession(sId, data, capToken);
            }
            return globalThis.wisp.service.setSession(serviceId || cartridgeId, sId, capToken);
          };
          scope.service.clearSession = function(sId) {
            return globalThis.wisp.service.clearSession(sId || serviceId || cartridgeId, capToken);
          };
          scope.service.withRefreshLock = function(sId, cb) {
            if (typeof sId === 'string' && typeof cb === 'function') {
              return globalThis.wisp.service.withRefreshLock(sId, cb, capToken);
            }
            return globalThis.wisp.service.withRefreshLock(serviceId || cartridgeId, sId, capToken);
          };
          scope.service.getTokens = function(sId, opts) {
            if (typeof sId === 'string' && opts !== undefined) {
              return scope.auth.getTokens(Object.assign({ serviceId: sId }, opts));
            }
            return scope.auth.getTokens(Object.assign({ serviceId: serviceId || cartridgeId }, sId || {}));
          };
          return scope;
        },

        handoff: {
          emit: function(cartridgeKey, event) {
            sendMessage('wisp_handoff_event', JSON.stringify({
              cartridgeKey: cartridgeKey || globalThis.__wisp_current_cartridge || '$cartridgeId',
              event: event || null
            }));
          }
        },

        ws: {
          connect: function(url, options, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              var opts = options || {};
              var earlyListener = typeof opts.onEvent === 'function' ? opts.onEvent : null;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else {
                  var wsId = res ? res.wsId : -1;
                  if (earlyListener && wsId > 0) {
                    globalThis.wisp.ws.onEvent(wsId, earlyListener);
                  }
                  resolve(wsId);
                }
              }, 45000);
              sendMessage('wisp_ws_connect', JSON.stringify({
                cbId: cbId,
                url: String(url || ''),
                headers: opts.headers || {},
                timeoutMs: opts.timeoutMs || 15000,
                __cap: capToken || null
              }));
            });
          },
          send: function(wsId, data, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(Boolean(res && res.success));
              }, 30000);
              var isBinary = typeof Uint8Array !== 'undefined' && data instanceof Uint8Array;
              sendMessage('wisp_ws_send', JSON.stringify({
                cbId: cbId,
                wsId: Number(wsId),
                data: isBinary ? null : String(data === undefined || data === null ? '' : data),
                dataBase64: isBinary ? globalThis.__wisp_bytes_to_b64(data) : null,
                __cap: capToken || null
              }));
            });
          },
          close: function(wsId, code, reason, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(Boolean(res && res.success));
              }, 30000);
              sendMessage('wisp_ws_close', JSON.stringify({
                cbId: cbId,
                wsId: Number(wsId),
                code: (code !== undefined && code !== null) ? Number(code) : null,
                reason: (reason !== undefined && reason !== null) ? String(reason) : null,
                __cap: capToken || null
              }));
            });
          },
          onEvent: function(wsId, listener) {
            if (typeof listener !== 'function') return function() {};
            var list = globalThis.__wisp_ws_listeners[wsId];
            if (!list) {
              list = [];
              globalThis.__wisp_ws_listeners[wsId] = list;
            }
            list.push(listener);
            return function() {
              var cur = globalThis.__wisp_ws_listeners[wsId];
              if (!cur) return;
              var idx = cur.indexOf(listener);
              if (idx >= 0) cur.splice(idx, 1);
            };
          }
        },

        net: {
          connect: function(options, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.socketId : -1);
              }, 30000);
              sendMessage('wisp_net_connect', JSON.stringify({
                cbId: cbId,
                host: (options && options.host) || '',
                port: Number((options && options.port) || 0),
                timeoutMs: (options && options.timeoutMs) || 10000,
                __cap: capToken || null
              }));
            });
          },
          write: function(socketId, bytes, options, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(Boolean(res && res.success));
              }, 30000);
              sendMessage('wisp_net_write', JSON.stringify({
                cbId: cbId,
                socketId: Number(socketId),
                dataBase64: globalThis.__wisp_bytes_to_b64(bytes),
                timeoutMs: (options && options.timeoutMs) || 5000,
                __cap: capToken || null
              }));
            });
          },
          readExact: function(socketId, length, options, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(globalThis.__wisp_b64_to_bytes(res ? res.dataBase64 : ''));
              }, 30000);
              sendMessage('wisp_net_read_exact', JSON.stringify({
                cbId: cbId,
                socketId: Number(socketId),
                length: Number(length),
                timeoutMs: (options && options.timeoutMs) || 10000,
                __cap: capToken || null
              }));
            });
          },
          close: function(socketId, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(Boolean(res && res.success));
              }, 30000);
              sendMessage('wisp_net_close', JSON.stringify({
                cbId: cbId,
                socketId: Number(socketId),
                __cap: capToken || null
              }));
            });
          }
        },

        storage: {
          get: function(key, targetCartridgeId, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.value : null);
              }, 60000);
              sendMessage('wisp_storage_get', JSON.stringify({
                cbId: cbId,
                key: key,
                cartridgeId: targetCartridgeId || globalThis.__wisp_current_cartridge || '$cartridgeId',
                __cap: capToken || null
              }));
            });
          },
          set: function(key, value, targetCartridgeId, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.success : false);
              }, 60000);
              sendMessage('wisp_storage_set', JSON.stringify({
                cbId: cbId,
                key: key,
                value: String(value),
                cartridgeId: targetCartridgeId || globalThis.__wisp_current_cartridge || '$cartridgeId',
                __cap: capToken || null
              }));
            });
          },
          delete: function(key, targetCartridgeId, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error) reject(new Error(res.error));
                else resolve(res ? res.success : false);
              }, 60000);
              sendMessage('wisp_storage_delete', JSON.stringify({
                cbId: cbId,
                key: key,
                cartridgeId: targetCartridgeId || globalThis.__wisp_current_cartridge || '$cartridgeId',
                __cap: capToken || null
              }));
            });
          }
        },

        auth: {
          openLogin: function(options) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res || null);
              }, 0);
              sendMessage('wisp_auth_open_login', JSON.stringify({
                cbId: cbId,
                url: options.url,
                title: options.title || 'Login',
                targetCookies: options.captureCookies || options.targetCookies || [],
                redirectUrlPrefix: options.redirectUrlPrefix || null,
                requiredHost: options.requiredHost || null,
                cookieUrls: options.cookieUrls || []
              }));
            });
          },
          promptInput: function(options) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res || null);
              }, 0);
              sendMessage('wisp_auth_prompt_input', JSON.stringify({
                cbId: cbId,
                title: (options && options.title) || 'Input',
                description: options && options.description,
                label: (options && options.label) || 'Key',
                hint: options && options.hint,
                defaultValue: options && options.defaultValue,
                link: options && options.link,
                linkText: options && options.linkText,
                isSecret: Boolean(options && options.isSecret)
              }));
            });
          },
          openDeviceLogin: function(options) {
            return new Promise(function(resolve) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                resolve(res || null);
              }, 0);
              sendMessage('wisp_auth_device_login', JSON.stringify({
                cbId: cbId,
                title: (options && options.title) || 'Log in',
                userCode: options && options.userCode,
                verificationUri: options && options.verificationUri,
                verificationUriComplete: (options && options.verificationUriComplete) || null,
                tokenUrl: options && options.tokenUrl,
                deviceCode: options && options.deviceCode,
                clientId: options && options.clientId,
                intervalSecs: (options && options.intervalSecs) || 5,
                expiresInSecs: (options && options.expiresInSecs) || 300,
                userAgent: (options && options.userAgent) || 'wisp',
                description: (options && options.description) || null,
                clientToken: (options && options.clientToken) || null,
                dpopPrivateKeyHex: (options && options.dpopPrivateKeyHex) || null,
                dpopPublicKey: (options && options.dpopPublicKey) || null
              }));
            });
          },
          getTokens: function(options) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.tokens) resolve(res.tokens);
                else if (res && res.error && String(res.error).indexOf('Permission denied') === 0) reject(new Error(res.error));
                else resolve(null);
              }, 90000);
              sendMessage('wisp_auth_get_tokens', JSON.stringify({
                serviceId: (options && options.serviceId) || '$effectiveServiceId',
                forceRefresh: Boolean(options && options.forceRefresh),
                __cap: (options && options.__cap) || null,
                cbId: cbId
              }));
            });
          },
          login: function(serviceId, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error && String(res.error).indexOf('Permission denied') === 0) reject(new Error(res.error));
                else resolve(res || null);
              }, 0);
              sendMessage('wisp_auth_login', JSON.stringify({
                serviceId: serviceId || '$effectiveServiceId',
                __cap: capToken || null,
                cbId: cbId
              }));
            });
          },
          logout: function(serviceId, capToken) {
            return new Promise(function(resolve, reject) {
              var cbId = ++globalThis.__wisp_callback_counter;
              globalThis.__wisp_register_callback(cbId, function(res) {
                if (res && res.error && String(res.error).indexOf('Permission denied') === 0) reject(new Error(res.error));
                else resolve(res || null);
              }, 90000);
              sendMessage('wisp_auth_logout', JSON.stringify({
                serviceId: serviceId || '$effectiveServiceId',
                __cap: capToken || null,
                cbId: cbId
              }));
            });
          }
        }
      };
    ''');
    if (initEvalRes.isError) {
      logger.e(
        '[JsCartridgeBridge] Failed to evaluate bridge bootstrap: ${initEvalRes.stringResult}',
      );
    }
    if (runtime is QuickJsRuntime2) {
      JSRef.freeRecursive(initEvalRes.rawResult);
    }
    runtime.executePendingJob();
  }
}

// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:collection' show LinkedHashMap, Queue;
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/services/audio/wasm_cipher_runtime.dart';

class _ParsedHttpRange {
  final int start;
  final int end;
  final bool isUnsatisfiable;

  const _ParsedHttpRange({
    required this.start,
    required this.end,
    this.isUnsatisfiable = false,
  });

  int get length => end - start + 1;
}

/// Local loopback streaming proxy that feeds MediaKit while simultaneously
/// spooling audio chunks into the local cache.
///
/// This eliminates the "double-download" issue where playback streamed from
/// YouTube while Dio concurrently downloaded the exact same audio stream.
class AudioStreamingProxy {
  static final AudioStreamingProxy instance = AudioStreamingProxy._();
  AudioStreamingProxy._();

  static const int _maxRangeMetaCacheEntries = 64;
  static final RegExp _contentRangeTotalRegex = RegExp(
    r'^bytes\s+\d+-\d+/(\d+)$',
    caseSensitive: false,
  );

  HttpServer? _server;
  int _port = 0;
  Future<bool>? _ensureRunningFuture;
  final Map<String, Future<void>> _inFlightSpools = {};
  final LinkedHashMap<String, ({int effectiveSkip, int? rawTotalLength})>
      _wasmStreamMeta = LinkedHashMap();
  final LinkedHashMap<
    String,
    ({
      Uint8List header,
      List<({int byteLength, int sampleCount})> table,
      Uint8List? initBytes,
    })
  >
      _segmentedStreamMeta = LinkedHashMap();

  void _cacheWasmMeta(
    String key, {
    required int effectiveSkip,
    int? rawTotalLength,
  }) {
    _wasmStreamMeta.remove(key);
    _wasmStreamMeta[key] = (
      effectiveSkip: effectiveSkip,
      rawTotalLength: rawTotalLength,
    );
    while (_wasmStreamMeta.length > _maxRangeMetaCacheEntries) {
      _wasmStreamMeta.remove(_wasmStreamMeta.keys.first);
    }
  }

  void _cacheSegmentedMeta(
    String key, {
    required Uint8List header,
    required List<({int byteLength, int sampleCount})> table,
    Uint8List? initBytes,
  }) {
    _segmentedStreamMeta.remove(key);
    _segmentedStreamMeta[key] = (
      header: header,
      table: table,
      initBytes: initBytes,
    );
    while (_segmentedStreamMeta.length > _maxRangeMetaCacheEntries) {
      _segmentedStreamMeta.remove(_segmentedStreamMeta.keys.first);
    }
  }

  static bool _hasNonZeroOrBoundedRangeRequest(String? rangeHeader) {
    if (rangeHeader == null) return false;
    final trimmed = rangeHeader.trim().toLowerCase();
    if (!trimmed.startsWith('bytes=')) return false;
    return trimmed != 'bytes=0-' && trimmed != 'bytes=0';
  }

  static _ParsedHttpRange? _parseHttpRangeHeader(
    String? rangeHeader,
    int totalLength,
  ) {
    if (rangeHeader == null) return null;
    final trimmed = rangeHeader.trim();
    if (trimmed.length < 6 ||
        trimmed.substring(0, 6).toLowerCase() != 'bytes=') {
      return null;
    }
    final spec = trimmed.substring(6).split(',').first.trim();
    final parts = spec.split('-');
    if (parts.isEmpty) return null;
    if (totalLength <= 0) {
      return const _ParsedHttpRange(start: 0, end: 0, isUnsatisfiable: true);
    }

    final startStr = parts[0].trim();
    final endStr = parts.length > 1 ? parts[1].trim() : '';

    int start;
    int end;
    if (startStr.isNotEmpty && endStr.isNotEmpty) {
      final parsedStart = int.tryParse(startStr);
      final parsedEnd = int.tryParse(endStr);
      if (parsedStart == null || parsedEnd == null) return null;
      start = parsedStart;
      end = parsedEnd;
    } else if (startStr.isNotEmpty && endStr.isEmpty) {
      final parsedStart = int.tryParse(startStr);
      if (parsedStart == null) return null;
      start = parsedStart;
      end = totalLength - 1;
    } else if (startStr.isEmpty && endStr.isNotEmpty) {
      final suffix = int.tryParse(endStr);
      if (suffix == null) return null;
      if (suffix <= 0) {
        return const _ParsedHttpRange(start: 0, end: 0, isUnsatisfiable: true);
      }
      start = (totalLength - suffix).clamp(0, totalLength - 1);
      end = totalLength - 1;
    } else {
      return null;
    }

    if (start < 0 || start >= totalLength || end < start) {
      return const _ParsedHttpRange(start: 0, end: 0, isUnsatisfiable: true);
    }

    end = end.clamp(start, totalLength - 1);
    return _ParsedHttpRange(start: start, end: end);
  }

  static int? _parseUpstreamTotalLength(
    http.StreamedResponse response,
    int requestedFromOffset,
  ) {
    if (response.statusCode == 206) {
      final contentRange = response.headers.entries
          .where((e) => e.key.toLowerCase() == 'content-range')
          .map((e) => e.value.trim())
          .firstOrNull;
      if (contentRange != null) {
        final match = _contentRangeTotalRegex.firstMatch(contentRange);
        if (match != null) {
          final total = int.tryParse(match.group(1)!);
          if (total != null && total > 0) return total;
        }
      }
      return null;
    }
    if (response.statusCode == 200 && requestedFromOffset == 0) {
      final cl = response.contentLength;
      if (cl != null && cl > 0) return cl;
      final headerVal = response.headers.entries
          .where((e) => e.key.toLowerCase() == 'content-length')
          .map((e) => int.tryParse(e.value.trim()))
          .firstOrNull;
      if (headerVal != null && headerVal > 0) return headerVal;
    }
    return null;
  }

  static shelf.Response _rangeNotSatisfiableResponse(int totalLength) {
    return shelf.Response(
      416,
      headers: {
        'content-range': 'bytes */$totalLength',
        'accept-ranges': 'bytes',
      },
    );
  }

  int get port => _port;
  bool get isRunning => _server != null;

  /// Serves a local file with full RFC 7233 HTTP Range (206 Partial Content) support.
  Future<shelf.Response> _serveLocalFile({
    required File file,
    required shelf.Request request,
    required String contentType,
  }) async {
    final length = await file.length();
    final rangeHeader = request.headers['range'];

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final rangeSpec = rangeHeader.substring(6).trim();
      final parts = rangeSpec.split('-');
      final startStr = parts[0].trim();
      final endStr = parts.length > 1 ? parts[1].trim() : '';

      int start = 0;
      int end = length - 1;

      if (startStr.isNotEmpty && endStr.isNotEmpty) {
        start = int.tryParse(startStr) ?? 0;
        end = int.tryParse(endStr) ?? (length - 1);
      } else if (startStr.isNotEmpty && endStr.isEmpty) {
        start = int.tryParse(startStr) ?? 0;
        end = length - 1;
      } else if (startStr.isEmpty && endStr.isNotEmpty) {
        final suffix = int.tryParse(endStr) ?? 0;
        start = (length - suffix).clamp(0, length - 1);
        end = length - 1;
      }

      if (start >= length || start < 0 || end < start) {
        return shelf.Response(
          416, // Range Not Satisfiable
          headers: {
            'content-range': 'bytes */$length',
            'accept-ranges': 'bytes',
          },
        );
      }

      end = end.clamp(start, length - 1);
      final chunkSize = end - start + 1;

      final headers = {
        'content-type': contentType,
        'content-range': 'bytes $start-$end/$length',
        'content-length': chunkSize.toString(),
        'accept-ranges': 'bytes',
      };

      return shelf.Response(
        206, // Partial Content
        body: file.openRead(start, end + 1),
        headers: headers,
      );
    }

    final headers = {
      'content-type': contentType,
      'content-length': length.toString(),
      'accept-ranges': 'bytes',
    };
    return shelf.Response.ok(file.openRead(), headers: headers);
  }

  static String _contentTypeForFormat(String format) {
    switch (format.toLowerCase()) {
      case 'flac':
        return 'audio/flac';
      case 'mp3':
        return 'audio/mpeg';
      case 'ogg':
      case 'opus':
        return 'audio/ogg';
      case 'aac':
        return 'audio/aac';
      default:
        return 'audio/mp4';
    }
  }

  static Map<String, String> _decodeRequestHeaders(String? rawHeadersParam) {
    final headers = <String, String>{
      'accept': '*/*',
      'accept-encoding': 'identity',
      'connection': 'keep-alive',
    };
    if (rawHeadersParam != null && rawHeadersParam.isNotEmpty) {
      try {
        final decodedJson =
            jsonDecode(utf8.decode(base64Url.decode(rawHeadersParam))) as Map;
        headers.addAll(decodedJson.cast<String, String>());
      } catch (_) {}
    }
    return headers;
  }

  /// Start the loopback proxy server on an unreserved ephemeral port.
  Future<void> start() async {
    if (_server != null) return;

    try {
      final handler = shelf.Pipeline().addHandler(_handleRequest);

      // Port 0 tells the OS to assign an available ephemeral port
      _server = await shelf_io.serve(
        handler,
        InternetAddress.loopbackIPv4,
        0,
      );
      _port = _server!.port;
      logger.i('[AudioStreamingProxy] Started at http://127.0.0.1:$_port');
    } catch (e) {
      logger.e('[AudioStreamingProxy] Failed to start server', error: e);
    }
  }

  /// Verifies the loopback HTTP server is still accepting connections and
  /// rebinds it if iOS reclaimed the listening socket during background suspension.
  Future<bool> ensureRunning() {
    final pending = _ensureRunningFuture;
    if (pending != null) return pending;

    final future = _ensureRunningInternal();
    _ensureRunningFuture = future;
    return future.whenComplete(() {
      if (identical(_ensureRunningFuture, future)) {
        _ensureRunningFuture = null;
      }
    });
  }

  Future<bool> _ensureRunningInternal() async {
    if (_server == null || _port == 0) {
      await start();
      return isRunning;
    }

    try {
      final probe = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _port,
        timeout: const Duration(milliseconds: 250),
      );
      probe.destroy();
      return true;
    } catch (e) {
      logger.w(
        '[AudioStreamingProxy] Loopback server on port $_port appears dead ($e); rebinding...',
      );
      try {
        await _server?.close(force: true);
      } catch (_) {}
      _server = null;
      _port = 0;
      await start();
      return isRunning;
    }
  }

  /// Closes the underlying server socket without clearing [_server] to simulate
  /// OS socket reclamation during background suspension.
  @visibleForTesting
  Future<void> closeServerForTesting() async {
    await _server?.close(force: true);
  }

  /// Stop the proxy server.
  Future<void> stop() async {
    _wasmStreamMeta.clear();
    _segmentedStreamMeta.clear();
    await disposeWasmWorkers();
    await _server?.close(force: true);
    _server = null;
    _port = 0;
    logger.i('[AudioStreamingProxy] Stopped');
  }

  /// Releases pooled WASM cipher worker state and module instances.
  Future<void> disposeWasmWorkers() async {
    _cancelWasmIdleTimer();
    _activeWasmStreams = 0;
    final worker = _wasmWorker;
    _wasmWorker = null;
    await worker?.close();
  }

  static const Duration defaultWasmIdleTimeout = Duration(seconds: 90);
  static const int defaultWasmLiveBufferCapBytes = 2 * 1024 * 1024;
  Duration _wasmIdleTimeout = defaultWasmIdleTimeout;
  int _wasmLiveBufferCapBytes = defaultWasmLiveBufferCapBytes;
  int _activeWasmStreams = 0;
  Timer? _wasmIdleTimer;

  @visibleForTesting
  void setWasmIdleTimeoutForTesting(Duration timeout) {
    _wasmIdleTimeout = timeout;
  }

  @visibleForTesting
  void resetWasmIdleTimeoutForTesting() {
    _wasmIdleTimeout = defaultWasmIdleTimeout;
  }

  @visibleForTesting
  void setWasmLiveBufferCapForTesting(int bytes) {
    _wasmLiveBufferCapBytes = bytes;
  }

  @visibleForTesting
  void resetWasmLiveBufferCapForTesting() {
    _wasmLiveBufferCapBytes = defaultWasmLiveBufferCapBytes;
  }

  @visibleForTesting
  bool get hasActiveWasmWorker => _wasmWorker != null && !_wasmWorker!.isClosed;

  @visibleForTesting
  int get activeWasmStreamCount => _activeWasmStreams;

  void _cancelWasmIdleTimer() {
    _wasmIdleTimer?.cancel();
    _wasmIdleTimer = null;
  }

  void _onWasmStreamOpened() {
    _cancelWasmIdleTimer();
    _activeWasmStreams++;
  }

  void _onWasmStreamClosed() {
    if (_activeWasmStreams > 0) {
      _activeWasmStreams--;
    }
    if (_activeWasmStreams == 0 && _wasmWorker != null && !_wasmWorker!.isClosed) {
      _cancelWasmIdleTimer();
      _wasmIdleTimer = Timer(_wasmIdleTimeout, () {
        _wasmIdleTimer = null;
        if (_activeWasmStreams == 0 && _wasmWorker != null && !_wasmWorker!.isClosed) {
          logger.i('[AudioStreamingProxy] Disposing idle WASM cipher worker');
          unawaited(disposeWasmWorkers());
        }
      });
    }
  }

  _WasmCipherWorker? _wasmWorker;
  Future<_WasmCipherWorker>? _wasmWorkerStart;

  Future<_WasmCipherWorker> _ensureWasmWorker() async {
    _cancelWasmIdleTimer();
    final existing = _wasmWorker;
    if (existing != null && !existing.isClosed) return existing;
    final pending = _wasmWorkerStart;
    if (pending != null) return await pending;
    final future = _WasmCipherWorker.start();
    _wasmWorkerStart = future;
    try {
      final started = await future;
      _wasmWorker = started;
      return started;
    } finally {
      _wasmWorkerStart = null;
    }
  }

  /// Build a loopback URL that MediaKit can stream from.
  String buildProxyUrl({
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
    required String targetUrl,
    Map<String, String>? headers,
    String? cartridgeId,
    String? cartridgeName,
    ActiveTrackQualityInfo? qualityInfo,
    SegmentedAudioDescriptor? segmentedDescriptor,
    Map<String, dynamic>? customData,
    bool spool = true,
  }) {
    final queryParams = {
      'trackId': trackId,
      'videoId': videoId,
      'title': trackTitle,
      'artist': artistName,
      'url': targetUrl,
      'cartridgeId': ?cartridgeId,
      'cartridgeName': ?cartridgeName,
      if (!spool) 'spool': '0',
      if (qualityInfo != null)
        'qualityInfo':
            base64Url.encode(utf8.encode(jsonEncode(qualityInfo.toJson()))),
      if (headers != null && headers.isNotEmpty)
        'headers': base64Url.encode(utf8.encode(jsonEncode(headers))),
      if (segmentedDescriptor != null)
        'segmented': base64Url.encode(utf8.encode(jsonEncode(segmentedDescriptor.toMap()))),
      if (customData != null && customData.isNotEmpty)
        'customData': base64Url.encode(utf8.encode(jsonEncode(customData))),
    };
    final uri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: _port,
      path: '/stream',
      queryParameters: queryParams,
    );
    return uri.toString();
  }

  Future<shelf.Response> _handleRequest(shelf.Request request) async {
    if (request.url.path != 'stream') {
      return shelf.Response.notFound('Not found');
    }

    final targetUrl = request.url.queryParameters['url'];
    final trackId = request.url.queryParameters['trackId'];
    final videoId = request.url.queryParameters['videoId'] ?? '';
    final trackTitle = request.url.queryParameters['title'] ?? 'Unknown Track';
    final artistName = request.url.queryParameters['artist'] ?? 'Unknown Artist';
    final cartridgeId = request.url.queryParameters['cartridgeId'] ?? 'unknown';
    final rawHeadersParam = request.url.queryParameters['headers'];
    final rawSegmentedParam = request.url.queryParameters['segmented'];
    final rawCustomDataParam = request.url.queryParameters['customData'];
    final rawQualityParam = request.url.queryParameters['qualityInfo'];

    if (targetUrl == null || trackId == null) {
      return shelf.Response.badRequest(body: 'Missing required parameters');
    }

    ActiveTrackQualityInfo? qualityInfo;
    if (rawQualityParam != null && rawQualityParam.isNotEmpty) {
      try {
        final decodedMap = (jsonDecode(utf8.decode(base64Url.decode(rawQualityParam)))
                as Map)
            .cast<String, dynamic>();
        qualityInfo = ActiveTrackQualityInfo.fromJson(decodedMap);
      } catch (_) {}
    }

    Map<String, dynamic>? customData;
    if (rawCustomDataParam != null && rawCustomDataParam.isNotEmpty) {
      try {
        customData = (jsonDecode(utf8.decode(base64Url.decode(rawCustomDataParam))) as Map).cast<String, dynamic>();
      } catch (_) {}
    }

    // Generic segmented stream handling (protocol-driven, provider agnostic)
    if (rawSegmentedParam != null && rawSegmentedParam.isNotEmpty) {
      try {
        final decodedMap = (jsonDecode(utf8.decode(base64Url.decode(rawSegmentedParam))) as Map).cast<String, dynamic>();
        final descriptor = SegmentedAudioDescriptor.fromMap(decodedMap);
        return await _handleSegmentedStream(
          request: request,
          trackId: trackId,
          videoId: videoId,
          trackTitle: trackTitle,
          artistName: artistName,
          cartridgeId: cartridgeId,
          descriptor: descriptor,
          qualityInfo: qualityInfo,
        );
      } catch (e) {
        logger.w('[AudioStreamingProxy] Failed to parse segmented descriptor: $e');
      }
    }

    final spoolParam = request.url.queryParameters['spool'];
    final allowSpool = spoolParam != '0' && spoolParam != 'false';

    // Generic cipher streaming decryption (protocol-driven, cartridge-shipped WASM)
    if (customData != null && customData['cipher'] is Map) {
      final cipherMap = (customData['cipher'] as Map).cast<String, dynamic>();
      final algorithm = cipherMap['algorithm']?.toString().toLowerCase();
      if (algorithm == 'wasm-cipher') {
        return await _handleWasmCipherStream(
          request: request,
          trackId: trackId,
          videoId: videoId,
          trackTitle: trackTitle,
          artistName: artistName,
          cartridgeId: cartridgeId,
          targetUrl: targetUrl,
          headers: _decodeRequestHeaders(rawHeadersParam),
          cipherMap: cipherMap,
          allowSpool: allowSpool,
          qualityInfo: qualityInfo,
        );
      }
      return shelf.Response.badRequest(
        body: 'Unsupported stream cipher algorithm: ${algorithm ?? 'unknown'}',
      );
    }

    final isHls = customData?['protocol']?.toString().toLowerCase() == 'hls' ||
        (Uri.tryParse(targetUrl)?.path.toLowerCase().endsWith('.m3u8') ?? false);
    if (isHls) {
      return await _handleHlsStream(
        request: request,
        trackId: trackId,
        videoId: videoId,
        trackTitle: trackTitle,
        artistName: artistName,
        targetUrl: targetUrl,
        headers: _decodeRequestHeaders(rawHeadersParam),
        customData: customData,
        allowSpool: allowSpool,
        qualityInfo: qualityInfo,
      );
    }

    try {
      final rangeHeader = request.headers['range'];
      final Map<String, String> requestHeaders = {
        'accept': '*/*',
        'accept-encoding': 'identity',
        'connection': 'keep-alive',
      };

      if (rawHeadersParam != null && rawHeadersParam.isNotEmpty) {
        try {
          final decodedJson =
              jsonDecode(utf8.decode(base64Url.decode(rawHeadersParam))) as Map;
          requestHeaders.addAll(decodedJson.cast<String, String>());
        } catch (_) {}
      }

      final targetUri = Uri.tryParse(targetUrl);
      final isLoopbackTarget = targetUri != null &&
          (targetUri.host == '127.0.0.1' ||
              targetUri.host == 'localhost' ||
              targetUri.host == '::1');

      if (cartridgeId == 'youtube' && !isLoopbackTarget) {
        requestHeaders.putIfAbsent(
          'user-agent',
          () => YouTubeCartridge.userAgentForPlatform(),
        );
        requestHeaders.putIfAbsent('referer', () => 'https://www.youtube.com/');
        requestHeaders.putIfAbsent('origin', () => 'https://www.youtube.com');
      }

      if (rangeHeader != null) {
        requestHeaders['range'] = rangeHeader;
      }

      final cancelToken = HttpCancelToken();
      final upstreamRequest = http.Request('GET', Uri.parse(targetUrl))
        ..headers.addAll(requestHeaders);

      final response = await AppHttpClient.instance.send(
        upstreamRequest,
        cancelToken: cancelToken,
        timeout: const Duration(seconds: 30),
      );

      final statusCode = response.statusCode;
      if (statusCode >= 500) {
        unawaited(response.stream.listen(null).cancel());
        return shelf.Response.internalServerError(
          body: 'Upstream error: HTTP $statusCode',
        );
      }

      final headers = <String, String>{};
      for (final entry in response.headers.entries) {
        final lower = entry.key.toLowerCase();
        // Strip hop-by-hop headers: HttpClient already de-chunks upstream streams,
        // and shelf_io re-parses transfer-encoding as raw chunked framing if left set.
        if (lower == 'transfer-encoding' ||
            lower == 'connection' ||
            lower == 'keep-alive' ||
            lower == 'upgrade') {
          continue;
        }
        if (entry.value.isNotEmpty) {
          headers[entry.key] = entry.value;
        }
      }
      final upstreamAcceptRanges = headers.entries
          .where((e) => e.key.toLowerCase() == 'accept-ranges')
          .map((e) => e.value.toLowerCase())
          .firstOrNull;
      if (upstreamAcceptRanges != 'none') {
        headers['accept-ranges'] = 'bytes';
      }
      headers['content-type'] ??= 'audio/mp4';

      final upstreamStream = response.stream;

      final isStartOfStream = rangeHeader == null ||
          rangeHeader == 'bytes=0-' ||
          rangeHeader == 'bytes=0';
      final storage = AudioStorageService.instance;
      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = normalizedTrackId;
      final shouldSpool = allowSpool &&
          isStartOfStream &&
          AudioCacheManager.instance.autoCacheEnabled &&
          !storage.isStorageFull &&
          !storage.isTrackCached(normalizedTrackId) &&
          !AudioCacheManager.instance.isDownloading(trackId) &&
          !_inFlightSpools.containsKey(spoolKey);

      final cacheDir = storage.cacheDirectory;
      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(normalizedTrackId, videoId);
        final finalFilePath = '${cacheDir.path}/$fileName';
        final tempPartPath = '$finalFilePath.part';
        final partFile = File(tempPartPath);
        final sink = partFile.openWrite();
        final spoolCompleter = Completer<void>();
        spoolCompleter.future.ignore();
        _inFlightSpools[spoolKey] = spoolCompleter.future;

        StreamSubscription<List<int>>? upstreamSub;
        var finalizedOrAborted = false;
        var spoolReleased = false;

        void releaseSpoolLock() {
          if (spoolReleased) return;
          spoolReleased = true;
          _inFlightSpools.remove(spoolKey);
          if (!spoolCompleter.isCompleted) {
            spoolCompleter.complete();
          }
        }

        Future<void> abortSpool() async {
          if (finalizedOrAborted) return;
          finalizedOrAborted = true;
          if (!cancelToken.isCancelled) {
            cancelToken.cancel('Client disconnected');
          }
          await upstreamSub?.cancel();
          try {
            await sink.close();
          } catch (_) {}
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
          releaseSpoolLock();
        }

        late final StreamController<List<int>> controller;
        controller = StreamController<List<int>>(
          onPause: () => upstreamSub?.pause(),
          onResume: () => upstreamSub?.resume(),
          onCancel: abortSpool,
        );

        upstreamSub = upstreamStream.listen(
          (chunk) {
            if (finalizedOrAborted || controller.isClosed) return;
            try {
              sink.add(chunk);
            } catch (_) {}
            controller.add(chunk);
          },
          onError: (Object e, StackTrace st) {
            final wasAborted = finalizedOrAborted;
            unawaited(abortSpool());
            if (!wasAborted && !controller.isClosed) {
              controller.addError(e, st);
              controller.close();
            }
          },
          onDone: () async {
            if (finalizedOrAborted) return;
            finalizedOrAborted = true;
            if (!controller.isClosed) {
              await controller.close();
            }
            try {
              await sink.flush();
              await sink.close();

              if (await partFile.exists() && await partFile.length() > 0) {
                await storage.registerCompletedDownload(
                  trackId: trackId,
                  videoId: videoId,
                  tempPartPath: tempPartPath,
                  finalFilePath: finalFilePath,
                  trackTitle: trackTitle,
                  artistName: artistName,
                  isUserDownload: false,
                  qualityInfo: qualityInfo,
                );
                AudioCacheManager.instance.coordinator.setCompleted(trackId);
                logger.i(
                  '[AudioStreamingProxy] Track cached from stream: $trackTitle',
                );
              }
            } catch (e) {
              logger.w(
                '[AudioStreamingProxy] Failed to finalize cached stream: $e',
              );
              try {
                if (await partFile.exists()) await partFile.delete();
              } catch (_) {}
            } finally {
              releaseSpoolLock();
            }
          },
          cancelOnError: true,
        );

        return shelf.Response(
          statusCode,
          body: controller.stream,
          headers: headers,
          context: const {'shelf.io.buffer_output': false},
        );
      }

      // Non-spooled passthrough with backpressure and prompt HTTP abort on cancel
      StreamSubscription<List<int>>? passthroughSub;
      var passthroughAborted = false;
      late final StreamController<List<int>> passthroughController;
      passthroughController = StreamController<List<int>>(
        onPause: () => passthroughSub?.pause(),
        onResume: () => passthroughSub?.resume(),
        onCancel: () async {
          passthroughAborted = true;
          if (!cancelToken.isCancelled) {
            cancelToken.cancel('Client disconnected');
          }
          await passthroughSub?.cancel();
        },
      );

      passthroughSub = upstreamStream.listen(
        (chunk) {
          if (!passthroughAborted && !passthroughController.isClosed) {
            passthroughController.add(chunk);
          }
        },
        onError: (Object e, StackTrace st) {
          if (!passthroughAborted && !passthroughController.isClosed) {
            passthroughController.addError(e, st);
            passthroughController.close();
          }
        },
        onDone: () async {
          if (!passthroughController.isClosed) {
            await passthroughController.close();
          }
        },
        cancelOnError: true,
      );

      return shelf.Response(
        statusCode,
        body: passthroughController.stream,
        headers: headers,
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      logger.e('[AudioStreamingProxy] Streaming error', error: e, stackTrace: stack);
      return shelf.Response.internalServerError(body: 'Streaming error: $e');
    }
  }

  /// Concurrently downloads, transforms via cartridge-shipped `wasm-segment`,
  /// and streams segmented audio with RFC 7233 HTTP `Range` support.
  Future<shelf.Response> _handleSegmentedStream({
    required shelf.Request request,
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
    required String cartridgeId,
    required SegmentedAudioDescriptor descriptor,
    ActiveTrackQualityInfo? qualityInfo,
  }) async {
    _WasmCipherWorker? wasmWorker;
    int? segmentStreamId;
    var wasmStreamClosed = false;
    var wasmOpened = false;

    Future<void> closeWasmSegment() async {
      if (wasmStreamClosed) return;
      wasmStreamClosed = true;
      final worker = wasmWorker;
      final sid = segmentStreamId;
      segmentStreamId = null;
      if (worker != null && sid != null) {
        try {
          await worker.closeSegmentStream(sid);
        } catch (_) {}
      }
      if (wasmOpened) {
        wasmOpened = false;
        _onWasmStreamClosed();
      }
    }

    try {
      final storage = AudioStorageService.instance;
      final cacheDir = storage.cacheDirectory;
      final container = descriptor.container;
      final contentType = container == 'flac' ? 'audio/flac' : 'audio/mp4';
      final cipherConfig = descriptor.cipher;
      final rawClientRange = request.headers['range'];
      final isBoundedOrNonZeroRange =
          _hasNonZeroOrBoundedRangeRequest(rawClientRange);
      final isHeadRequest = request.method.toUpperCase() == 'HEAD';
      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = normalizedTrackId;
      final allowSpool =
          request.url.queryParameters['spool'] != '0' &&
          request.url.queryParameters['spool'] != 'false';

      // Check if file was already fully assembled & cached locally.
      final cachedPath = storage.getCachedPath(trackId) ??
          (videoId.isNotEmpty ? storage.getCachedPath(videoId) : null) ??
          (cacheDir != null
              ? '${cacheDir.path}/${storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: container)}'
              : null);
      if (cachedPath != null) {
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          return await _serveLocalFile(
            file: cachedFile,
            request: request,
            contentType: contentType,
          );
        }
      }

      // Fast-path HEAD when segment table metadata is already cached.
      final cachedMeta = _segmentedStreamMeta[spoolKey];
      if (isHeadRequest && !isBoundedOrNonZeroRange && cachedMeta != null) {
        final totalLen = cachedMeta.header.length +
            cachedMeta.table.fold<int>(0, (sum, e) => sum + e.byteLength);
        return shelf.Response.ok(
          null,
          headers: {
            'content-type': contentType,
            if (totalLen > 0 && cachedMeta.table.isNotEmpty) ...{
              'accept-ranges': 'bytes',
              'content-length': totalLen.toString(),
            } else
              'accept-ranges': 'none',
          },
        );
      }

      // Only wait for an in-flight spool on start-of-stream requests.
      if (!isBoundedOrNonZeroRange && _inFlightSpools.containsKey(spoolKey)) {
        try {
          await _inFlightSpools[spoolKey]?.timeout(const Duration(seconds: 15));
          if (cachedPath != null) {
            final cachedFile = File(cachedPath);
            if (await cachedFile.exists()) {
              return await _serveLocalFile(
                file: cachedFile,
                request: request,
                contentType: contentType,
              );
            }
          }
        } catch (_) {}
      }

      // Resolve cartridge WASM module when a segment transform cipher is declared.
      String? canonicalWasmPath;
      Uint8List configBytes = Uint8List(0);
      if (cipherConfig != null) {
        final alg = cipherConfig.algorithm.toLowerCase();
        final wasmModule = cipherConfig.wasmModule?.trim() ?? '';
        if (alg != 'wasm-segment' || wasmModule.isEmpty) {
          return shelf.Response.badRequest(
            body: 'Unsupported segmented cipher algorithm: $alg (expected wasm-segment with wasmModule)',
          );
        }
        final cartridgeDir =
            AudioSourceManager.instance.getCartridgeDirectory(cartridgeId);
        if (cartridgeDir == null || cartridgeDir.isEmpty) {
          return shelf.Response.forbidden(
            'Cartridge directory not registered for "$cartridgeId"',
          );
        }
        try {
          canonicalWasmPath = await resolveCartridgeWasmPath(
            cartridgeDir: cartridgeDir,
            wasmModule: wasmModule,
          );
        } on ArgumentError catch (e) {
          return shelf.Response.forbidden(
            'Invalid WASM segment module path: ${e.message}',
          );
        } on FileSystemException catch (e) {
          return shelf.Response.notFound(
            'WASM segment module missing: ${e.message}',
          );
        }

        final cfgHex = cipherConfig.configHex?.trim() ?? '';
        if (cfgHex.isNotEmpty) {
          configBytes = JumoCryptoUtils.hexToBytes(cfgHex);
        } else if (cipherConfig.keyHex.isNotEmpty) {
          final keyBytes = JumoCryptoUtils.hexToBytes(cipherConfig.keyHex);
          final initUuidHex =
              (cipherConfig.initUuidHex != null &&
                      cipherConfig.initUuidHex!.trim().isNotEmpty)
                  ? cipherConfig.initUuidHex!.trim()
                  : 'c7c75df0fdd951e98fc22971e4acf8d2';
          final segUuidHex =
              (cipherConfig.segmentUuidHex != null &&
                      cipherConfig.segmentUuidHex!.trim().isNotEmpty)
                  ? cipherConfig.segmentUuidHex!.trim()
                  : '3b42129256f35f75923663b69a1f52b2';
          configBytes = Uint8List.fromList([
            ...keyBytes,
            ...JumoCryptoUtils.hexToBytes(initUuidHex),
            ...JumoCryptoUtils.hexToBytes(segUuidHex),
          ]);
        }
      }

      final cancelToken = HttpCancelToken();

      // 1. Obtain initialization segment bytes (reusing cached initBytes if available).
      Uint8List initBytes;
      if (cachedMeta?.initBytes != null && cachedMeta!.initBytes!.isNotEmpty) {
        initBytes = cachedMeta.initBytes!;
      } else {
        initBytes = await AppHttpClient.instance.getBytes(
          descriptor.initSegmentUrl,
          cancelToken: cancelToken,
          timeout: const Duration(seconds: 30),
        );
        if (initBytes.isEmpty) {
          throw Exception('Failed to download audio initialization segment');
        }
      }

      // 2. Open WASM segment session (or passthrough when no cipher is configured).
      Uint8List headerBytes;
      List<({int byteLength, int sampleCount})> table;
      if (canonicalWasmPath != null) {
        _onWasmStreamOpened();
        wasmOpened = true;
        final worker = await _ensureWasmWorker();
        wasmWorker = worker;
        final opened = await worker.openSegmentStream(
          canonicalWasmPath: canonicalWasmPath,
          configBytes: configBytes,
          initSegmentBytes: initBytes,
        );
        segmentStreamId = opened.streamId;
        headerBytes = opened.header;
        table = opened.table;
      } else {
        headerBytes = initBytes;
        table = const [];
      }

      if (table.isNotEmpty) {
        _cacheSegmentedMeta(
          spoolKey,
          header: headerBytes,
          table: table,
          initBytes: initBytes,
        );
      }

      final numSegments = table.isNotEmpty ? table.length : descriptor.segmentCount;
      final totalLength = table.isNotEmpty
          ? headerBytes.length +
              table.fold<int>(0, (sum, e) => sum + e.byteLength)
          : null;

      if (isHeadRequest) {
        await closeWasmSegment();
        if (isBoundedOrNonZeroRange && totalLength != null) {
          final parsed = _parseHttpRangeHeader(rawClientRange, totalLength);
          if (parsed == null || parsed.isUnsatisfiable) {
            return _rangeNotSatisfiableResponse(totalLength);
          }
          return shelf.Response(
            206,
            headers: {
              'content-type': contentType,
              'content-range': 'bytes ${parsed.start}-${parsed.end}/$totalLength',
              'content-length': parsed.length.toString(),
              'accept-ranges': 'bytes',
            },
          );
        }
        return shelf.Response.ok(
          null,
          headers: {
            'content-type': contentType,
            if (totalLength != null && totalLength > 0) ...{
              'accept-ranges': 'bytes',
              'content-length': totalLenOrEmpty(totalLength),
            } else
              'accept-ranges': 'none',
          },
        );
      }

      // 3. Random-access HTTP Range path using the segment byte-length table.
      if (isBoundedOrNonZeroRange && table.isNotEmpty && totalLength != null) {
        final parsedRange = _parseHttpRangeHeader(rawClientRange, totalLength);
        if (parsedRange == null) {
          await closeWasmSegment();
          return shelf.Response.badRequest(body: 'Invalid Range header');
        }
        if (parsedRange.isUnsatisfiable) {
          await closeWasmSegment();
          return _rangeNotSatisfiableResponse(totalLength);
        }

        // Precompute each segment's starting byte offset (1-indexed segments at table[s - 1]).
        final segOffsets = List<int>.filled(table.length, 0);
        var runningOffset = headerBytes.length;
        for (var i = 0; i < table.length; i++) {
          segOffsets[i] = runningOffset;
          runningOffset += table[i].byteLength;
        }

        var aborted = false;
        Completer<void>? resumeCompleter;
        late final StreamController<List<int>> rangeController;
        rangeController = StreamController<List<int>>(
          onListen: () {
            final c = resumeCompleter;
            resumeCompleter = null;
            if (c != null && !c.isCompleted) c.complete();
          },
          onPause: () {
            resumeCompleter ??= Completer<void>();
          },
          onResume: () {
            final c = resumeCompleter;
            resumeCompleter = null;
            if (c != null && !c.isCompleted) c.complete();
          },
          onCancel: () async {
            aborted = true;
            if (!cancelToken.isCancelled) {
              cancelToken.cancel('Client disconnected');
            }
            final c = resumeCompleter;
            resumeCompleter = null;
            if (c != null && !c.isCompleted) c.complete();
            await closeWasmSegment();
          },
        );

        unawaited(() async {
          try {
            var cursor = parsedRange.start;
            var remaining = parsedRange.length;

            // Emit requested slice of the FLAC/MP4 header if range starts inside it.
            if (cursor < headerBytes.length && remaining > 0) {
              final available = headerBytes.length - cursor;
              final take = remaining < available ? remaining : available;
              rangeController.add(
                Uint8List.sublistView(headerBytes, cursor, cursor + take),
              );
              cursor += take;
              remaining -= take;
            }

            // Locate first segment containing `cursor` and fetch only needed segments.
            if (remaining > 0) {
              var firstIdx = 0;
              while (firstIdx < table.length &&
                  segOffsets[firstIdx] + table[firstIdx].byteLength <= cursor) {
                firstIdx++;
              }

              for (var idx = firstIdx;
                  idx < table.length && remaining > 0;
                  idx++) {
                if (aborted || rangeController.isClosed) break;
                while (rangeController.isPaused &&
                    !aborted &&
                    !rangeController.isClosed) {
                  resumeCompleter ??= Completer<void>();
                  await resumeCompleter!.future;
                }
                if (aborted || rangeController.isClosed) break;

                final segNum = idx + 1;
                final segStart = segOffsets[idx];
                final segUrl = descriptor.segmentUrlTemplate.replaceAll(
                  r'$SEGMENT$',
                  segNum.toString(),
                );
                final rawSegmentBytes = await AppHttpClient.instance.getBytes(
                  segUrl,
                  cancelToken: cancelToken,
                  timeout: const Duration(seconds: 30),
                );
                if (aborted || rangeController.isClosed) break;
                if (rawSegmentBytes.isEmpty) {
                  throw Exception('Segment $segNum download failed');
                }

                final audioBytes =
                    (wasmWorker != null && segmentStreamId != null)
                        ? await wasmWorker.decryptSegment(
                            streamId: segmentStreamId!,
                            segIndex: segNum,
                            segmentBytes: rawSegmentBytes,
                          )
                        : rawSegmentBytes;
                if (aborted || rangeController.isClosed) break;

                final localStart = (cursor - segStart).clamp(0, audioBytes.length);
                final available = audioBytes.length - localStart;
                if (available > 0) {
                  final take = remaining < available ? remaining : available;
                  rangeController.add(
                    Uint8List.sublistView(
                      audioBytes,
                      localStart,
                      localStart + take,
                    ),
                  );
                  cursor += take;
                  remaining -= take;
                }
              }
            }

            if (!aborted && !rangeController.isClosed) {
              await rangeController.close();
            }
          } catch (e, st) {
            if (!aborted && !rangeController.isClosed) {
              rangeController.addError(e, st);
              await rangeController.close();
            }
          } finally {
            await closeWasmSegment();
          }
        }());

        return shelf.Response(
          206,
          body: rangeController.stream,
          headers: {
            'content-type': contentType,
            'content-range': 'bytes ${parsedRange.start}-${parsedRange.end}/$totalLength',
            'content-length': parsedRange.length.toString(),
            'accept-ranges': 'bytes',
          },
          context: const {'shelf.io.buffer_output': false},
        );
      }

      // 4. Start-of-stream path with optional spooling to local cache.
      final shouldSpool =
          allowSpool &&
          !isBoundedOrNonZeroRange &&
          AudioCacheManager.instance.autoCacheEnabled &&
          !storage.isStorageFull &&
          !storage.isTrackCached(normalizedTrackId) &&
          !_inFlightSpools.containsKey(spoolKey);

      String? tempPartPath;
      String? finalFilePath;
      IOSink? fileSink;
      File? partFile;
      Completer<void>? spoolCompleter;
      var spoolReleased = false;

      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(
          normalizedTrackId,
          videoId,
          extension: container,
        );
        finalFilePath = '${cacheDir.path}/$fileName';
        tempPartPath = '$finalFilePath.part';
        partFile = File(tempPartPath);
        fileSink = partFile.openWrite();
        spoolCompleter = Completer<void>();
        spoolCompleter.future.ignore();
        _inFlightSpools[spoolKey] = spoolCompleter.future;
      }

      void releaseSpoolLock() {
        if (spoolReleased) return;
        spoolReleased = true;
        _inFlightSpools.remove(spoolKey);
        if (spoolCompleter != null && !spoolCompleter.isCompleted) {
          spoolCompleter.complete();
        }
      }

      var isCancelled = false;
      var sinkClosed = false;
      var streamCompleted = false;
      Completer<void>? resumeCompleter;

      Future<void> cleanupPartialFile() async {
        final localSink = fileSink;
        final localPart = partFile;
        if (localSink != null && !sinkClosed) {
          sinkClosed = true;
          try {
            await localSink.close();
          } catch (_) {}
        }
        if (localPart != null) {
          try {
            if (await localPart.exists()) await localPart.delete();
          } catch (_) {}
        }
        releaseSpoolLock();
      }

      late final StreamController<List<int>> streamController;
      streamController = StreamController<List<int>>(
        onListen: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onCancel: () async {
          if (streamCompleted) return;
          isCancelled = true;
          if (!cancelToken.isCancelled) {
            cancelToken.cancel('Client disconnected');
          }
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
          await closeWasmSegment();
          await cleanupPartialFile();
        },
      );

      // Write header first.
      fileSink?.add(headerBytes);
      streamController.add(headerBytes);

      unawaited(() async {
        try {
          for (var s = 1; s <= numSegments; s++) {
            if (isCancelled || streamController.isClosed) break;

            while (streamController.isPaused &&
                !isCancelled &&
                !streamController.isClosed) {
              resumeCompleter ??= Completer<void>();
              await resumeCompleter!.future;
            }
            if (isCancelled || streamController.isClosed) break;

            final segUrl = descriptor.segmentUrlTemplate.replaceAll(
              r'$SEGMENT$',
              s.toString(),
            );
            final rawSegmentBytes = await AppHttpClient.instance.getBytes(
              segUrl,
              cancelToken: cancelToken,
              timeout: const Duration(seconds: 30),
            );
            if (isCancelled || streamController.isClosed) break;

            if (rawSegmentBytes.isEmpty) {
              throw Exception('Segment $s download failed');
            }

            final audioBytes =
                (wasmWorker != null && segmentStreamId != null)
                    ? await wasmWorker.decryptSegment(
                        streamId: segmentStreamId!,
                        segIndex: s,
                        segmentBytes: rawSegmentBytes,
                      )
                    : rawSegmentBytes;

            if (isCancelled || streamController.isClosed) break;
            if (!sinkClosed) {
              try {
                fileSink?.add(audioBytes);
              } catch (_) {}
            }
            streamController.add(audioBytes);
          }

          if (isCancelled) {
            await cleanupPartialFile();
            if (!streamController.isClosed) {
              await streamController.close();
            }
            return;
          }

          streamCompleted = true;
          if (!streamController.isClosed) {
            await streamController.close();
          }
          final localPartFile = partFile;
          final localSink = fileSink;
          if (localSink != null && !sinkClosed) {
            sinkClosed = true;
            await localSink.flush();
            await localSink.close();

            if (localPartFile != null &&
                await localPartFile.exists() &&
                await localPartFile.length() > 0) {
              await storage.registerCompletedDownload(
                trackId: trackId,
                videoId: videoId,
                tempPartPath: tempPartPath!,
                finalFilePath: finalFilePath!,
                trackTitle: trackTitle,
                artistName: artistName,
                isUserDownload: false,
                qualityInfo: qualityInfo,
              );
              AudioCacheManager.instance.coordinator.setCompleted(trackId);
              logger.i(
                '[AudioStreamingProxy] Segmented track assembled and cached: $trackTitle',
              );
            }
          }
          releaseSpoolLock();
        } catch (e, st) {
          if (isCancelled || e is HttpCancelledException) {
            logger.d(
              '[AudioStreamingProxy] Segmented stream cancelled: $trackTitle',
            );
            await cleanupPartialFile();
            if (!streamController.isClosed) {
              await streamController.close();
            }
          } else {
            logger.e(
              '[AudioStreamingProxy] Error assembling segmented stream: $e',
              error: e,
              stackTrace: st,
            );
            if (!streamController.isClosed) {
              streamController.addError(e, st);
              await streamController.close();
            }
            await cleanupPartialFile();
          }
        } finally {
          await closeWasmSegment();
        }
      }());

      final int statusCode;
      final Map<String, String> responseHeaders;
      if (totalLength != null && totalLength > 0 && table.isNotEmpty) {
        if (rawClientRange != null && !isBoundedOrNonZeroRange) {
          statusCode = 206;
          responseHeaders = {
            'content-type': contentType,
            'accept-ranges': 'bytes',
            'content-range': 'bytes 0-${totalLength - 1}/$totalLength',
            'content-length': totalLength.toString(),
          };
        } else {
          statusCode = 200;
          responseHeaders = {
            'content-type': contentType,
            'accept-ranges': 'bytes',
            'content-length': totalLength.toString(),
          };
        }
      } else {
        statusCode = 200;
        responseHeaders = {
          'content-type': contentType,
          'accept-ranges': 'none',
        };
      }

      return shelf.Response(
        statusCode,
        body: streamController.stream,
        headers: responseHeaders,
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      await closeWasmSegment();
      logger.e(
        '[AudioStreamingProxy] Segmented stream initialization error: $e',
        error: e,
        stackTrace: stack,
      );
      return shelf.Response.internalServerError(
        body: 'Segmented stream error: $e',
      );
    }
  }

  static String totalLenOrEmpty(int length) => length.toString();

  /// Spotify Ogg Vorbis streams (formats 0/1/2) prepend a custom 167-byte
  /// (`0xA7`) pseudo-Ogg header page before the genuine Vorbis BOS page.
  static const int spotifyOggHeaderBytes = 167;

  static bool _matchesAscii(Uint8List bytes, int offset, List<int> magic) {
    if (offset < 0 || bytes.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[offset + i] != magic[i]) return false;
    }
    return true;
  }

  static bool _hasAudioMagicAt(Uint8List bytes, int offset) {
    if (offset < 0 || bytes.length < offset + 4) return false;
    final isOgg = bytes[offset] == 0x4F && // O
        bytes[offset + 1] == 0x67 && // g
        bytes[offset + 2] == 0x67 && // g
        bytes[offset + 3] == 0x53; // S
    final isFlac = bytes[offset] == 0x66 && // f
        bytes[offset + 1] == 0x4C && // L
        bytes[offset + 2] == 0x61 && // a
        bytes[offset + 3] == 0x43; // C
    return isOgg || isFlac;
  }

  static bool _hasValidAudioMagic(Uint8List bytes) => _hasAudioMagicAt(bytes, 0);

  static const List<List<int>> _oggCodecIdMagics = <List<int>>[
    <int>[0x01, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73], // \x01vorbis
    <int>[0x4F, 0x70, 0x75, 0x73, 0x48, 0x65, 0x61, 0x64], // OpusHead
    <int>[0x7F, 0x46, 0x4C, 0x41, 0x43], // \x7fFLAC
    <int>[0x53, 0x70, 0x65, 0x65, 0x78, 0x20, 0x20, 0x20], // Speex   
    <int>[0x80, 0x74, 0x68, 0x65, 0x6F, 0x72, 0x61], // \x80theora
  ];

  static bool _isStandardOggBosPageAt(Uint8List bytes, int offset) {
    if (offset < 0 || bytes.length < offset + 28) return false;
    final isOgg = bytes[offset] == 0x4F &&
        bytes[offset + 1] == 0x67 &&
        bytes[offset + 2] == 0x67 &&
        bytes[offset + 3] == 0x53;
    if (!isOgg) return false;
    if (bytes[offset + 4] != 0x00) return false;
    if ((bytes[offset + 5] & 0x02) == 0) return false; // BOS flag
    final segCount = bytes[offset + 26];
    if (segCount < 1) return false;
    final payloadStart = offset + 27 + segCount;
    for (final magic in _oggCodecIdMagics) {
      if (_matchesAscii(bytes, payloadStart, magic)) return true;
    }
    return false;
  }

  /// Returns true if [bytes] begins with Spotify's custom 167-byte Ogg header
  /// page rather than a standard Ogg audio BOS identification page.
  @visibleForTesting
  static bool hasLeadingSpotifyOggHeader(Uint8List bytes) {
    if (bytes.length < spotifyOggHeaderBytes + 4) return false;
    final startsWithOgg = bytes[0] == 0x4F &&
        bytes[1] == 0x67 &&
        bytes[2] == 0x67 &&
        bytes[3] == 0x53;
    if (!startsWithOgg) return false;
    if (_isStandardOggBosPageAt(bytes, 0)) return false;
    final oggAtHeaderEnd = bytes[spotifyOggHeaderBytes] == 0x4F &&
        bytes[spotifyOggHeaderBytes + 1] == 0x67 &&
        bytes[spotifyOggHeaderBytes + 2] == 0x67 &&
        bytes[spotifyOggHeaderBytes + 3] == 0x53;
    if (!oggAtHeaderEnd) return false;
    if (bytes.length >= spotifyOggHeaderBytes + 35) {
      return _isStandardOggBosPageAt(bytes, spotifyOggHeaderBytes) ||
          (bytes[spotifyOggHeaderBytes + 5] & 0x02) != 0;
    }
    return true;
  }

  /// Inspects the leading bytes of [file] to detect legacy cached Spotify Ogg
  /// files whose 167-byte custom header was not stripped.
  static Future<bool> isUnstrippedSpotifyOggFile(File file) async {
    RandomAccessFile? raf;
    try {
      raf = await file.open(mode: FileMode.read);
      final header = await raf.read(256);
      return hasLeadingSpotifyOggHeader(header);
    } catch (_) {
      return false;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  /// Downloads and decrypts audio via a cartridge-shipped WASM cipher module
  /// running inside a pooled background isolate.
  Future<shelf.Response> _handleWasmCipherStream({
    required shelf.Request request,
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
    required String cartridgeId,
    required String targetUrl,
    required Map<String, String> headers,
    required Map<String, dynamic> cipherMap,
    bool allowSpool = true,
    ActiveTrackQualityInfo? qualityInfo,
  }) async {
    Future<void> Function()? cleanupOnError;
    try {
      final storage = AudioStorageService.instance;
      final cacheDir = storage.cacheDirectory;
      final format = cipherMap['format']?.toString() ?? 'ogg';
      final isOggFormat = format.toLowerCase() == 'ogg';
      final wasmModule = cipherMap['wasmModule']?.toString().trim() ?? '';
      final configHex = cipherMap['configHex']?.toString().trim() ?? '';
      final alignMod = (cipherMap['alignMod'] as num?)?.toInt() ?? 0;
      final alignRem = (cipherMap['alignRem'] as num?)?.toInt() ?? 0;
      final skipBytes = ((cipherMap['skipBytes'] as num?)?.toInt() ?? 0).clamp(0, 1024 * 1024);
      final validateAudioMagic = cipherMap['validateAudioMagic'] == true;
      final rawFallbacks = cipherMap['fallbackUrls'];
      final fallbackUrls = rawFallbacks is List
          ? rawFallbacks
              .map((e) => e.toString().trim())
              .where((u) => u.isNotEmpty)
              .toList()
          : const <String>[];

      if (wasmModule.isEmpty || configHex.isEmpty) {
        logger.w('[AudioStreamingProxy] Missing wasm-cipher wasmModule or configHex for $cartridgeId');
        return shelf.Response.badRequest(
          body: 'Missing wasm-cipher wasmModule or configHex',
        );
      }

      final cartridgeDir = AudioSourceManager.instance.getCartridgeDirectory(cartridgeId);
      if (cartridgeDir == null || cartridgeDir.isEmpty) {
        logger.w('[AudioStreamingProxy] Cartridge directory not registered for "$cartridgeId"');
        return shelf.Response.forbidden(
          'Cartridge directory not registered for "$cartridgeId"',
        );
      }

      final String canonicalWasmPath;
      try {
        canonicalWasmPath = await resolveCartridgeWasmPath(
          cartridgeDir: cartridgeDir,
          wasmModule: wasmModule,
        );
      } on ArgumentError catch (e) {
        logger.w('[AudioStreamingProxy] Rejected WASM cipher path for $cartridgeId: $e');
        return shelf.Response.forbidden('Invalid WASM cipher module path: ${e.message}');
      } on FileSystemException catch (e) {
        logger.w('[AudioStreamingProxy] WASM cipher module missing for $cartridgeId: ${e.message}');
        return shelf.Response.notFound('WASM cipher module missing: ${e.message}');
      }

      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = '$normalizedTrackId|$videoId';

      // 1. Serve cached decrypted audio if present.
      final cachedPath = storage.getCachedPath(trackId) ??
          (videoId.isNotEmpty ? storage.getCachedPath(videoId) : null) ??
          (cacheDir != null
              ? '${cacheDir.path}/${storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: format)}'
              : null);

      if (cachedPath != null) {
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          if (isOggFormat && await isUnstrippedSpotifyOggFile(cachedFile)) {
            logger.w('[AudioStreamingProxy] Evicting unstripped legacy Spotify Ogg cache entry: $trackTitle');
            await storage.removeEntry(normalizedTrackId);
            if (await cachedFile.exists()) {
              try {
                await cachedFile.delete();
              } catch (_) {}
            }
          } else {
            logger.i('[AudioStreamingProxy] Serving cached WASM-decrypted audio: $trackTitle');
            return await _serveLocalFile(
              file: cachedFile,
              request: request,
              contentType: _contentTypeForFormat(format),
            );
          }
        }
      }

      final rawClientRange = request.headers['range'];
      final isBoundedOrNonZeroRange = _hasNonZeroOrBoundedRangeRequest(rawClientRange);
      final isHeadRequest = request.method.toUpperCase() == 'HEAD';

      // Fast-path HEAD when metadata is already cached for this stream.
      if (isHeadRequest && !isBoundedOrNonZeroRange) {
        final cachedMeta = _wasmStreamMeta[spoolKey];
        if (cachedMeta != null &&
            cachedMeta.rawTotalLength != null &&
            cachedMeta.rawTotalLength! > cachedMeta.effectiveSkip) {
          final plainLen = cachedMeta.rawTotalLength! - cachedMeta.effectiveSkip;
          return shelf.Response.ok(
            null,
            headers: {
              'content-type': _contentTypeForFormat(format),
              'accept-ranges': 'bytes',
              'content-length': plainLen.toString(),
            },
          );
        }
      }

      // 2. Await in-flight spool if another request is already downloading this track
      //    (only for start-of-stream requests; non-zero/bounded Range seeks must not block).
      if (!isBoundedOrNonZeroRange && _inFlightSpools.containsKey(spoolKey)) {
        try {
          await _inFlightSpools[spoolKey]?.timeout(const Duration(seconds: 15));
          if (cachedPath != null) {
            final cachedFile = File(cachedPath);
            if (await cachedFile.exists()) {
              return await _serveLocalFile(
                file: cachedFile,
                request: request,
                contentType: _contentTypeForFormat(format),
              );
            }
          }
        } catch (_) {}
      }

      final configBytes = JumoCryptoUtils.hexToBytes(configHex);
      final urls = <String>[targetUrl, ...fallbackUrls.where((u) => u != targetUrl)];

      _onWasmStreamOpened();
      final _WasmCipherWorker worker;
      final int streamId;
      try {
        worker = await _ensureWasmWorker();
        streamId = await worker.openStream(
          canonicalWasmPath: canonicalWasmPath,
          configBytes: configBytes,
        );
      } catch (_) {
        _onWasmStreamClosed();
        rethrow;
      }

      final isStartOfStream = !isBoundedOrNonZeroRange;
      final shouldSpool = allowSpool &&
          isStartOfStream &&
          AudioCacheManager.instance.autoCacheEnabled &&
          !storage.isStorageFull &&
          !storage.isTrackCached(normalizedTrackId) &&
          !AudioCacheManager.instance.isDownloading(trackId) &&
          !_inFlightSpools.containsKey(spoolKey);

      final cancelToken = HttpCancelToken();
      String? tempPartPath;
      String? finalFilePath;
      Future<void> Function()? closeWriteHandle;
      File? partFile;
      Completer<void>? spoolCompleter;
      var finalizedOrAborted = false;
      var spoolReleased = false;
      var streamClosed = false;

      void releaseSpoolLock() {
        if (spoolReleased) return;
        spoolReleased = true;
        _inFlightSpools.remove(spoolKey);
        if (spoolCompleter != null && !spoolCompleter.isCompleted) {
          spoolCompleter.complete();
        }
      }

      Future<void> closeCipherStream() async {
        if (streamClosed) return;
        streamClosed = true;
        try {
          await worker.closeStream(streamId);
        } catch (_) {
        } finally {
          _onWasmStreamClosed();
        }
      }

      Future<void> abortWasmStream() async {
        if (finalizedOrAborted) return;
        finalizedOrAborted = true;
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('WASM cipher stream aborted');
        }
        await closeCipherStream();
        try {
          await closeWriteHandle?.call();
        } catch (_) {}
        final localPartFile = partFile;
        try {
          if (localPartFile != null && await localPartFile.exists()) {
            await localPartFile.delete();
          }
        } catch (_) {}
        releaseSpoolLock();
      }

      cleanupOnError = abortWasmStream;

      // Opens an upstream CDN response with Range resume across fallback URLs.
      const maxRetries = 3;
      final totalAttempts = urls.length + maxRetries;
      var attemptIndex = 0;
      var upstreamOffset = 0;
      var decryptedOffset = 0;
      final waiting = BytesBuilder(copy: false);
      Uint8List? firstOutputChunk;
      int initialStatusCode = 200;

      Future<http.StreamedResponse> openNextUpstream(int fromOffset) async {
        Object? lastError;
        while (attemptIndex < totalAttempts) {
          final url = urls[attemptIndex % urls.length];
          final isRetry = attemptIndex >= urls.length;
          attemptIndex++;
          if (isRetry) {
            await Future<void>.delayed(const Duration(milliseconds: 300));
          }
          if (cancelToken.isCancelled) {
            throw StateError('WASM cipher stream cancelled');
          }
          try {
            final reqHeaders = Map<String, String>.from(headers);
            reqHeaders['range'] = 'bytes=$fromOffset-';
            final upstreamRequest = http.Request('GET', Uri.parse(url))
              ..headers.addAll(reqHeaders);
            final resp = await AppHttpClient.instance.send(
              upstreamRequest,
              cancelToken: cancelToken,
              timeout: const Duration(seconds: 30),
            );
            final code = resp.statusCode;
            if (code >= 200 && code < 300) {
              if (fromOffset > 0 && code != 206) {
                unawaited(resp.stream.listen(null).cancel());
                lastError = StateError('Upstream ignored Range request (HTTP $code)');
                continue;
              }
              return resp;
            }
            unawaited(resp.stream.listen(null).cancel());
            lastError = HttpException('Upstream error: HTTP $code', uri: Uri.parse(url));
          } catch (e) {
            lastError = e;
          }
        }
        throw lastError ?? StateError('No CDN URL worked');
      }

      int computeReadyLength(int bufferedLen, bool ended) {
        if (ended) return bufferedLen;
        if (alignMod <= 0) return bufferedLen;
        final end = decryptedOffset + bufferedLen;
        final normalizedRem = alignRem % alignMod;
        final alignedEnd = ((end - normalizedRem) ~/ alignMod) * alignMod + normalizedRem;
        if (alignedEnd <= decryptedOffset) return 0;
        final ready = alignedEnd - decryptedOffset;
        return ready > bufferedLen ? bufferedLen : ready;
      }

      Future<Uint8List?> decryptReady({required bool ended}) async {
        final ready = computeReadyLength(waiting.length, ended);
        if (ready == 0) {
          return null;
        }
        final buffered = waiting.takeBytes();
        final slice = ready == buffered.length
            ? buffered
            : Uint8List.sublistView(buffered, 0, ready);
        if (ready < buffered.length) {
          waiting.add(Uint8List.fromList(Uint8List.sublistView(buffered, ready)));
        }
        final decrypted = await worker.decryptChunk(
          streamId: streamId,
          offset: decryptedOffset,
          chunk: slice,
        );
        decryptedOffset += ready;
        return decrypted;
      }

      int computeAlignedStart(int targetRawOffset) {
        if (alignMod <= 0 || targetRawOffset <= 0) return targetRawOffset;
        final normalizedRem = alignRem % alignMod;
        if (targetRawOffset < normalizedRem) return 0;
        return ((targetRawOffset - normalizedRem) ~/ alignMod) * alignMod + normalizedRem;
      }

      Future<({
        http.StreamedResponse response,
        StreamIterator<List<int>> iterator,
        bool eof,
        int effectiveSkip,
        int? rawTotalLength,
        Uint8List? firstChunk,
        bool failedMagic,
      })> primeFromStart() async {
        final resp = await openNextUpstream(0);
        final iter = StreamIterator<List<int>>(resp.stream);
        var eof = false;
        final rawTotal = _parseUpstreamTotalLength(resp, 0);

        final int minPrimedBytes;
        if (skipBytes > 0) {
          minPrimedBytes = skipBytes +
              (validateAudioMagic ? (isOggFormat ? 40 : 4) : 0);
        } else if (isOggFormat && validateAudioMagic) {
          minPrimedBytes = spotifyOggHeaderBytes + 40;
        } else if (validateAudioMagic) {
          minPrimedBytes = 4;
        } else {
          minPrimedBytes = 0;
        }

        Uint8List? firstChunk;
        var effectiveSkip = 0;
        var failedMagic = false;

        if (minPrimedBytes > 0) {
          final primed = BytesBuilder(copy: false);
          while (primed.length < minPrimedBytes && !eof) {
            if (await iter.moveNext()) {
              final chunk = iter.current;
              if (chunk.isNotEmpty) {
                upstreamOffset += chunk.length;
                waiting.add(chunk);
                final decrypted = await decryptReady(ended: false);
                if (decrypted != null && decrypted.isNotEmpty) {
                  primed.add(decrypted);
                }
              }
            } else {
              eof = true;
              final tail = await decryptReady(ended: true);
              if (tail != null && tail.isNotEmpty) {
                primed.add(tail);
              }
            }
          }
          final rawPrimed = primed.takeBytes();
          if (skipBytes > 0) {
            if (_hasAudioMagicAt(rawPrimed, skipBytes)) {
              effectiveSkip = skipBytes;
            } else if (isOggFormat && _isStandardOggBosPageAt(rawPrimed, 0)) {
              effectiveSkip = 0;
            } else {
              effectiveSkip = skipBytes;
            }
          } else if (isOggFormat && hasLeadingSpotifyOggHeader(rawPrimed)) {
            effectiveSkip = spotifyOggHeaderBytes;
          } else {
            effectiveSkip = 0;
          }
          firstChunk = effectiveSkip >= rawPrimed.length
              ? Uint8List(0)
              : Uint8List.fromList(Uint8List.sublistView(rawPrimed, effectiveSkip));
          if (validateAudioMagic &&
              (firstChunk.isEmpty || !_hasValidAudioMagic(firstChunk))) {
            logger.e(
              '[AudioStreamingProxy] Decrypted WASM stream failed audio magic check for '
              '$trackTitle (format=$format, skipBytes=$skipBytes, effectiveSkip=$effectiveSkip, '
              'primedLen=${rawPrimed.length})',
            );
            failedMagic = true;
          }
        }

        return (
          response: resp,
          iterator: iter,
          eof: eof,
          effectiveSkip: effectiveSkip,
          rawTotalLength: rawTotal,
          firstChunk: firstChunk,
          failedMagic: failedMagic,
        );
      }

      // Path B: Non-zero or bounded HTTP Range request (random-access WASM seek).
      late http.StreamedResponse activeResponse;
      late StreamIterator<List<int>> activeIterator;
      var hasOpenProbeIterator = false;
      var primedEof = false;
      var effectiveSkip = 0;
      int? rawTotalLength;

      if (isBoundedOrNonZeroRange) {
        var meta = _wasmStreamMeta[spoolKey];
        if (meta == null) {
          final probed = await primeFromStart();
          if (probed.failedMagic) {
            await probed.iterator.cancel();
            await abortWasmStream();
            return shelf.Response.internalServerError(
              body: 'Decrypted stream failed audio magic check',
            );
          }
          effectiveSkip = probed.effectiveSkip;
          rawTotalLength = probed.rawTotalLength;
          _cacheWasmMeta(
            spoolKey,
            effectiveSkip: effectiveSkip,
            rawTotalLength: rawTotalLength,
          );
          meta = (effectiveSkip: effectiveSkip, rawTotalLength: rawTotalLength);
          activeResponse = probed.response;
          activeIterator = probed.iterator;
          hasOpenProbeIterator = true;
          primedEof = probed.eof;
          initialStatusCode = probed.response.statusCode;
          firstOutputChunk = probed.firstChunk;
        } else {
          effectiveSkip = meta.effectiveSkip;
          rawTotalLength = meta.rawTotalLength;
        }

        if (rawTotalLength != null && rawTotalLength > effectiveSkip) {
          final plainTotalLength = rawTotalLength - effectiveSkip;
          final parsedRange = _parseHttpRangeHeader(rawClientRange, plainTotalLength);
          if (parsedRange != null) {
            if (parsedRange.isUnsatisfiable) {
              if (hasOpenProbeIterator) {
                try {
                  await activeIterator.cancel();
                } catch (_) {}
              }
              await abortWasmStream();
              return _rangeNotSatisfiableResponse(plainTotalLength);
            }

            if (isHeadRequest) {
              if (hasOpenProbeIterator) {
                try {
                  await activeIterator.cancel();
                } catch (_) {}
              }
              await abortWasmStream();
              return shelf.Response(
                206,
                headers: {
                  'content-type': _contentTypeForFormat(format),
                  'content-range': 'bytes ${parsedRange.start}-${parsedRange.end}/$plainTotalLength',
                  'content-length': parsedRange.length.toString(),
                  'accept-ranges': 'bytes',
                },
              );
            }

            // If we probed from offset 0 above, cancel the probe stream before seeking.
            if (hasOpenProbeIterator) {
              try {
                await activeIterator.cancel();
              } catch (_) {}
            }
            waiting.takeBytes();
            attemptIndex = 0;
            final rawStart = parsedRange.start + effectiveSkip;
            final alignedStart = computeAlignedStart(rawStart);
            final leadingTrim = rawStart - alignedStart;
            upstreamOffset = alignedStart;
            decryptedOffset = alignedStart;

            var rangeResponse = await openNextUpstream(alignedStart);
            var rangeIterator = StreamIterator<List<int>>(rangeResponse.stream);
            Completer<void>? rangeResumeCompleter;
            late final StreamController<List<int>> rangeController;
            rangeController = StreamController<List<int>>(
              onListen: () {
                final c = rangeResumeCompleter;
                rangeResumeCompleter = null;
                if (c != null && !c.isCompleted) c.complete();
              },
              onPause: () {
                rangeResumeCompleter ??= Completer<void>();
              },
              onResume: () {
                final c = rangeResumeCompleter;
                rangeResumeCompleter = null;
                if (c != null && !c.isCompleted) c.complete();
              },
              onCancel: () async {
                final c = rangeResumeCompleter;
                rangeResumeCompleter = null;
                if (c != null && !c.isCompleted) c.complete();
                await abortWasmStream();
                try {
                  await rangeIterator.cancel();
                } catch (_) {}
              },
            );

            unawaited(() async {
              var trimRemaining = leadingTrim;
              var remainingToEmit = parsedRange.length;

              void emitTrimmed(Uint8List chunk) {
                if (chunk.isEmpty || remainingToEmit <= 0) return;
                var view = chunk;
                if (trimRemaining > 0) {
                  if (view.length <= trimRemaining) {
                    trimRemaining -= view.length;
                    return;
                  }
                  view = Uint8List.sublistView(view, trimRemaining);
                  trimRemaining = 0;
                }
                if (view.length > remainingToEmit) {
                  view = Uint8List.sublistView(view, 0, remainingToEmit);
                }
                if (view.isNotEmpty) {
                  rangeController.add(view);
                  remainingToEmit -= view.length;
                }
              }

              try {
                while (remainingToEmit > 0 &&
                    !finalizedOrAborted &&
                    !rangeController.isClosed) {
                  bool hasNext;
                  try {
                    hasNext = await rangeIterator.moveNext();
                  } catch (e) {
                    try {
                      await rangeIterator.cancel();
                    } catch (_) {}
                    if (finalizedOrAborted || rangeController.isClosed) break;
                    logger.w(
                      '[AudioStreamingProxy] WASM range upstream interrupted at offset $upstreamOffset, retrying: $e',
                    );
                    rangeResponse = await openNextUpstream(upstreamOffset);
                    rangeIterator = StreamIterator<List<int>>(rangeResponse.stream);
                    continue;
                  }

                  if (!hasNext) {
                    final tail = await decryptReady(ended: true);
                    if (tail != null && tail.isNotEmpty) {
                      emitTrimmed(tail);
                    }
                    break;
                  }

                  while (rangeController.isPaused &&
                      !finalizedOrAborted &&
                      !rangeController.isClosed) {
                    rangeResumeCompleter ??= Completer<void>();
                    await rangeResumeCompleter!.future;
                  }
                  if (finalizedOrAborted || rangeController.isClosed) break;

                  final chunk = rangeIterator.current;
                  if (chunk.isEmpty) continue;
                  upstreamOffset += chunk.length;
                  waiting.add(chunk);

                  final decrypted = await decryptReady(ended: false);
                  if (finalizedOrAborted || rangeController.isClosed) break;
                  if (decrypted != null && decrypted.isNotEmpty) {
                    emitTrimmed(decrypted);
                  }
                }

                if (finalizedOrAborted) return;
                finalizedOrAborted = true;
                if (!cancelToken.isCancelled) {
                  cancelToken.cancel('Range satisfied');
                }
                try {
                  await rangeIterator.cancel();
                } catch (_) {}
                if (!rangeController.isClosed) {
                  await rangeController.close();
                }
                releaseSpoolLock();
              } catch (e, st) {
                final wasAborted = finalizedOrAborted;
                try {
                  await rangeIterator.cancel();
                } catch (_) {}
                await abortWasmStream();
                if (!wasAborted && !rangeController.isClosed) {
                  rangeController.addError(e, st);
                  await rangeController.close();
                }
              } finally {
                await closeCipherStream();
              }
            }());

            return shelf.Response(
              206,
              body: rangeController.stream,
              headers: {
                'content-type': _contentTypeForFormat(format),
                'content-range': 'bytes ${parsedRange.start}-${parsedRange.end}/$plainTotalLength',
                'content-length': parsedRange.length.toString(),
                'accept-ranges': 'bytes',
              },
              context: const {'shelf.io.buffer_output': false},
            );
          }
        }
        // If total length is unknown or range couldn't be parsed, fall through to Path A.
        if (firstOutputChunk == null) {
          final probed = await primeFromStart();
          if (probed.failedMagic) {
            await probed.iterator.cancel();
            await abortWasmStream();
            return shelf.Response.internalServerError(
              body: 'Decrypted stream failed audio magic check',
            );
          }
          activeResponse = probed.response;
          activeIterator = probed.iterator;
          primedEof = probed.eof;
          initialStatusCode = probed.response.statusCode;
          effectiveSkip = probed.effectiveSkip;
          rawTotalLength = probed.rawTotalLength;
          firstOutputChunk = probed.firstChunk;
          _cacheWasmMeta(
            spoolKey,
            effectiveSkip: effectiveSkip,
            rawTotalLength: rawTotalLength,
          );
        }
      } else {
        // Path A: Prime the first upstream response, strip any leading header
        // (explicit skipBytes or legacy unstripped Spotify 167-byte Ogg header),
        // and validate magic bytes BEFORE sending HTTP 200 or creating a cache .part file.
        // NOTE: decryptedOffset remains strictly aligned to the raw upstream cipher
        // byte stream so subsequent chunks stay aligned with alignMod/alignRem.
        final probed = await primeFromStart();
        if (probed.failedMagic) {
          await probed.iterator.cancel();
          await abortWasmStream();
          return shelf.Response.internalServerError(
            body: 'Decrypted stream failed audio magic check',
          );
        }
        activeResponse = probed.response;
        activeIterator = probed.iterator;
        primedEof = probed.eof;
        initialStatusCode = probed.response.statusCode;
        effectiveSkip = probed.effectiveSkip;
        rawTotalLength = probed.rawTotalLength;
        firstOutputChunk = probed.firstChunk;
        _cacheWasmMeta(
          spoolKey,
          effectiveSkip: effectiveSkip,
          rawTotalLength: rawTotalLength,
        );
      }

      final plainTotalLength =
          (rawTotalLength != null && rawTotalLength > effectiveSkip)
              ? (rawTotalLength - effectiveSkip)
              : null;

      if (isHeadRequest) {
        try {
          await activeIterator.cancel();
        } catch (_) {}
        await abortWasmStream();
        return shelf.Response.ok(
          null,
          headers: {
            'content-type': _contentTypeForFormat(format),
            if (plainTotalLength != null) ...{
              'accept-ranges': 'bytes',
              'content-length': plainTotalLength.toString(),
            } else
              'accept-ranges': 'none',
          },
        );
      }

      final int pathAStatusCode;
      final Map<String, String> pathAHeaders;
      if (plainTotalLength != null) {
        if (rawClientRange != null && !isBoundedOrNonZeroRange) {
          pathAStatusCode = 206;
          pathAHeaders = <String, String>{
            'content-type': _contentTypeForFormat(format),
            'accept-ranges': 'bytes',
            'content-range': 'bytes 0-${plainTotalLength - 1}/$plainTotalLength',
            'content-length': plainTotalLength.toString(),
          };
        } else {
          pathAStatusCode = 200;
          pathAHeaders = <String, String>{
            'content-type': _contentTypeForFormat(format),
            'accept-ranges': 'bytes',
            'content-length': plainTotalLength.toString(),
          };
        }
      } else {
        pathAStatusCode = initialStatusCode == 206 ? 200 : initialStatusCode;
        pathAHeaders = <String, String>{
          'content-type': _contentTypeForFormat(format),
          'accept-ranges': 'none',
        };
      }

      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(
          normalizedTrackId,
          videoId,
          extension: format,
        );
        finalFilePath = '${cacheDir.path}/$fileName';
        tempPartPath = '$finalFilePath.part';
        partFile = File(tempPartPath);
        spoolCompleter = Completer<void>();
        spoolCompleter.future.ignore();
        _inFlightSpools[spoolKey] = spoolCompleter.future;

        // Decoupled full-speed spooling path (Option A):
        // Drain upstream and decrypt directly to .part regardless of libmpv
        // backpressure using a RandomAccessFile (avoiding IOSink flush/add
        // races when tailing concurrently), close the WASM cipher handle
        // immediately at EOF, and serve the consumer from a bounded RAM queue
        // falling back to disk tailing if the consumer pauses or lags behind.
        final writeRaf = await partFile.open(mode: FileMode.write);
        final liveBufferCap = _wasmLiveBufferCapBytes;
        final liveQueue = Queue<Uint8List>();
        var queuedBytes = 0;
        var spooledBytes = 0;
        var consumerOffset = 0;
        var consumerSwitchedToDisk = false;
        var consumerCancelled = false;
        var producerFinished = false;
        var writeRafClosed = false;
        var promotionRequested = false;
        Future<void>? activeWrite;
        Future<void>? activeDiskRead;
        Completer<void>? promotionGate;
        Object? producerError;
        StackTrace? producerStack;
        String activeReadPath = tempPartPath;
        Completer<void>? dataWakeup;
        Completer<void>? resumeCompleter;
        var drainRunning = false;

        void wakeData() {
          final c = dataWakeup;
          dataWakeup = null;
          if (c != null && !c.isCompleted) c.complete();
        }

        void wakeResume() {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        }

        Future<void> closeWriteRafSafely() async {
          if (writeRafClosed) return;
          writeRafClosed = true;
          final inflight = activeWrite;
          if (inflight != null) {
            try {
              await inflight;
            } catch (_) {}
          }
          try {
            await writeRaf.close();
          } catch (_) {}
        }

        closeWriteHandle = closeWriteRafSafely;

        late final StreamController<List<int>> streamController;

        Future<void> emitSpooledChunk(Uint8List chunk) async {
          if (chunk.isEmpty) return;
          if (!writeRafClosed && !finalizedOrAborted) {
            final wf = writeRaf.writeFrom(chunk);
            activeWrite = wf;
            try {
              await wf;
            } finally {
              if (identical(activeWrite, wf)) {
                activeWrite = null;
              }
            }
            spooledBytes += chunk.length;
          }
          if (!consumerCancelled && !consumerSwitchedToDisk) {
            if (!streamController.isPaused &&
                liveQueue.isEmpty &&
                !streamController.isClosed) {
              streamController.add(chunk);
              consumerOffset += chunk.length;
            } else if (queuedBytes + chunk.length <= liveBufferCap) {
              liveQueue.addLast(chunk);
              queuedBytes += chunk.length;
            } else {
              consumerSwitchedToDisk = true;
              liveQueue.clear();
              queuedBytes = 0;
            }
          }
          wakeData();
        }

        Future<void> runDrainLoop() async {
          if (drainRunning) return;
          drainRunning = true;
          RandomAccessFile? tailRaf;
          String? tailRafPath;
          Uint8List? pendingDiskChunk;

          Future<void> closeTailRaf() async {
            final raf = tailRaf;
            tailRaf = null;
            tailRafPath = null;
            if (raf != null) {
              try {
                await raf.close();
              } catch (_) {}
            }
          }

          try {
            while (!consumerCancelled && !streamController.isClosed) {
              if (streamController.isPaused) {
                resumeCompleter ??= Completer<void>();
                await resumeCompleter!.future;
                continue;
              }

              if (pendingDiskChunk != null) {
                final bytes = pendingDiskChunk;
                pendingDiskChunk = null;
                streamController.add(bytes);
                consumerOffset += bytes.length;
                continue;
              }

              if (!consumerSwitchedToDisk && liveQueue.isNotEmpty) {
                while (!streamController.isPaused &&
                    !consumerCancelled &&
                    !consumerSwitchedToDisk &&
                    liveQueue.isNotEmpty &&
                    !streamController.isClosed) {
                  final next = liveQueue.removeFirst();
                  queuedBytes -= next.length;
                  streamController.add(next);
                  consumerOffset += next.length;
                }
                continue;
              }

              if (consumerSwitchedToDisk) {
                if (promotionRequested && promotionGate != null) {
                  await closeTailRaf();
                  await promotionGate!.future;
                  continue;
                }
                if (consumerOffset < spooledBytes) {
                  if (promotionRequested || consumerCancelled || streamController.isClosed) {
                    continue;
                  }
                  const diskChunkSize = 64 * 1024;
                  final remaining = spooledBytes - consumerOffset;
                  final toRead = remaining < diskChunkSize ? remaining : diskChunkSize;
                  final readPath = activeReadPath;
                  final readFuture = () async {
                    if (tailRaf == null || tailRafPath != readPath) {
                      await closeTailRaf();
                      tailRaf = await File(readPath).open(mode: FileMode.read);
                      tailRafPath = readPath;
                    }
                    await tailRaf!.setPosition(consumerOffset);
                    return await tailRaf!.read(toRead);
                  }();
                  activeDiskRead = readFuture;
                  Uint8List bytes;
                  try {
                    bytes = await readFuture;
                  } catch (_) {
                    await closeTailRaf();
                    rethrow;
                  } finally {
                    if (identical(activeDiskRead, readFuture)) {
                      activeDiskRead = null;
                    }
                  }
                  if (consumerCancelled || streamController.isClosed) break;
                  if (bytes.isEmpty) {
                    if (producerFinished) break;
                    dataWakeup ??= Completer<void>();
                    await dataWakeup!.future;
                    continue;
                  }
                  if (!streamController.isPaused) {
                    streamController.add(bytes);
                    consumerOffset += bytes.length;
                  } else {
                    pendingDiskChunk = bytes;
                  }
                  continue;
                }
              }

              if (producerFinished) {
                await closeTailRaf();
                if (!streamController.isClosed) {
                  await streamController.close();
                }
                break;
              }
              if (producerError != null) {
                await closeTailRaf();
                if (!streamController.isClosed) {
                  streamController.addError(producerError!, producerStack);
                  await streamController.close();
                }
                break;
              }
              dataWakeup ??= Completer<void>();
              await dataWakeup!.future;
            }
          } catch (e, st) {
            if (!consumerCancelled && !streamController.isClosed) {
              streamController.addError(e, st);
              await streamController.close();
            }
          } finally {
            await closeTailRaf();
            drainRunning = false;
          }
        }

        streamController = StreamController<List<int>>(
          onListen: () {
            unawaited(runDrainLoop());
          },
          onPause: () {
            resumeCompleter ??= Completer<void>();
          },
          onResume: () {
            wakeResume();
            unawaited(runDrainLoop());
          },
          onCancel: () async {
            consumerCancelled = true;
            liveQueue.clear();
            queuedBytes = 0;
            wakeData();
            wakeResume();
            if (!producerFinished) {
              // Abort FIRST so finalizedOrAborted is set before activeIterator.cancel()
              // can cause moveNext() to resolve to false (clean EOF) and promote .part.
              await abortWasmStream();
              try {
                await activeIterator.cancel();
              } catch (_) {}
            }
          },
        );

        // Producer loop runs at full network speed independent of consumer pause.
        unawaited(() async {
          try {
            if (firstOutputChunk != null && firstOutputChunk.isNotEmpty) {
              await emitSpooledChunk(firstOutputChunk);
            }

            while (!primedEof && !finalizedOrAborted) {
              bool hasNext;
              try {
                hasNext = await activeIterator.moveNext();
              } catch (e) {
                try {
                  await activeIterator.cancel();
                } catch (_) {}
                if (finalizedOrAborted) break;
                logger.w(
                  '[AudioStreamingProxy] WASM upstream interrupted at offset $upstreamOffset, retrying: $e',
                );
                activeResponse = await openNextUpstream(upstreamOffset);
                activeIterator = StreamIterator<List<int>>(activeResponse.stream);
                continue;
              }

              if (!hasNext) {
                final tail = await decryptReady(ended: true);
                if (tail != null && tail.isNotEmpty) {
                  await emitSpooledChunk(tail);
                }
                break;
              }

              final chunk = activeIterator.current;
              if (chunk.isEmpty) continue;
              upstreamOffset += chunk.length;
              waiting.add(chunk);

              final decrypted = await decryptReady(ended: false);
              if (finalizedOrAborted) break;
              if (decrypted != null && decrypted.isNotEmpty) {
                await emitSpooledChunk(decrypted);
              }
            }

            if (finalizedOrAborted || consumerCancelled) {
              if (!finalizedOrAborted) {
                await abortWasmStream();
              }
              return;
            }
            finalizedOrAborted = true;

            // Close WASM cipher handle ASAP so idle teardown timer starts now.
            await closeCipherStream();
            try {
              await activeIterator.cancel();
            } catch (_) {}

            final localPart = partFile;
            await closeWriteRafSafely();
            if (localPart != null && spooledBytes > 0) {
              try {
                // Ensure any in-flight disk read closes its handle before Windows rename.
                promotionRequested = true;
                promotionGate = Completer<void>();
                final inflightRead = activeDiskRead;
                if (inflightRead != null) {
                  try {
                    await inflightRead;
                  } catch (_) {}
                }

                if (await localPart.exists() && await localPart.length() > 0) {
                  await storage.registerCompletedDownload(
                    trackId: normalizedTrackId,
                    videoId: videoId,
                    tempPartPath: tempPartPath!,
                    finalFilePath: finalFilePath!,
                    trackTitle: trackTitle,
                    artistName: artistName,
                    isUserDownload: false,
                    qualityInfo: qualityInfo,
                  );
                  activeReadPath = finalFilePath!;
                  AudioCacheManager.instance.coordinator.setCompleted(trackId);
                  logger.i('[AudioStreamingProxy] WASM-decrypted track cached: $trackTitle');
                }
              } catch (e) {
                logger.w('[AudioStreamingProxy] Failed to finalize cached WASM audio: $e');
                try {
                  if (await localPart.exists()) await localPart.delete();
                } catch (_) {}
              } finally {
                promotionRequested = false;
                final gate = promotionGate;
                promotionGate = null;
                if (gate != null && !gate.isCompleted) gate.complete();
                releaseSpoolLock();
              }
            } else {
              try {
                if (localPart != null && await localPart.exists()) {
                  await localPart.delete();
                }
              } catch (_) {}
              releaseSpoolLock();
            }

            producerFinished = true;
            wakeData();
            wakeResume();
          } catch (e, st) {
            producerError = e;
            producerStack = st;
            logger.w(
              '[AudioStreamingProxy] WASM spooled producer error for $trackTitle: $e',
              error: e,
              stackTrace: st,
            );
            try {
              await activeIterator.cancel();
            } catch (_) {}
            await closeWriteRafSafely();
            await abortWasmStream();
            producerFinished = true;
            wakeData();
            wakeResume();
          } finally {
            await closeWriteRafSafely();
            await closeCipherStream();
          }
        }());

        return shelf.Response(
          pathAStatusCode,
          body: streamController.stream,
          headers: pathAHeaders,
          context: const {'shelf.io.buffer_output': false},
        );
      }

      // Non-spooled fallback: preserve backpressured streaming path.
      Completer<void>? resumeCompleter;
      late final StreamController<List<int>> streamController;
      streamController = StreamController<List<int>>(
        onListen: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onCancel: () async {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
          await abortWasmStream();
          try {
            await activeIterator.cancel();
          } catch (_) {}
        },
      );

      unawaited(() async {
        try {
          if (firstOutputChunk != null && firstOutputChunk.isNotEmpty) {
            streamController.add(firstOutputChunk);
          }

          while (!primedEof && !finalizedOrAborted && !streamController.isClosed) {
            bool hasNext;
            try {
              hasNext = await activeIterator.moveNext();
            } catch (e) {
              try {
                await activeIterator.cancel();
              } catch (_) {}
              if (finalizedOrAborted || streamController.isClosed) break;
              logger.w(
                '[AudioStreamingProxy] WASM upstream interrupted at offset $upstreamOffset, retrying: $e',
              );
              activeResponse = await openNextUpstream(upstreamOffset);
              activeIterator = StreamIterator<List<int>>(activeResponse.stream);
              continue;
            }

            if (!hasNext) {
              final tail = await decryptReady(ended: true);
              if (tail != null && tail.isNotEmpty) {
                streamController.add(tail);
              }
              break;
            }

            while (streamController.isPaused &&
                !finalizedOrAborted &&
                !streamController.isClosed) {
              resumeCompleter ??= Completer<void>();
              await resumeCompleter!.future;
            }
            if (finalizedOrAborted || streamController.isClosed) break;

            final chunk = activeIterator.current;
            if (chunk.isEmpty) continue;
            upstreamOffset += chunk.length;
            waiting.add(chunk);

            final decrypted = await decryptReady(ended: false);
            if (finalizedOrAborted || streamController.isClosed) break;
            if (decrypted != null && decrypted.isNotEmpty) {
              streamController.add(decrypted);
            }
          }

          if (finalizedOrAborted) return;
          finalizedOrAborted = true;
          try {
            await activeIterator.cancel();
          } catch (_) {}
          if (!streamController.isClosed) {
            await streamController.close();
          }
          releaseSpoolLock();
        } catch (e, st) {
          final wasAborted = finalizedOrAborted;
          try {
            await activeIterator.cancel();
          } catch (_) {}
          await abortWasmStream();
          if (!wasAborted && !streamController.isClosed) {
            streamController.addError(e, st);
            await streamController.close();
          }
        } finally {
          await closeCipherStream();
        }
      }());

      return shelf.Response(
        pathAStatusCode,
        body: streamController.stream,
        headers: pathAHeaders,
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      if (cleanupOnError != null) {
        await cleanupOnError();
      }
      logger.e('[AudioStreamingProxy] WASM cipher stream error: $e', error: e, stackTrace: stack);
      return shelf.Response.internalServerError(body: 'WASM cipher stream error: $e');
    }
  }

  static final RegExp _extXMapUriRegex = RegExp(
    r'URI="([^"]+)"|URI=([^,\s]+)',
    caseSensitive: false,
  );
  static final RegExp _bandwidthRegex = RegExp(
    r'BANDWIDTH=(\d+)',
    caseSensitive: false,
  );

  /// Assembles an HLS `.m3u8` stream (optional fMP4 `#EXT-X-MAP` init + segments)
  /// into a single sequential audio stream for live playback and offline caching/downloading.
  Future<shelf.Response> _handleHlsStream({
    required shelf.Request request,
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
    required String targetUrl,
    required Map<String, String> headers,
    Map<String, dynamic>? customData,
    bool allowSpool = true,
    ActiveTrackQualityInfo? qualityInfo,
  }) async {
    void Function()? releaseSpoolLock;
    try {
      final storage = AudioStorageService.instance;
      final cacheDir = storage.cacheDirectory;
      final container = customData?['container']?.toString() ?? 'm4a';
      final contentType = _contentTypeForFormat(container);
      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = '$normalizedTrackId|$videoId';

      final cachedPath = storage.getCachedPath(trackId) ??
          (videoId.isNotEmpty ? storage.getCachedPath(videoId) : null) ??
          (cacheDir != null
              ? '${cacheDir.path}/${storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: container == 'mp4' ? 'm4a' : container)}'
              : null);
      if (cachedPath != null) {
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          return await _serveLocalFile(
            file: cachedFile,
            request: request,
            contentType: contentType,
          );
        }
      }

      if (request.method.toUpperCase() == 'HEAD') {
        return shelf.Response.ok(
          null,
          headers: {
            'content-type': contentType,
            'accept-ranges': 'none',
          },
        );
      }

      if (_inFlightSpools.containsKey(spoolKey)) {
        try {
          logger.d('[AudioStreamingProxy] Awaiting in-flight HLS spool for $trackTitle');
          await _inFlightSpools[spoolKey]?.timeout(const Duration(seconds: 15));
          if (cachedPath != null) {
            final cachedFile = File(cachedPath);
            if (await cachedFile.exists()) {
              return await _serveLocalFile(
                file: cachedFile,
                request: request,
                contentType: contentType,
              );
            }
          }
        } catch (_) {}
      }

      final cancelToken = HttpCancelToken();

      Future<({Uri uri, String text})> fetchPlaylist(String url) async {
        final bytes = await AppHttpClient.instance.getBytes(
          url,
          headers: headers,
          cancelToken: cancelToken,
          timeout: const Duration(seconds: 30),
        );
        return (uri: Uri.parse(url), text: utf8.decode(bytes));
      }

      var playlist = await fetchPlaylist(targetUrl);
      var lines = const LineSplitter()
          .convert(playlist.text)
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      // If master playlist, select the highest-bandwidth variant media playlist.
      if (lines.any((l) => l.startsWith('#EXT-X-STREAM-INF'))) {
        String? bestVariantUri;
        var bestBandwidth = -1;
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
          final bwMatch = _bandwidthRegex.firstMatch(line);
          final bw = bwMatch != null ? (int.tryParse(bwMatch.group(1)!) ?? 0) : 0;
          for (var j = i + 1; j < lines.length; j++) {
            final nextLine = lines[j];
            if (nextLine.startsWith('#')) continue;
            if (bw >= bestBandwidth) {
              bestBandwidth = bw;
              bestVariantUri = playlist.uri.resolve(nextLine).toString();
            }
            break;
          }
        }
        if (bestVariantUri != null) {
          playlist = await fetchPlaylist(bestVariantUri);
          lines = const LineSplitter()
              .convert(playlist.text)
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty)
              .toList();
        }
      }

      String? initSegmentUrl;
      final segmentUrls = <String>[];
      for (final line in lines) {
        if (line.startsWith('#EXT-X-MAP:')) {
          final match = _extXMapUriRegex.firstMatch(line);
          final rawMapUri = match?.group(1) ?? match?.group(2);
          if (rawMapUri != null && rawMapUri.isNotEmpty) {
            initSegmentUrl ??= playlist.uri.resolve(rawMapUri).toString();
          }
          continue;
        }
        if (line.startsWith('#')) continue;
        segmentUrls.add(playlist.uri.resolve(line).toString());
      }

      if (segmentUrls.isEmpty) {
        return shelf.Response(502, body: 'Empty HLS media playlist');
      }

      final allUrls = <String>[
        ?initSegmentUrl,
        ...segmentUrls,
      ];

      final isStartOfStream = request.headers['range'] == null ||
          request.headers['range'] == 'bytes=0-' ||
          request.headers['range'] == 'bytes=0';
      final shouldSpool = allowSpool &&
          isStartOfStream &&
          AudioCacheManager.instance.autoCacheEnabled &&
          !storage.isStorageFull &&
          !storage.isTrackCached(normalizedTrackId) &&
          !AudioCacheManager.instance.isDownloading(trackId) &&
          !_inFlightSpools.containsKey(spoolKey);

      String? tempPartPath;
      String? finalFilePath;
      IOSink? fileSink;
      File? partFile;
      Completer<void>? spoolCompleter;
      var spoolReleased = false;

      if (shouldSpool && cacheDir != null) {
        final ext = container == 'mp4' ? 'm4a' : container;
        final fileName = storage.buildSafeCacheFileName(
          normalizedTrackId,
          videoId,
          extension: ext,
        );
        finalFilePath = '${cacheDir.path}/$fileName';
        tempPartPath = '$finalFilePath.part';
        partFile = File(tempPartPath);
        fileSink = partFile.openWrite();
        spoolCompleter = Completer<void>();
        spoolCompleter.future.ignore();
        _inFlightSpools[spoolKey] = spoolCompleter.future;
      }

      releaseSpoolLock = () {
        if (spoolReleased || spoolCompleter == null) return;
        spoolReleased = true;
        _inFlightSpools.remove(spoolKey);
        if (!spoolCompleter.isCompleted) {
          spoolCompleter.complete();
        }
      };

      var isCancelled = false;
      var sinkClosed = false;
      Completer<void>? resumeCompleter;

      Future<void> cleanupPartialFile() async {
        final localSink = fileSink;
        final localPart = partFile;
        if (localSink != null && !sinkClosed) {
          sinkClosed = true;
          try {
            await localSink.close();
          } catch (_) {}
        }
        if (localPart != null) {
          try {
            if (await localPart.exists()) await localPart.delete();
          } catch (_) {}
        }
        releaseSpoolLock?.call();
      }

      void wakeLoop() {
        final c = resumeCompleter;
        resumeCompleter = null;
        if (c != null && !c.isCompleted) c.complete();
      }

      late final StreamController<List<int>> streamController;
      streamController = StreamController<List<int>>(
        onListen: wakeLoop,
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: wakeLoop,
        onCancel: () async {
          isCancelled = true;
          if (!cancelToken.isCancelled) {
            cancelToken.cancel('Client disconnected');
          }
          wakeLoop();
          await cleanupPartialFile();
        },
      );

      unawaited(() async {
        try {
          for (final segUrl in allUrls) {
            if (isCancelled || streamController.isClosed) break;

            while ((!streamController.hasListener || streamController.isPaused) &&
                !isCancelled &&
                !streamController.isClosed) {
              resumeCompleter ??= Completer<void>();
              await resumeCompleter!.future;
            }
            if (isCancelled || streamController.isClosed) break;

            final segBytes = await AppHttpClient.instance.getBytes(
              segUrl,
              headers: headers,
              cancelToken: cancelToken,
              timeout: const Duration(seconds: 30),
            );
            if (isCancelled || streamController.isClosed) break;
            if (segBytes.isEmpty) continue;

            if (!sinkClosed) {
              try {
                fileSink?.add(segBytes);
              } catch (_) {}
            }
            streamController.add(segBytes);
            await Future<void>.delayed(Duration.zero);
          }

          if (isCancelled) {
            await cleanupPartialFile();
            if (!streamController.isClosed) {
              await streamController.close();
            }
            return;
          }

          if (!streamController.isClosed) {
            await streamController.close();
          }
          final localPartFile = partFile;
          final localSink = fileSink;
          if (localSink != null && !sinkClosed) {
            sinkClosed = true;
            try {
              await localSink.flush();
              await localSink.close();
              if (localPartFile != null &&
                  await localPartFile.exists() &&
                  await localPartFile.length() > 0) {
                await storage.registerCompletedDownload(
                  trackId: normalizedTrackId,
                  videoId: videoId,
                  tempPartPath: tempPartPath!,
                  finalFilePath: finalFilePath!,
                  trackTitle: trackTitle,
                  artistName: artistName,
                  isUserDownload: false,
                  qualityInfo: qualityInfo,
                );
                AudioCacheManager.instance.coordinator.setCompleted(trackId);
                logger.i('[AudioStreamingProxy] HLS track assembled and cached: $trackTitle');
              }
            } finally {
              releaseSpoolLock?.call();
            }
          } else {
            releaseSpoolLock?.call();
          }
        } catch (e, st) {
          if (isCancelled || e is HttpCancelledException) {
            logger.d('[AudioStreamingProxy] HLS stream cancelled: $trackTitle');
            await cleanupPartialFile();
            if (!streamController.isClosed) {
              await streamController.close();
            }
          } else {
            logger.e(
              '[AudioStreamingProxy] Error assembling HLS stream: $e',
              error: e,
              stackTrace: st,
            );
            if (!streamController.isClosed) {
              streamController.addError(e, st);
              await streamController.close();
            }
            await cleanupPartialFile();
          }
        }
      }());

      return shelf.Response.ok(
        streamController.stream,
        headers: {
          'content-type': contentType,
          'accept-ranges': 'none',
        },
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      releaseSpoolLock?.call();
      logger.e('[AudioStreamingProxy] HLS stream error: $e', error: e, stackTrace: stack);
      return shelf.Response.internalServerError(body: 'HLS stream error: $e');
    }
  }
}

/// Reusable background isolate that owns a pooled [WasmCipherEngine] so heavy
/// cartridge `.wasm` modules decompress once and stay warm across tracks.
class _WasmCipherWorker {
  _WasmCipherWorker._(
    this._isolate,
    this._receivePort,
    this._errorPort,
    this._exitPort,
    this._workerPort,
  );

  final Isolate _isolate;
  final ReceivePort _receivePort;
  final ReceivePort _errorPort;
  final ReceivePort _exitPort;
  final SendPort _workerPort;
  final Map<int, Completer<Object?>> _pending = {};
  int _nextId = 0;
  bool _closed = false;

  bool get isClosed => _closed;

  static Future<_WasmCipherWorker> start() async {
    final receivePort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final readyCompleter = Completer<SendPort>();

    final isolate = await Isolate.spawn(
      _entryPoint,
      receivePort.sendPort,
      onError: errorPort.sendPort,
      onExit: exitPort.sendPort,
      debugName: 'wisp-wasm-cipher-worker',
    );

    _WasmCipherWorker? instance;

    receivePort.listen((message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(message);
        }
        return;
      }
      if (message is (int, bool, Object?)) {
        final (id, ok, payload) = message;
        final completer = instance?._pending.remove(id);
        if (completer == null || completer.isCompleted) return;
        if (ok) {
          completer.complete(payload);
        } else {
          completer.completeError(StateError(payload?.toString() ?? 'WASM worker error'));
        }
      }
    });

    errorPort.listen((message) {
      final err = StateError('WASM cipher isolate error: $message');
      if (!readyCompleter.isCompleted) readyCompleter.completeError(err);
      instance?._failAllPending(err);
      instance?._closed = true;
    });

    exitPort.listen((_) {
      final err = StateError('WASM cipher isolate exited unexpectedly');
      if (!readyCompleter.isCompleted) readyCompleter.completeError(err);
      instance?._failAllPending(err);
      instance?._closed = true;
    });

    final workerPort = await readyCompleter.future;
    instance = _WasmCipherWorker._(
      isolate,
      receivePort,
      errorPort,
      exitPort,
      workerPort,
    );
    return instance;
  }

  static void _entryPoint(SendPort replyPort) {
    final commandPort = ReceivePort();
    final engine = WasmCipherEngine();
    replyPort.send(commandPort.sendPort);

    commandPort.listen((message) async {
      if (message == 'close') {
        await engine.disposeAsync();
        commandPort.close();
        return;
      }
      if (message is! List || message.length < 2) return;
      final id = message[0] as int;
      final op = message[1] as String;
      try {
        switch (op) {
          case 'open':
            final path = message[2] as String;
            final config = (message[3] as TransferableTypedData).materialize().asUint8List();
            final streamId = await engine.openStream(
              canonicalWasmPath: path,
              configBytes: config,
            );
            replyPort.send((id, true, streamId));
          case 'decrypt':
            final streamId = message[2] as int;
            final offset = message[3] as int;
            final chunk = (message[4] as TransferableTypedData).materialize().asUint8List();
            final out = engine.decryptChunkToTransferable(streamId, offset, chunk);
            replyPort.send((id, true, out));
          case 'closeStream':
            final streamId = message[2] as int;
            engine.closeStream(streamId);
            replyPort.send((id, true, null));
          case 'openSegment':
            final path = message[2] as String;
            final config = (message[3] as TransferableTypedData)
                .materialize()
                .asUint8List();
            final initSeg = (message[4] as TransferableTypedData)
                .materialize()
                .asUint8List();
            final res = await engine.openSegmentStream(
              canonicalWasmPath: path,
              configBytes: config,
              initSegmentBytes: initSeg,
            );
            final tableFlat = <int>[];
            for (final entry in res.table) {
              tableFlat
                ..add(entry.byteLength)
                ..add(entry.sampleCount);
            }
            replyPort.send((
              id,
              true,
              (
                res.streamId,
                TransferableTypedData.fromList([res.header]),
                tableFlat,
              ),
            ));
          case 'decryptSegment':
            final streamId = message[2] as int;
            final segIndex = message[3] as int;
            final segBytes = (message[4] as TransferableTypedData)
                .materialize()
                .asUint8List();
            final out = engine.decryptSegmentToTransferable(
              streamId,
              segIndex,
              segBytes,
            );
            replyPort.send((id, true, out));
          case 'closeSegment':
            final streamId = message[2] as int;
            engine.closeSegmentStream(streamId);
            replyPort.send((id, true, null));
          case 'close':
            await engine.disposeAsync();
            replyPort.send((id, true, null));
            commandPort.close();
          default:
            replyPort.send((id, false, 'Unknown WASM worker op: $op'));
        }
      } catch (e) {
        replyPort.send((id, false, e.toString()));
      }
    });
  }

  Future<int> openStream({
    required String canonicalWasmPath,
    required Uint8List configBytes,
  }) async {
    final res = await _send([
      'open',
      canonicalWasmPath,
      TransferableTypedData.fromList([configBytes]),
    ]);
    return res as int;
  }

  Future<Uint8List> decryptChunk({
    required int streamId,
    required int offset,
    required Uint8List chunk,
  }) async {
    final res = await _send([
      'decrypt',
      streamId,
      offset,
      TransferableTypedData.fromList([chunk]),
    ]);
    return (res as TransferableTypedData).materialize().asUint8List();
  }

  Future<void> closeStream(int streamId) async {
    if (_closed) return;
    await _send(['closeStream', streamId]);
  }

  Future<
    ({
      int streamId,
      Uint8List header,
      List<({int byteLength, int sampleCount})> table,
    })
  >
  openSegmentStream({
    required String canonicalWasmPath,
    required Uint8List configBytes,
    required Uint8List initSegmentBytes,
  }) async {
    final res = await _send([
      'openSegment',
      canonicalWasmPath,
      TransferableTypedData.fromList([configBytes]),
      TransferableTypedData.fromList([initSegmentBytes]),
    ]);
    final (streamId, headerData, tableFlat) =
        res as (int, TransferableTypedData, List<int>);
    final table = <({int byteLength, int sampleCount})>[];
    for (var i = 0; i + 1 < tableFlat.length; i += 2) {
      table.add((byteLength: tableFlat[i], sampleCount: tableFlat[i + 1]));
    }
    return (
      streamId: streamId,
      header: headerData.materialize().asUint8List(),
      table: table,
    );
  }

  Future<Uint8List> decryptSegment({
    required int streamId,
    required int segIndex,
    required Uint8List segmentBytes,
  }) async {
    final res = await _send([
      'decryptSegment',
      streamId,
      segIndex,
      TransferableTypedData.fromList([segmentBytes]),
    ]);
    return (res as TransferableTypedData).materialize().asUint8List();
  }

  Future<void> closeSegmentStream(int streamId) async {
    if (_closed) return;
    await _send(['closeSegment', streamId]);
  }

  Future<Object?> _send(List<Object?> args) {
    if (_closed) {
      return Future.error(StateError('WASM cipher worker is closed'));
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _workerPort.send([id, ...args]);
    return completer.future;
  }

  void _failAllPending(Object error) {
    if (_pending.isEmpty) return;
    final entries = _pending.values.toList();
    _pending.clear();
    for (final c in entries) {
      if (!c.isCompleted) c.completeError(error);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _failAllPending(StateError('WASM cipher worker closed'));
    final closeId = _nextId++;
    final closeCompleter = Completer<Object?>();
    _pending[closeId] = closeCompleter;
    try {
      _workerPort.send([closeId, 'close']);
      await closeCompleter.future.timeout(const Duration(seconds: 2));
    } catch (_) {
      _pending.remove(closeId);
    }
    _receivePort.close();
    _errorPort.close();
    _exitPort.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

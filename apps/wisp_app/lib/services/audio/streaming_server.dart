// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:collection' show Queue;
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:pointycastle/export.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/services/audio/wasm_cipher_runtime.dart';

/// Local loopback streaming proxy that feeds MediaKit while simultaneously
/// spooling audio chunks into the local cache.
///
/// This eliminates the "double-download" issue where playback streamed from
/// YouTube while Dio concurrently downloaded the exact same audio stream.
class AudioStreamingProxy {
  static final AudioStreamingProxy instance = AudioStreamingProxy._();
  AudioStreamingProxy._();

  HttpServer? _server;
  int _port = 0;
  Future<bool>? _ensureRunningFuture;
  final Map<String, Future<void>> _inFlightSpools = {};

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
    await disposeWasmWorkers();
    await disposeCipherWorkers();
    await _server?.close(force: true);
    _server = null;
    _port = 0;
    logger.i('[AudioStreamingProxy] Stopped');
  }

  /// Releases pooled stream/segment cipher worker state.
  Future<void> disposeCipherWorkers() async {
    await _SharedCipherWorkerPool.dispose();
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
          descriptor: descriptor,
          qualityInfo: qualityInfo,
        );
      } catch (e) {
        logger.w('[AudioStreamingProxy] Failed to parse segmented descriptor: $e');
      }
    }

    final spoolParam = request.url.queryParameters['spool'];
    final allowSpool = spoolParam != '0' && spoolParam != 'false';

    // Generic cipher streaming decryption (protocol-driven, provider agnostic)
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
      if (algorithm == 'aes-128-ctr' || algorithm == 'aes-ctr') {
        return await _handleAesCtrStream(
          request: request,
          trackId: trackId,
          videoId: videoId,
          trackTitle: trackTitle,
          artistName: artistName,
          targetUrl: targetUrl,
          headers: _decodeRequestHeaders(rawHeadersParam),
          cipherMap: cipherMap,
          allowSpool: allowSpool,
          qualityInfo: qualityInfo,
        );
      }
      if (algorithm == 'deezer-blowfish' ||
          algorithm == 'bf-cbc-stripe' ||
          algorithm == 'blowfish-cbc') {
        return await _handleDeezerBlowfishStream(
          request: request,
          trackId: trackId,
          videoId: videoId,
          trackTitle: trackTitle,
          artistName: artistName,
          targetUrl: targetUrl,
          headers: _decodeRequestHeaders(rawHeadersParam),
          cipherMap: cipherMap,
          allowSpool: allowSpool,
          qualityInfo: qualityInfo,
        );
      }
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

  /// Concurrently downloads, decrypts, and streams segmented audio seamlessly.
  Future<shelf.Response> _handleSegmentedStream({
    required shelf.Request request,
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
    required SegmentedAudioDescriptor descriptor,
    ActiveTrackQualityInfo? qualityInfo,
  }) async {
    try {
      final storage = AudioStorageService.instance;
      final cacheDir = storage.cacheDirectory;
      final container = descriptor.container;
      final cipherConfig = descriptor.cipher;
      final contentKey = cipherConfig != null && cipherConfig.keyHex.isNotEmpty
          ? JumoCryptoUtils.hexToBytes(cipherConfig.keyHex)
          : Uint8List(0);

      // Check if file was already fully assembled & cached locally
      final cachedPath = storage.getCachedPath(trackId) ??
          (videoId.isNotEmpty ? storage.getCachedPath(videoId) : null) ??
          (cacheDir != null
              ? '${cacheDir.path}/${storage.buildSafeCacheFileName(trackId, videoId, extension: container)}'
              : null);
      if (cachedPath != null) {
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          return await _serveLocalFile(
            file: cachedFile,
            request: request,
            contentType: container == 'flac' ? 'audio/flac' : 'audio/mp4',
          );
        }
      }

      final cancelToken = HttpCancelToken();

      // 1. Fetch initialization segment (Metadata & segment table)
      final initBytes = await AppHttpClient.instance.getBytes(
        descriptor.initSegmentUrl,
        cancelToken: cancelToken,
        timeout: const Duration(seconds: 30),
      );
      if (initBytes.isEmpty) {
        throw Exception('Failed to download audio initialization segment');
      }
      final initUuidHex = cipherConfig?.initUuidHex;
      final seg0Info = await _SharedCipherWorkerPool.parseSegment0(
        initBytes,
        initUuidHex: initUuidHex,
      );
      final numSegments = seg0Info.table.isNotEmpty ? seg0Info.table.length : descriptor.segmentCount;

      // Spooling setup to cache track as it plays
      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = normalizedTrackId;
      final shouldSpool = AudioCacheManager.instance.autoCacheEnabled &&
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
        final fileName = storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: container);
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
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onCancel: () async {
          isCancelled = true;
          if (!cancelToken.isCancelled) {
            cancelToken.cancel('Client disconnected');
          }
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
          await cleanupPartialFile();
        },
      );

      // Write header first
      final headerBytes = seg0Info.header;
      fileSink?.add(headerBytes);
      streamController.add(headerBytes);

      // Stream segments in background sequentially as they are downloaded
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

            final segUrl = descriptor.segmentUrlTemplate.replaceAll(r'$SEGMENT$', s.toString());
            final rawSegmentBytes = await AppHttpClient.instance.getBytes(
              segUrl,
              cancelToken: cancelToken,
              timeout: const Duration(seconds: 30),
            );
            if (isCancelled || streamController.isClosed) break;

            if (rawSegmentBytes.isEmpty) {
              throw Exception('Segment $s download failed');
            }

            final segmentUuidHex = cipherConfig?.segmentUuidHex;
            final audioBytes = contentKey.isNotEmpty
                ? await _SharedCipherWorkerPool.decryptSegmentAudio(
                    segmentBytes: rawSegmentBytes,
                    contentKey: contentKey,
                    segmentUuidHex: segmentUuidHex,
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

          if (!streamController.isClosed) {
            await streamController.close();
          }
          final localPartFile = partFile;
          final localSink = fileSink;
          if (localSink != null && !sinkClosed) {
            sinkClosed = true;
            await localSink.flush();
            await localSink.close();

            if (localPartFile != null && await localPartFile.exists() && await localPartFile.length() > 0) {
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
              logger.i('[AudioStreamingProxy] Segmented track assembled and cached: $trackTitle');
            }
          }
          releaseSpoolLock();
        } catch (e, st) {
          if (isCancelled || e is HttpCancelledException) {
            logger.d('[AudioStreamingProxy] Segmented stream cancelled: $trackTitle');
            await cleanupPartialFile();
            if (!streamController.isClosed) {
              await streamController.close();
            }
          } else {
            logger.e('[AudioStreamingProxy] Error assembling segmented stream: $e', error: e, stackTrace: st);
            if (!streamController.isClosed) {
              streamController.addError(e, st);
              await streamController.close();
            }
            await cleanupPartialFile();
          }
        }
      }());

      final headers = {
        'content-type': container == 'flac' ? 'audio/flac' : 'audio/mp4',
        'accept-ranges': 'none',
      };

      return shelf.Response.ok(
        streamController.stream,
        headers: headers,
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      logger.e('[AudioStreamingProxy] Segmented stream initialization error: $e', error: e, stackTrace: stack);
      return shelf.Response.internalServerError(body: 'Segmented stream error: $e');
    }
  }

  /// Concurrently downloads, decrypts AES-CTR chunks, and streams audio seamlessly.
  Future<shelf.Response> _handleAesCtrStream({
    required shelf.Request request,
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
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
      final keyHex = cipherMap['keyHex']?.toString().trim() ?? '';
      final ivHex = cipherMap['ivHex']?.toString().trim() ?? '';
      if (keyHex.isEmpty || ivHex.isEmpty) {
        return shelf.Response.badRequest(
          body: 'Missing AES-CTR keyHex or ivHex',
        );
      }
      final skipBytes = (cipherMap['skipBytes'] as num?)?.toInt() ?? 0;

      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = '$normalizedTrackId|$videoId';

      // 1. Check if cached file already exists locally
      final cachedPath = storage.getCachedPath(trackId) ??
          (videoId.isNotEmpty ? storage.getCachedPath(videoId) : null) ??
          (cacheDir != null
              ? '${cacheDir.path}/${storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: format)}'
              : null);

      if (cachedPath != null) {
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          logger.i('[AudioStreamingProxy] Serving cached decrypted audio: $trackTitle');
          return await _serveLocalFile(
            file: cachedFile,
            request: request,
            contentType: _contentTypeForFormat(format),
          );
        }
      }

      // 2. If a background download/spool is currently in flight for this track, wait for it
      if (_inFlightSpools.containsKey(spoolKey)) {
        try {
          logger.d('[AudioStreamingProxy] Awaiting in-flight spool for $trackTitle');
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

      final keyBytes = JumoCryptoUtils.hexToBytes(keyHex);
      final ivBytes = JumoCryptoUtils.hexToBytes(ivHex);

      final cancelToken = HttpCancelToken();
      final upstreamRequest = http.Request('GET', Uri.parse(targetUrl))
        ..headers.addAll(headers);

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
      if (statusCode < 200 || statusCode >= 300) {
        unawaited(response.stream.listen(null).cancel());
        return shelf.Response(
          statusCode,
          body: 'Upstream error: HTTP $statusCode',
        );
      }
      final upstreamStream = response.stream;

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

      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: format);
        finalFilePath = '${cacheDir.path}/$fileName';
        tempPartPath = '$finalFilePath.part';
        partFile = File(tempPartPath);
        fileSink = partFile.openWrite();
        spoolCompleter = Completer<void>();
        spoolCompleter.future.ignore();
        _inFlightSpools[spoolKey] = spoolCompleter.future;
      }

      _StreamCipherIsolate? cipherWorker;
      final upstreamIterator = StreamIterator<List<int>>(upstreamStream);
      Completer<void>? resumeCompleter;
      var finalizedOrAborted = false;
      var spoolReleased = false;
      var skipRemaining = skipBytes;

      void releaseSpoolLock() {
        if (spoolReleased) return;
        spoolReleased = true;
        _inFlightSpools.remove(spoolKey);
        if (spoolCompleter != null && !spoolCompleter.isCompleted) {
          spoolCompleter.complete();
        }
      }

      cleanupOnError = () async {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('AES-CTR stream initialization failed');
        }
        try {
          await upstreamIterator.cancel();
        } catch (_) {}
        await cipherWorker?.close();
        try {
          await fileSink?.close();
        } catch (_) {}
        final localPartFile = partFile;
        try {
          if (localPartFile != null && await localPartFile.exists()) {
            await localPartFile.delete();
          }
        } catch (_) {}
        releaseSpoolLock();
      };

      Future<void> abortAesStream() async {
        if (finalizedOrAborted) return;
        finalizedOrAborted = true;
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('Client disconnected');
        }
        final c = resumeCompleter;
        resumeCompleter = null;
        if (c != null && !c.isCompleted) c.complete();
        try {
          await upstreamIterator.cancel();
        } catch (_) {}
        await cipherWorker?.close();
        try {
          await fileSink?.close();
        } catch (_) {}
        final localPartFile = partFile;
        try {
          if (localPartFile != null && await localPartFile.exists()) {
            await localPartFile.delete();
          }
        } catch (_) {}
        releaseSpoolLock();
      }

      late final StreamController<List<int>> streamController;
      streamController = StreamController<List<int>>(
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onCancel: abortAesStream,
      );

      cipherWorker = await _StreamCipherIsolate.startAesCtr(
        keyBytes: keyBytes,
        ivBytes: ivBytes,
      );

      unawaited(() async {
        try {
          while (await upstreamIterator.moveNext()) {
            if (finalizedOrAborted || streamController.isClosed) break;
            while (streamController.isPaused &&
                !finalizedOrAborted &&
                !streamController.isClosed) {
              resumeCompleter ??= Completer<void>();
              await resumeCompleter!.future;
            }
            if (finalizedOrAborted || streamController.isClosed) break;

            final chunk = upstreamIterator.current;
            final chunkBytes =
                chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
            final decrypted = await cipherWorker!.processChunk(chunkBytes);
            if (finalizedOrAborted || streamController.isClosed) break;

            if (skipRemaining > 0) {
              if (decrypted.length <= skipRemaining) {
                skipRemaining -= decrypted.length;
                continue;
              } else {
                final valid = Uint8List.sublistView(decrypted, skipRemaining);
                skipRemaining = 0;
                try {
                  fileSink?.add(valid);
                } catch (_) {}
                streamController.add(valid);
              }
            } else {
              try {
                fileSink?.add(decrypted);
              } catch (_) {}
              streamController.add(decrypted);
            }
          }

          if (finalizedOrAborted) return;
          finalizedOrAborted = true;
          if (!streamController.isClosed) {
            await streamController.close();
          }
          final localSink = fileSink;
          final localPart = partFile;
          if (localSink != null && localPart != null) {
            try {
              await localSink.flush();
              await localSink.close();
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
                AudioCacheManager.instance.coordinator.setCompleted(trackId);
                logger.i('[AudioStreamingProxy] Decrypted track cached: $trackTitle');
              }
            } catch (e) {
              logger.w('[AudioStreamingProxy] Failed to finalize cached decrypted audio: $e');
              try {
                if (await localPart.exists()) await localPart.delete();
              } catch (_) {}
            } finally {
              releaseSpoolLock();
            }
          } else {
            releaseSpoolLock();
          }
        } catch (e, st) {
          final wasAborted = finalizedOrAborted;
          await abortAesStream();
          if (!wasAborted && !streamController.isClosed) {
            streamController.addError(e, st);
            await streamController.close();
          }
        } finally {
          await cipherWorker?.close();
        }
      }());

      // For live unseekable AES-CTR streaming, advertise 'accept-ranges': 'none' and omit
      // static 'content-length' so media players (MediaKit/mpv) treat the stream as chunked
      // sequential audio rather than attempting backwards seeks for container trailers.
      final responseHeaders = <String, String>{
        'content-type': _contentTypeForFormat(format),
        'accept-ranges': 'none',
      };

      return shelf.Response(
        statusCode,
        body: streamController.stream,
        headers: responseHeaders,
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      if (cleanupOnError != null) {
        await cleanupOnError();
      }
      logger.e('[AudioStreamingProxy] AES-CTR stream error: $e', error: e, stackTrace: stack);
      return shelf.Response.internalServerError(body: 'AES-CTR stream error: $e');
    }
  }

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

      // 2. Await in-flight spool if another request is already downloading this track.
      if (_inFlightSpools.containsKey(spoolKey)) {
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

      // Prime the first upstream response, strip any leading header (explicit
      // skipBytes or legacy unstripped Spotify 167-byte Ogg header), and
      // validate magic bytes BEFORE sending HTTP 200 or creating a cache .part file.
      // NOTE: decryptedOffset remains strictly aligned to the raw upstream cipher
      // byte stream so subsequent chunks stay aligned with alignMod/alignRem.
      var activeResponse = await openNextUpstream(0);
      initialStatusCode = activeResponse.statusCode;
      var activeIterator = StreamIterator<List<int>>(activeResponse.stream);
      var primedEof = false;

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

      if (minPrimedBytes > 0) {
        final primed = BytesBuilder(copy: false);
        while (primed.length < minPrimedBytes && !primedEof) {
          if (await activeIterator.moveNext()) {
            final chunk = activeIterator.current;
            if (chunk.isNotEmpty) {
              upstreamOffset += chunk.length;
              waiting.add(chunk);
              final decrypted = await decryptReady(ended: false);
              if (decrypted != null && decrypted.isNotEmpty) {
                primed.add(decrypted);
              }
            }
          } else {
            primedEof = true;
            final tail = await decryptReady(ended: true);
            if (tail != null && tail.isNotEmpty) {
              primed.add(tail);
            }
          }
        }
        final rawPrimed = primed.takeBytes();
        final int effectiveSkip;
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
        firstOutputChunk = effectiveSkip >= rawPrimed.length
            ? Uint8List(0)
            : Uint8List.fromList(Uint8List.sublistView(rawPrimed, effectiveSkip));
        if (validateAudioMagic &&
            (firstOutputChunk.isEmpty || !_hasValidAudioMagic(firstOutputChunk))) {
          logger.e(
            '[AudioStreamingProxy] Decrypted WASM stream failed audio magic check for '
            '$trackTitle (format=$format, skipBytes=$skipBytes, effectiveSkip=$effectiveSkip, '
            'primedLen=${rawPrimed.length})',
          );
          await activeIterator.cancel();
          await abortWasmStream();
          return shelf.Response.internalServerError(
            body: 'Decrypted stream failed audio magic check',
          );
        }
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
          initialStatusCode == 206 ? 200 : initialStatusCode,
          body: streamController.stream,
          headers: <String, String>{
            'content-type': _contentTypeForFormat(format),
            'accept-ranges': 'none',
          },
          context: const {'shelf.io.buffer_output': false},
        );
      }

      // Non-spooled fallback: preserve backpressured streaming path.
      Completer<void>? resumeCompleter;
      late final StreamController<List<int>> streamController;
      streamController = StreamController<List<int>>(
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onCancel: () async {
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
        initialStatusCode == 206 ? 200 : initialStatusCode,
        body: streamController.stream,
        headers: <String, String>{
          'content-type': _contentTypeForFormat(format),
          'accept-ranges': 'none',
        },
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

  /// Downloads, decrypts Deezer `BF_CBC_STRIPE` chunks, and streams audio.
  Future<shelf.Response> _handleDeezerBlowfishStream({
    required shelf.Request request,
    required String trackId,
    required String videoId,
    required String trackTitle,
    required String artistName,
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
      final format = cipherMap['format']?.toString() ?? 'mp3';
      final keyHex = cipherMap['keyHex']?.toString().trim() ?? '';
      final ivHex = cipherMap['ivHex']?.toString().trim() ?? '0001020304050607';
      final stripeSize = (cipherMap['stripeSize'] as num?)?.toInt() ?? 2048;
      final stripeInterval = (cipherMap['stripeInterval'] as num?)?.toInt() ?? 3;

      if (keyHex.isEmpty) {
        return shelf.Response.badRequest(body: 'Missing Deezer Blowfish keyHex');
      }

      final keyBytes = JumoCryptoUtils.hexToBytes(keyHex);
      final ivBytes = JumoCryptoUtils.hexToBytes(ivHex);
      if (keyBytes.length != 16 || ivBytes.length != 8) {
        return shelf.Response.badRequest(
          body: 'Invalid Deezer Blowfish key or IV length',
        );
      }

      final contentType = _contentTypeForFormat(format);
      final normalizedTrackId = storage.normalizeTrackId(trackId);
      final spoolKey = '$normalizedTrackId|$videoId';

      final cachedPath = storage.getCachedPath(trackId) ??
          (videoId.isNotEmpty ? storage.getCachedPath(videoId) : null) ??
          (cacheDir != null
              ? '${cacheDir.path}/${storage.buildSafeCacheFileName(normalizedTrackId, videoId, extension: format)}'
              : null);

      if (cachedPath != null) {
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          logger.i('[AudioStreamingProxy] Serving cached Deezer audio: $trackTitle');
          return await _serveLocalFile(
            file: cachedFile,
            request: request,
            contentType: contentType,
          );
        }
      }

      if (_inFlightSpools.containsKey(spoolKey)) {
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

      final cancelToken = HttpCancelToken();
      final upstreamRequest = http.Request('GET', Uri.parse(targetUrl))
        ..headers.addAll(headers);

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
      if (statusCode < 200 || statusCode >= 300) {
        unawaited(response.stream.listen(null).cancel());
        return shelf.Response(statusCode, body: 'Upstream error: HTTP $statusCode');
      }

      final upstreamStream = response.stream;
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

      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(
          normalizedTrackId,
          videoId,
          extension: format,
        );
        finalFilePath = '${cacheDir.path}/$fileName';
        tempPartPath = '$finalFilePath.part';
        partFile = File(tempPartPath);
        fileSink = partFile.openWrite();
        spoolCompleter = Completer<void>();
        spoolCompleter.future.ignore();
        _inFlightSpools[spoolKey] = spoolCompleter.future;
      }

      _StreamCipherIsolate? cipherWorker;
      final upstreamIterator = StreamIterator<List<int>>(upstreamStream);
      Completer<void>? resumeCompleter;
      var finalizedOrAborted = false;
      var spoolReleased = false;

      void releaseSpoolLock() {
        if (spoolReleased) return;
        spoolReleased = true;
        _inFlightSpools.remove(spoolKey);
        if (spoolCompleter != null && !spoolCompleter.isCompleted) {
          spoolCompleter.complete();
        }
      }

      cleanupOnError = () async {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('Deezer Blowfish stream initialization failed');
        }
        try {
          await upstreamIterator.cancel();
        } catch (_) {}
        await cipherWorker?.close();
        try {
          await fileSink?.close();
        } catch (_) {}
        final localPartFile = partFile;
        try {
          if (localPartFile != null && await localPartFile.exists()) {
            await localPartFile.delete();
          }
        } catch (_) {}
        releaseSpoolLock();
      };

      Future<void> abortStream() async {
        if (finalizedOrAborted) return;
        finalizedOrAborted = true;
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('Client disconnected');
        }
        final c = resumeCompleter;
        resumeCompleter = null;
        if (c != null && !c.isCompleted) c.complete();
        try {
          await upstreamIterator.cancel();
        } catch (_) {}
        await cipherWorker?.close();
        try {
          await fileSink?.close();
        } catch (_) {}
        final localPartFile = partFile;
        try {
          if (localPartFile != null && await localPartFile.exists()) {
            await localPartFile.delete();
          }
        } catch (_) {}
        releaseSpoolLock();
      }

      late final StreamController<List<int>> streamController;
      streamController = StreamController<List<int>>(
        onPause: () {
          resumeCompleter ??= Completer<void>();
        },
        onResume: () {
          final c = resumeCompleter;
          resumeCompleter = null;
          if (c != null && !c.isCompleted) c.complete();
        },
        onCancel: abortStream,
      );

      cipherWorker = await _StreamCipherIsolate.startDeezerBlowfish(
        keyBytes: keyBytes,
        ivBytes: ivBytes,
        stripeSize: stripeSize,
        stripeInterval: stripeInterval,
      );

      unawaited(() async {
        try {
          while (await upstreamIterator.moveNext()) {
            if (finalizedOrAborted || streamController.isClosed) break;
            while (streamController.isPaused &&
                !finalizedOrAborted &&
                !streamController.isClosed) {
              resumeCompleter ??= Completer<void>();
              await resumeCompleter!.future;
            }
            if (finalizedOrAborted || streamController.isClosed) break;

            final chunk = upstreamIterator.current;
            final chunkBytes =
                chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
            final out = await cipherWorker!.processChunk(chunkBytes);
            if (finalizedOrAborted || streamController.isClosed) break;
            if (out.isEmpty) continue;
            try {
              fileSink?.add(out);
            } catch (_) {}
            streamController.add(out);
          }

          if (finalizedOrAborted) return;
          final trailing = await cipherWorker!.flush();
          if (finalizedOrAborted) return;
          finalizedOrAborted = true;
          if (trailing.isNotEmpty && !streamController.isClosed) {
            try {
              fileSink?.add(trailing);
            } catch (_) {}
            streamController.add(trailing);
          }
          if (!streamController.isClosed) {
            await streamController.close();
          }
          final localSink = fileSink;
          final localPart = partFile;
          if (localSink != null && localPart != null) {
            try {
              await localSink.flush();
              await localSink.close();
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
                AudioCacheManager.instance.coordinator.setCompleted(trackId);
                logger.i('[AudioStreamingProxy] Decrypted Deezer track cached: $trackTitle');
              }
            } catch (e) {
              logger.w('[AudioStreamingProxy] Failed to finalize cached Deezer audio: $e');
              try {
                if (await localPart.exists()) await localPart.delete();
              } catch (_) {}
            } finally {
              releaseSpoolLock();
            }
          } else {
            releaseSpoolLock();
          }
        } catch (e, st) {
          final wasAborted = finalizedOrAborted;
          await abortStream();
          if (!wasAborted && !streamController.isClosed) {
            streamController.addError(e, st);
            await streamController.close();
          }
        } finally {
          await cipherWorker?.close();
        }
      }());

      final responseHeaders = <String, String>{
        'content-type': contentType,
        'accept-ranges': 'none',
      };

      return shelf.Response(
        statusCode,
        body: streamController.stream,
        headers: responseHeaders,
        context: const {'shelf.io.buffer_output': false},
      );
    } catch (e, stack) {
      if (cleanupOnError != null) {
        await cleanupOnError();
      }
      logger.e(
        '[AudioStreamingProxy] Deezer Blowfish stream error: $e',
        error: e,
        stackTrace: stack,
      );
      return shelf.Response.internalServerError(
        body: 'Deezer Blowfish stream error: $e',
      );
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

/// Stateful stripe decryptor for Deezer `BF_CBC_STRIPE` audio streams.
///
/// Every [stripeInterval]-th complete [stripeSize]-byte stripe (index 0, 3, 6, ...)
/// is encrypted with Blowfish-CBC using [keyBytes] and a reset [ivBytes].
/// Trailing partial bytes (< [stripeSize]) are always unencrypted.
@visibleForTesting
class DeezerBlowfishStripeDecryptor {
  DeezerBlowfishStripeDecryptor({
    required Uint8List keyBytes,
    required Uint8List ivBytes,
    this.stripeSize = 2048,
    this.stripeInterval = 3,
  }) : _params = ParametersWithIV<KeyParameter>(
         KeyParameter(keyBytes),
         ivBytes,
       ),
       _stripeBuf = Uint8List(stripeSize);

  final int stripeSize;
  final int stripeInterval;
  final ParametersWithIV<KeyParameter> _params;
  final CBCBlockCipher _cbc = CBCBlockCipher(BlowfishEngine());
  final Uint8List _stripeBuf;
  int _stripeFill = 0;
  int _stripeIndex = 0;

  Uint8List processChunk(Uint8List chunk) {
    if (chunk.isEmpty) return Uint8List(0);
    final total = _stripeFill + chunk.length;
    final fullStripes = total ~/ stripeSize;
    if (fullStripes == 0) {
      _stripeBuf.setRange(_stripeFill, total, chunk);
      _stripeFill = total;
      return Uint8List(0);
    }

    final out = Uint8List(fullStripes * stripeSize);
    var offset = 0;
    var outOffset = 0;

    while (offset < chunk.length) {
      final needed = stripeSize - _stripeFill;
      final remaining = chunk.length - offset;
      final toCopy = remaining < needed ? remaining : needed;

      _stripeBuf.setRange(_stripeFill, _stripeFill + toCopy, chunk, offset);
      _stripeFill += toCopy;
      offset += toCopy;

      if (_stripeFill == stripeSize) {
        if (_stripeIndex % stripeInterval == 0) {
          _cbc.init(false, _params);
          for (var blockOff = 0; blockOff + 8 <= stripeSize; blockOff += 8) {
            _cbc.processBlock(_stripeBuf, blockOff, out, outOffset + blockOff);
          }
        } else {
          out.setRange(outOffset, outOffset + stripeSize, _stripeBuf);
        }
        outOffset += stripeSize;
        _stripeFill = 0;
        _stripeIndex++;
      }
    }

    return out;
  }

  Uint8List flush() {
    if (_stripeFill == 0) return Uint8List(0);
    final trailing = Uint8List.fromList(_stripeBuf.sublist(0, _stripeFill));
    _stripeFill = 0;
    return trailing;
  }
}

void _sharedCipherWorkerMain(SendPort mainPort) {
  final workerPort = ReceivePort();
  mainPort.send(workerPort.sendPort);

  final aesSessions = <int, CTRStreamCipher>{};
  final blowfishSessions = <int, DeezerBlowfishStripeDecryptor>{};

  workerPort.listen((message) {
    if (message == 'close') {
      aesSessions.clear();
      blowfishSessions.clear();
      workerPort.close();
      return;
    }
    final args = message as List<Object?>;
    final reqId = args[0] as int;
    final op = args[1] as String;
    try {
      switch (op) {
        case 'openAesCtr':
          final sessionId = args[2] as int;
          final keyBytes =
              (args[3] as TransferableTypedData).materialize().asUint8List();
          final ivBytes =
              (args[4] as TransferableTypedData).materialize().asUint8List();
          aesSessions[sessionId] = CTRStreamCipher(AESEngine())
            ..init(
              false,
              ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), ivBytes),
            );
          mainPort.send((reqId, true, null));
        case 'openDeezerBlowfish':
          final sessionId = args[2] as int;
          final keyBytes =
              (args[3] as TransferableTypedData).materialize().asUint8List();
          final ivBytes =
              (args[4] as TransferableTypedData).materialize().asUint8List();
          final stripeSize = args[5] as int;
          final stripeInterval = args[6] as int;
          blowfishSessions[sessionId] = DeezerBlowfishStripeDecryptor(
            keyBytes: keyBytes,
            ivBytes: ivBytes,
            stripeSize: stripeSize,
            stripeInterval: stripeInterval,
          );
          mainPort.send((reqId, true, null));
        case 'process':
          final sessionId = args[2] as int;
          final chunk =
              (args[3] as TransferableTypedData).materialize().asUint8List();
          final aes = aesSessions[sessionId];
          final bf = blowfishSessions[sessionId];
          if (aes == null && bf == null) {
            throw StateError('Unknown cipher session $sessionId');
          }
          final out = aes != null ? aes.process(chunk) : bf!.processChunk(chunk);
          mainPort.send((reqId, true, TransferableTypedData.fromList([out])));
        case 'flush':
          final sessionId = args[2] as int;
          final out = blowfishSessions[sessionId]?.flush() ?? Uint8List(0);
          mainPort.send((reqId, true, TransferableTypedData.fromList([out])));
        case 'closeSession':
          final sessionId = args[2] as int;
          aesSessions.remove(sessionId);
          blowfishSessions.remove(sessionId);
          mainPort.send((reqId, true, null));
        case 'parseSegment0':
          final seg0Bytes =
              (args[2] as TransferableTypedData).materialize().asUint8List();
          final initUuidHex = args[3] as String?;
          final info = JumoCryptoUtils.parseSegment0(
            seg0Bytes,
            initUuidHex: initUuidHex,
          );
          final tableFlat = <int>[];
          for (final entry in info.table) {
            tableFlat
              ..add(entry.byteLength)
              ..add(entry.sampleCount);
          }
          mainPort.send((
            reqId,
            true,
            (
              info.kind,
              TransferableTypedData.fromList([info.header]),
              tableFlat,
            ),
          ));
        case 'decryptSegmentAudio':
          final segmentBytes =
              (args[2] as TransferableTypedData).materialize().asUint8List();
          final contentKey =
              (args[3] as TransferableTypedData).materialize().asUint8List();
          final segmentUuidHex = args[4] as String?;
          final out = JumoCryptoUtils.decryptSegmentAudio(
            segmentBytes: segmentBytes,
            contentKey: contentKey,
            segmentUuidHex: segmentUuidHex,
          );
          mainPort.send((reqId, true, TransferableTypedData.fromList([out])));
        default:
          mainPort.send((reqId, false, 'Unknown shared cipher op: $op'));
      }
    } catch (e) {
      mainPort.send((reqId, false, e.toString()));
    }
  });
}

class _SharedCipherWorker {
  _SharedCipherWorker._(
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
  int _nextReqId = 0;
  int _nextSessionId = 1;
  bool _closed = false;

  bool get isClosed => _closed;

  static Future<_SharedCipherWorker> start() async {
    final receivePort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final ready = Completer<SendPort>();

    final isolate = await Isolate.spawn(
      _sharedCipherWorkerMain,
      receivePort.sendPort,
      onError: errorPort.sendPort,
      onExit: exitPort.sendPort,
      debugName: 'wisp-shared-cipher-worker',
    );

    _SharedCipherWorker? instance;
    receivePort.listen((message) {
      if (message is SendPort) {
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is (int, bool, Object?)) {
        final (reqId, ok, payload) = message;
        final c = instance?._pending.remove(reqId);
        if (c == null || c.isCompleted) return;
        if (ok) {
          c.complete(payload);
        } else {
          c.completeError(
            StateError('Stream cipher worker failed: $payload'),
          );
        }
      }
    });

    errorPort.listen((message) {
      final err = StateError('Stream cipher isolate error: $message');
      if (!ready.isCompleted) ready.completeError(err);
      instance?._failAllPending(err);
      instance?._closed = true;
    });

    exitPort.listen((_) {
      final err = StateError('Stream cipher isolate exited unexpectedly');
      if (!ready.isCompleted) ready.completeError(err);
      instance?._failAllPending(err);
      instance?._closed = true;
    });

    final workerPort = await ready.future;
    instance = _SharedCipherWorker._(
      isolate,
      receivePort,
      errorPort,
      exitPort,
      workerPort,
    );
    return instance;
  }

  int allocateSessionId() => _nextSessionId++;

  Future<Object?> send(String op, List<Object?> args) {
    if (_closed) {
      return Future.error(StateError('Stream cipher worker is closed'));
    }
    final reqId = _nextReqId++;
    final completer = Completer<Object?>();
    _pending[reqId] = completer;
    _workerPort.send([reqId, op, ...args]);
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
    _failAllPending(StateError('Stream cipher worker closed'));
    try {
      _workerPort.send('close');
    } catch (_) {}
    _receivePort.close();
    _errorPort.close();
    _exitPort.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

class _SharedCipherWorkerPool {
  static const Duration _idleTimeout = Duration(seconds: 90);

  static _SharedCipherWorker? _worker;
  static Future<_SharedCipherWorker>? _starting;
  static int _activeSessions = 0;
  static int _pendingOps = 0;
  static Timer? _idleTimer;

  static void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  static void _scheduleIdleTeardownIfIdle() {
    if (_activeSessions > 0 || _pendingOps > 0) return;
    if (_worker == null || _worker!.isClosed) return;
    _cancelIdleTimer();
    _idleTimer = Timer(_idleTimeout, () {
      _idleTimer = null;
      if (_activeSessions == 0 && _pendingOps == 0) {
        unawaited(dispose());
      }
    });
  }

  static Future<_SharedCipherWorker> ensureWorker() async {
    _cancelIdleTimer();
    final existing = _worker;
    if (existing != null && !existing.isClosed) return existing;
    final pending = _starting;
    if (pending != null) return pending;
    final future = _SharedCipherWorker.start();
    _starting = future;
    try {
      final started = await future;
      _worker = started;
      return started;
    } finally {
      if (identical(_starting, future)) {
        _starting = null;
      }
    }
  }

  static void onSessionOpened() {
    _cancelIdleTimer();
    _activeSessions++;
  }

  static void onSessionClosed() {
    if (_activeSessions > 0) _activeSessions--;
    _scheduleIdleTeardownIfIdle();
  }

  static Future<QobuzSegment0Info> parseSegment0(
    Uint8List seg0Bytes, {
    String? initUuidHex,
  }) async {
    _cancelIdleTimer();
    _pendingOps++;
    try {
      final worker = await ensureWorker();
      final res = await worker.send('parseSegment0', [
        TransferableTypedData.fromList([seg0Bytes]),
        initUuidHex,
      ]);
      final (kind, headerData, tableFlat) =
          res as (String, TransferableTypedData, List<int>);
      final table = <QobuzSegmentTableEntry>[];
      for (var i = 0; i + 1 < tableFlat.length; i += 2) {
        table.add(
          QobuzSegmentTableEntry(
            byteLength: tableFlat[i],
            sampleCount: tableFlat[i + 1],
          ),
        );
      }
      return QobuzSegment0Info(
        kind: kind,
        header: headerData.materialize().asUint8List(),
        table: table,
      );
    } finally {
      if (_pendingOps > 0) _pendingOps--;
      _scheduleIdleTeardownIfIdle();
    }
  }

  static Future<Uint8List> decryptSegmentAudio({
    required Uint8List segmentBytes,
    required Uint8List contentKey,
    String? segmentUuidHex,
  }) async {
    _cancelIdleTimer();
    _pendingOps++;
    try {
      final worker = await ensureWorker();
      final res = await worker.send('decryptSegmentAudio', [
        TransferableTypedData.fromList([segmentBytes]),
        TransferableTypedData.fromList([contentKey]),
        segmentUuidHex,
      ]);
      return (res as TransferableTypedData).materialize().asUint8List();
    } finally {
      if (_pendingOps > 0) _pendingOps--;
      _scheduleIdleTeardownIfIdle();
    }
  }

  static Future<void> dispose() async {
    _cancelIdleTimer();
    _activeSessions = 0;
    _pendingOps = 0;
    final w = _worker;
    _worker = null;
    await w?.close();
  }
}

/// Session handle backed by the pooled [_SharedCipherWorkerPool] isolate so
/// AES-CTR and Blowfish tracks reuse one warm worker instead of spawning per track.
class _StreamCipherIsolate {
  _StreamCipherIsolate._(this._worker, this._sessionId);

  final _SharedCipherWorker _worker;
  final int _sessionId;
  bool _closed = false;

  static Future<_StreamCipherIsolate> startAesCtr({
    required Uint8List keyBytes,
    required Uint8List ivBytes,
  }) async {
    _SharedCipherWorkerPool.onSessionOpened();
    try {
      final worker = await _SharedCipherWorkerPool.ensureWorker();
      final sessionId = worker.allocateSessionId();
      await worker.send('openAesCtr', [
        sessionId,
        TransferableTypedData.fromList([keyBytes]),
        TransferableTypedData.fromList([ivBytes]),
      ]);
      return _StreamCipherIsolate._(worker, sessionId);
    } catch (_) {
      _SharedCipherWorkerPool.onSessionClosed();
      rethrow;
    }
  }

  static Future<_StreamCipherIsolate> startDeezerBlowfish({
    required Uint8List keyBytes,
    required Uint8List ivBytes,
    required int stripeSize,
    required int stripeInterval,
  }) async {
    _SharedCipherWorkerPool.onSessionOpened();
    try {
      final worker = await _SharedCipherWorkerPool.ensureWorker();
      final sessionId = worker.allocateSessionId();
      await worker.send('openDeezerBlowfish', [
        sessionId,
        TransferableTypedData.fromList([keyBytes]),
        TransferableTypedData.fromList([ivBytes]),
        stripeSize,
        stripeInterval,
      ]);
      return _StreamCipherIsolate._(worker, sessionId);
    } catch (_) {
      _SharedCipherWorkerPool.onSessionClosed();
      rethrow;
    }
  }

  Future<Uint8List> processChunk(Uint8List chunk) async {
    if (_closed) {
      throw StateError('Stream cipher session is closed');
    }
    final res = await _worker.send('process', [
      _sessionId,
      TransferableTypedData.fromList([chunk]),
    ]);
    return (res as TransferableTypedData).materialize().asUint8List();
  }

  Future<Uint8List> flush() async {
    if (_closed) {
      throw StateError('Stream cipher session is closed');
    }
    final res = await _worker.send('flush', [_sessionId]);
    return (res as TransferableTypedData).materialize().asUint8List();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      if (!_worker.isClosed) {
        await _worker.send('closeSession', [_sessionId]);
      }
    } catch (_) {
    } finally {
      _SharedCipherWorkerPool.onSessionClosed();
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

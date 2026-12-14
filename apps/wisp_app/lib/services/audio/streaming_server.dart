// Copyright © 2026 wizeshi

import 'dart:async';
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
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';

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

  /// Stop the proxy server.
  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _port = 0;
    logger.i('[AudioStreamingProxy] Stopped');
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
      final shouldSpool = allowSpool &&
          isStartOfStream &&
          AudioCacheManager.instance.autoCacheEnabled &&
          !storage.isStorageFull &&
          !storage.isTrackCached(trackId) &&
          !AudioCacheManager.instance.isDownloading(trackId);

      final cacheDir = storage.cacheDirectory;
      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(trackId, videoId);
        final finalFilePath = '${cacheDir.path}/$fileName';
        final tempPartPath = '$finalFilePath.part';
        final partFile = File(tempPartPath);
        final sink = partFile.openWrite();

        StreamSubscription<List<int>>? upstreamSub;
        var finalizedOrAborted = false;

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
      final seg0Info = await Isolate.run(
        () => JumoCryptoUtils.parseSegment0(
          initBytes,
          initUuidHex: initUuidHex,
        ),
      );
      final numSegments = seg0Info.table.isNotEmpty ? seg0Info.table.length : descriptor.segmentCount;

      // Spooling setup to cache track as it plays
      final shouldSpool = AudioCacheManager.instance.autoCacheEnabled &&
          !storage.isStorageFull &&
          !storage.isTrackCached(trackId);

      String? tempPartPath;
      String? finalFilePath;
      IOSink? fileSink;
      File? partFile;

      if (shouldSpool && cacheDir != null) {
        final fileName = storage.buildSafeCacheFileName(trackId, videoId, extension: container);
        finalFilePath = '${cacheDir.path}/$fileName';
        tempPartPath = '$finalFilePath.part';
        partFile = File(tempPartPath);
        fileSink = partFile.openWrite();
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
                ? await Isolate.run(
                    () => JumoCryptoUtils.decryptSegmentAudio(
                      segmentBytes: rawSegmentBytes,
                      contentKey: contentKey,
                      segmentUuidHex: segmentUuidHex,
                    ),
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
    final outBuilder = BytesBuilder(copy: false);
    var offset = 0;

    while (offset < chunk.length) {
      final needed = stripeSize - _stripeFill;
      final remaining = chunk.length - offset;
      final toCopy = remaining < needed ? remaining : needed;

      _stripeBuf.setRange(_stripeFill, _stripeFill + toCopy, chunk, offset);
      _stripeFill += toCopy;
      offset += toCopy;

      if (_stripeFill == stripeSize) {
        final stripeOut = Uint8List(stripeSize);
        if (_stripeIndex % stripeInterval == 0) {
          _cbc.init(false, _params);
          for (var blockOff = 0; blockOff + 8 <= stripeSize; blockOff += 8) {
            _cbc.processBlock(_stripeBuf, blockOff, stripeOut, blockOff);
          }
        } else {
          stripeOut.setRange(0, stripeSize, _stripeBuf);
        }
        outBuilder.add(stripeOut);
        _stripeFill = 0;
        _stripeIndex++;
      }
    }

    return outBuilder.takeBytes();
  }

  Uint8List flush() {
    if (_stripeFill == 0) return Uint8List(0);
    final trailing = Uint8List.fromList(_stripeBuf.sublist(0, _stripeFill));
    _stripeFill = 0;
    return trailing;
  }
}

/// Backwards compatibility alias
final streamingServer = AudioStreamingProxy.instance;

void _streamCipherWorkerMain((SendPort mainPort, Map<String, Object?> config) args) {
  final (mainPort, config) = args;
  final workerPort = ReceivePort();
  mainPort.send(workerPort.sendPort);

  final kind = config['kind'] as String;
  final keyBytes = (config['keyBytes'] as TransferableTypedData).materialize().asUint8List();
  final ivBytes = (config['ivBytes'] as TransferableTypedData).materialize().asUint8List();

  CTRStreamCipher? aesCtr;
  DeezerBlowfishStripeDecryptor? blowfish;
  if (kind == 'aesCtr') {
    aesCtr = CTRStreamCipher(AESEngine())
      ..init(false, ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), ivBytes));
  } else {
    blowfish = DeezerBlowfishStripeDecryptor(
      keyBytes: keyBytes,
      ivBytes: ivBytes,
      stripeSize: config['stripeSize'] as int,
      stripeInterval: config['stripeInterval'] as int,
    );
  }

  workerPort.listen((message) {
    if (message == 'close') {
      workerPort.close();
      return;
    }
    final (reqId, payload) = message as (int, Object?);
    try {
      final Uint8List out;
      if (payload == 'flush') {
        out = blowfish?.flush() ?? Uint8List(0);
      } else {
        final chunk = (payload as TransferableTypedData).materialize().asUint8List();
        out = aesCtr != null ? aesCtr.process(chunk) : blowfish!.processChunk(chunk);
      }
      mainPort.send((reqId, TransferableTypedData.fromList([out]), null));
    } catch (e) {
      mainPort.send((reqId, null, e.toString()));
    }
  });
}

/// Long-lived worker isolate that offloads per-chunk stream decryption off the main UI isolate.
class _StreamCipherIsolate {
  _StreamCipherIsolate._(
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
  final Map<int, Completer<Uint8List>> _pending = {};
  int _nextId = 0;
  bool _closed = false;

  static Future<_StreamCipherIsolate> startAesCtr({
    required Uint8List keyBytes,
    required Uint8List ivBytes,
  }) {
    return _start({
      'kind': 'aesCtr',
      'keyBytes': TransferableTypedData.fromList([keyBytes]),
      'ivBytes': TransferableTypedData.fromList([ivBytes]),
    });
  }

  static Future<_StreamCipherIsolate> startDeezerBlowfish({
    required Uint8List keyBytes,
    required Uint8List ivBytes,
    required int stripeSize,
    required int stripeInterval,
  }) {
    return _start({
      'kind': 'deezerBlowfish',
      'keyBytes': TransferableTypedData.fromList([keyBytes]),
      'ivBytes': TransferableTypedData.fromList([ivBytes]),
      'stripeSize': stripeSize,
      'stripeInterval': stripeInterval,
    });
  }

  static Future<_StreamCipherIsolate> _start(Map<String, Object?> config) async {
    final receivePort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final workerPortCompleter = Completer<SendPort>();

    final isolate = await Isolate.spawn(
      _streamCipherWorkerMain,
      (receivePort.sendPort, config),
      onError: errorPort.sendPort,
      onExit: exitPort.sendPort,
    );

    _StreamCipherIsolate? instance;
    receivePort.listen((message) {
      if (!workerPortCompleter.isCompleted && message is SendPort) {
        workerPortCompleter.complete(message);
        return;
      }
      if (instance != null && message is (int, Object?, Object?)) {
        final (reqId, data, error) = message;
        final pending = instance._pending.remove(reqId);
        if (pending == null || pending.isCompleted) return;
        if (error != null) {
          pending.completeError(StateError('Stream cipher worker failed: $error'));
        } else {
          final bytes = (data as TransferableTypedData).materialize().asUint8List();
          pending.complete(bytes);
        }
      }
    });

    errorPort.listen((message) {
      final err = StateError('Stream cipher isolate error: $message');
      if (!workerPortCompleter.isCompleted) {
        workerPortCompleter.completeError(err);
      }
      instance?._failAllPending(err);
    });

    exitPort.listen((_) {
      final err = StateError('Stream cipher isolate exited unexpectedly');
      if (!workerPortCompleter.isCompleted) {
        workerPortCompleter.completeError(err);
      }
      instance?._failAllPending(err);
    });

    final workerPort = await workerPortCompleter.future;
    instance = _StreamCipherIsolate._(
      isolate,
      receivePort,
      errorPort,
      exitPort,
      workerPort,
    );
    return instance;
  }

  Future<Uint8List> processChunk(Uint8List chunk) {
    if (_closed) {
      return Future.error(StateError('Stream cipher worker is closed'));
    }
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    _workerPort.send((id, TransferableTypedData.fromList([chunk])));
    return completer.future;
  }

  Future<Uint8List> flush() {
    if (_closed) {
      return Future.error(StateError('Stream cipher worker is closed'));
    }
    final id = _nextId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    _workerPort.send((id, 'flush'));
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

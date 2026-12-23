// Copyright © 2026 wizeshi

/// YouTube audio streaming cartridge
library;

import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:newpipeextractor_dart/newpipeextractor_dart.dart';
import 'package:wisp_newpipe_manager/services/android_extractor_delegate.dart';
import 'package:wisp_newpipe_manager/wisp_newpipe_manager.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:wisp_ytdlp_manager/wisp_ytdlp_manager.dart';
import 'package:wisp_innertubex_manager/wisp_innertubex_manager.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

enum YouTubeEngine {
  // ignore: constant_identifier_names
  YT_DLP,
  // ignore: constant_identifier_names
  NewPipeExtractor,
  // ignore: constant_identifier_names
  YouTubeKit,
  // ignore: constant_identifier_names
  YoutubeExplode,
  // ignore: constant_identifier_names
  InnerTubeX,
}

class YouTubeException implements Exception {
  final String message;
  final dynamic originalError;

  YouTubeException(this.message, [this.originalError]);

  @override
  String toString() => 'YouTubeException: $message';
}

class VideoUnavailableException extends YouTubeException {
  VideoUnavailableException(super.message, [super.originalError]);
}

class NetworkException extends YouTubeException {
  NetworkException(super.message, [super.originalError]);
}

class SearchFailedException extends YouTubeException {
  SearchFailedException(super.message, [super.originalError]);
}

class YouTubeResult {
  final String videoId;
  final String title;
  final String channelName;
  final Duration duration;
  final String thumbnailUrl;
  final double score;

  YouTubeResult({
    required this.videoId,
    required this.title,
    required this.channelName,
    required this.duration,
    required this.thumbnailUrl,
    this.score = 0,
  });
}

class YouTubeStreamResult {
  final String url;
  final String format;
  final int bitrate;
  final Map<String, String>? headers;
  final DateTime? expiresAt;
  final bool isSabr;
  final bool isProgressive;

  const YouTubeStreamResult({
    required this.url,
    this.format = 'm4a',
    this.bitrate = 160,
    this.headers,
    this.expiresAt,
    this.isSabr = false,
    this.isProgressive = false,
  });
}

class NativeAndroidNewPipeDelegate implements NewPipeAndroidDelegate {
  @override
  Future<String> getStreamUrl(String videoId, {Duration? timeout}) async {
    final url = 'https://www.youtube.com/watch?v=$videoId';
    final streamFuture = VideoExtractor.getStream(url);
    final video = timeout != null
        ? await streamFuture.timeout(timeout)
        : await streamFuture;

    final List<AudioOnlyStream> sortedStreams = List.from(
      video.audioOnlyStreams,
    );
    sortedStreams.sort((a, b) => b.averageBitrate.compareTo(a.averageBitrate));

    final bestAudioUrl =
        video.audioWithBestAacQuality?.url ??
        (sortedStreams.isNotEmpty ? sortedStreams.first.url : null);
    if (bestAudioUrl == null || bestAudioUrl.isEmpty) {
      throw Exception('No audio streams available');
    }

    return bestAudioUrl;
  }
}

class YouTubeCartridge {
  final YoutubeExplode _youtube = YoutubeExplode();
  static const _platform = MethodChannel('dev.wizeshi.wisp/youtube');

  static const List<YouTubeEngine> defaultEngineOrder = [
    YouTubeEngine.YouTubeKit,
    YouTubeEngine.NewPipeExtractor,
    YouTubeEngine.InnerTubeX,
    YouTubeEngine.YT_DLP,
    YouTubeEngine.YoutubeExplode,
  ];

  final bool useStoredPreferences;

  List<YouTubeEngine> preferredEngineOrder = List<YouTubeEngine>.from(
    defaultEngineOrder,
  );

  YouTubeCartridge({this.useStoredPreferences = true});

  static bool isEngineSupportedOnCurrentPlatform(YouTubeEngine engine) {
    return switch (engine) {
      YouTubeEngine.YouTubeKit => isApplePlatform,
      YouTubeEngine.NewPipeExtractor => Platform.isAndroid || isDesktopPlatform,
      YouTubeEngine.InnerTubeX => !Platform.isIOS,
      YouTubeEngine.YT_DLP => isDesktopPlatform || Platform.isAndroid,
      YouTubeEngine.YoutubeExplode => true,
    };
  }

  static List<YouTubeEngine> resolveEngineOrder(
    List<String> savedOrder,
    List<String> disabledNames, {
    bool filterDisabled = true,
  }) {
    final byName = <String, YouTubeEngine>{
      for (final e in YouTubeEngine.values) e.name: e,
    };
    final ordered = <YouTubeEngine>[];
    final seen = <YouTubeEngine>{};
    for (final name in savedOrder) {
      final match = byName[name];
      if (match != null && seen.add(match)) {
        ordered.add(match);
      }
    }
    for (final engine in defaultEngineOrder) {
      if (seen.add(engine)) {
        ordered.add(engine);
      }
    }
    if (!filterDisabled) {
      return ordered;
    }
    final disabledSet = disabledNames.toSet();
    final enabled =
        ordered.where((e) => !disabledSet.contains(e.name)).toList();
    if (enabled.where(isEngineSupportedOnCurrentPlatform).isEmpty) {
      return ordered;
    }
    return enabled;
  }

  static Future<Map<String, dynamic>?> getYouTubeKitInfo() async {
    if (!isApplePlatform) return null;
    try {
      final res = await _platform.invokeMethod<dynamic>('getYouTubeKitInfo');
      if (res is Map) {
        return Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    return null;
  }

  /// Client identity used for both stream validation and actual playback.
  /// Must stay in sync with the User-Agent used in WispAudioHandler
  /// (_getAudioSource) — a mismatch between the client that resolved the
  /// URL and the client that plays it can cause CDN rejections that look
  /// like silent playback failures rather than a clean 403.
  static String userAgentForPlatform() {
    if (Platform.isAndroid) {
      return 'com.google.android.youtube/19.29.37 (Linux; U; Android 14) gzip';
    }
    if (Platform.isIOS) {
      return 'com.google.ios.youtube/19.29.1 (iPhone; CPU iOS 17_0 like Mac OS X)';
    }
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36';
  }

  /// Load video ID cache via [AudioMappingStore].
  static Future<void> loadVideoIdCache() async {
    await AudioMappingStore.instance.initialize();
  }

  /// Get cached video ID for a track, preferring canonical title+artists key when available.
  static String? getCachedVideoId(
    String trackId, {
    String? title,
    Iterable<String>? artists,
  }) {
    final canonicalKey = (title != null && title.isNotEmpty)
        ? AudioMappingStore.canonicalKey(
            title: title,
            artists: artists ?? const [],
          )
        : null;
    return AudioMappingStore.instance.findMediaId(
      cartridgeID: 'youtube',
      canonicalKey: canonicalKey,
      trackId: trackId,
    );
  }

  /// Cache a video ID for a track in [AudioMappingStore].
  ///
  /// Uses a canonical `title + artists` key when non-empty [artists] and [title]
  /// are provided; otherwise stores under [trackId] so callers without artist
  /// metadata do not write mismatched `artists: const []` canonical keys.
  static Future<void> cacheVideoId(
    String trackId,
    String videoId, {
    String? title,
    Iterable<String>? artists,
    int? durationSecs,
    bool isManualOverride = false,
  }) async {
    final artistList = artists?.where((a) => a.trim().isNotEmpty).toList() ??
        const <String>[];
    final key = (title != null && title.isNotEmpty && artistList.isNotEmpty)
        ? AudioMappingStore.canonicalKey(title: title, artists: artistList)
        : trackId;
    await AudioMappingStore.instance.setMapping(
      key,
      AudioMappingItem(
        cartridgeID: 'youtube',
        mediaID: videoId,
        manualOverride: isManualOverride,
      ),
    );
  }

  /// Set a cached video ID for a track (alias for cacheVideoId)
  static Future<void> setCachedVideoId(
    String trackId,
    String videoId, {
    String? title,
    Iterable<String>? artists,
    int? durationSecs,
    bool isManualOverride = false,
  }) async {
    await cacheVideoId(
      trackId,
      videoId,
      title: title,
      artists: artists,
      durationSecs: durationSecs,
      isManualOverride: isManualOverride,
    );
  }

  /// Remove cached video ID for a track
  static Future<void> removeCachedVideoId(
    String trackId, {
    String? title,
    Iterable<String>? artists,
  }) async {
    if (title != null && title.isNotEmpty) {
      final canonicalKey = AudioMappingStore.canonicalKey(
        title: title,
        artists: artists ?? const [],
      );
      await AudioMappingStore.instance.removeMapping(
        canonicalKey,
        cartridgeID: 'youtube',
      );
    }
    await AudioMappingStore.instance.removeMapping(
      trackId,
      cartridgeID: 'youtube',
    );
  }

  /// Clears all YouTube video ID mappings.
  static Future<void> clearVideoIdCache() async {
    await AudioMappingStore.instance.clearCartridge('youtube');
  }

  /// Returns a copy of the cached track key -> YouTube video ID map.
  static Map<String, String> getVideoIdCacheSnapshot() {
    return AudioMappingStore.instance.getCartridgeSnapshot('youtube');
  }

  /// Merges provided track -> YouTube video ID mappings into [AudioMappingStore].
  static Future<void> mergeVideoIdCache(Map<String, String> map) async {
    await AudioMappingStore.instance.mergeCartridgeMappings('youtube', map);
  }

  /// Search YouTube for a track by artist and title
  /// Returns the best matching result based on filtering criteria
  Future<YouTubeResult?> searchYouTube(
    String artist,
    String title, {
    int? durationSecs,
  }) async {
    try {
      final query = '$artist - $title';
      logger.d('[Audio/YouTube] Searching for: $query');

      final searchResults = await _youtube.search.search(query);

      if (searchResults.isEmpty) {
        logger.w('[Audio/YouTube] No results found for: $query');
        throw SearchFailedException('No results found for "$query"');
      }

      // Filter and score results
      final scoredResults = <MapEntry<Video, double>>[];

      var currentResults = searchResults;

      for (final result in currentResults) {
        final video = result;
        final score = _scoreVideo(
          video,
          artist: artist,
          title: title,
          durationSecs: durationSecs,
        );
        if (score == null) {
          continue;
        }
        scoredResults.add(MapEntry(video, score));

        // Stop if we found 5 decent scores
        if (scoredResults.where((e) => e.value >= 10.0).length >= 5) {
          break;
        }
      }

      if (scoredResults.isEmpty) {
        logger.w('[Audio/YouTube] All results filtered out');
        throw SearchFailedException('No suitable results found for "$query"');
      }

      // Sort by score (highest first)
      scoredResults.sort((a, b) => b.value.compareTo(a.value));

      final bestMatch = scoredResults.first.key;
      final bestScore = scoredResults.first.value;
      logger.i(
        '[Audio/YouTube] Best match: ${bestMatch.title} (score: $bestScore)',
      );

      return YouTubeResult(
        videoId: bestMatch.id.value,
        title: bestMatch.title,
        channelName: bestMatch.author,
        duration: bestMatch.duration ?? Duration.zero,
        thumbnailUrl: bestMatch.thumbnails.highResUrl,
        score: bestScore,
      );
    } catch (e) {
      if (e is YouTubeException) rethrow;

      logger.e('[Audio/YouTube] Search error', error: e);
      if (e.toString().contains('network') ||
          e.toString().contains('connection')) {
        throw NetworkException('Network error during search', e);
      }
      throw SearchFailedException('Failed to search YouTube', e);
    }
  }

  /// Search YouTube for tracks using a raw query
  /// Returns sorted results using the same scoring rules
  Future<List<YouTubeResult>> searchYouTubeTracks(
    String query, {
    int limit = 10,
    String? artist,
    String? title,
    int? durationSecs,
  }) async {
    try {
      logger.d('[Audio/YouTube] Searching tracks for: $query');

      final searchResults = await _youtube.search.search(query);
      if (searchResults.isEmpty) {
        logger.w('[Audio/YouTube] No results found for: $query');
        return [];
      }

      final videosWithScores = <MapEntry<Video, double>>[];

      for (final video in searchResults) {
        final score = _scoreVideo(
          video,
          artist: artist ?? '',
          title: title ?? query,
          durationSecs: durationSecs,
        );
        videosWithScores.add(MapEntry(video, score ?? 0));
      }

      final videosSortedByScore = videosWithScores
        ..sort((a, b) => b.value.compareTo(a.value));

      return videosSortedByScore.take(limit).map((entry) {
        final video = entry.key;
        return YouTubeResult(
          videoId: video.id.value,
          title: video.title,
          channelName: video.author,
          duration: video.duration ?? Duration.zero,
          thumbnailUrl: video.thumbnails.highResUrl,
          score: entry.value,
        );
      }).toList();
    } catch (e) {
      if (e is YouTubeException) rethrow;
      logger.e('[Audio/YouTube] Search error', error: e);
      if (e.toString().contains('network') ||
          e.toString().contains('connection')) {
        throw NetworkException('Network error during search', e);
      }
      throw SearchFailedException('Failed to search YouTube', e);
    }
  }

  Future<bool> isStreamUrlValid(
    String url, {
    Map<String, String>? headers,
  }) async {
    try {
      final effectiveHeaders = <String, String>{
        ...?headers,
        if (headers == null || !headers.containsKey('User-Agent'))
          'User-Agent': userAgentForPlatform(),
      };
      if (!effectiveHeaders.keys.any((k) => k.toLowerCase() == 'range')) {
        effectiveHeaders['Range'] = 'bytes=0-0';
      }
      final req = http.Request('GET', Uri.parse(url))
        ..headers.addAll(effectiveHeaders);
      final response = await AppHttpClient.instance.send(
        req,
        timeout: const Duration(seconds: 5),
      );
      final contentLen = response.contentLength ?? -1;
      if (contentLen >= 0 && contentLen <= 1024) {
        await response.stream.drain<void>().catchError((_) {});
      } else {
        await response.stream
            .listen(null, onError: (_) {}, cancelOnError: true)
            .cancel();
      }
      if (response.statusCode == 200 || response.statusCode == 206) {
        return true;
      } else if (response.statusCode == 403 ||
          response.statusCode == 404 ||
          response.statusCode == 410) {
        logger.w(
          '[YouTube] Stream URL returned expired/forbidden status code: ${response.statusCode}',
        );
        return false;
      }
      return true;
    } on SocketException catch (e) {
      logger.w('[YouTube] Network check inconclusive due to socket error: $e');
      return true;
    } on TimeoutException catch (e) {
      logger.w('[YouTube] Network check inconclusive due to timeout: $e');
      return true;
    } catch (e) {
      logger.w('[YouTube] Inconclusive error checking stream URL validity', error: e);
      return true;
    }
  }

  /// Get audio stream URL for a video ID
  Future<String> getStreamUrl(String videoId) async {
    final result = await getStreamResult(videoId);
    return result.url;
  }

  /// Get audio stream details (URL, format, bitrate) for a video ID
  Future<YouTubeStreamResult> getStreamResult(
    String videoId, {
    String? preferredQuality,
  }) async {
    final List<YouTubeEngine> enginesToTry;
    if (useStoredPreferences &&
        _isDefaultOrder(preferredEngineOrder)) {
      final savedOrder =
          await PreferencesProvider.getYouTubeEngineOrderStatic();
      final disabledNames =
          await PreferencesProvider.getDisabledYouTubeEnginesStatic();
      enginesToTry = resolveEngineOrder(savedOrder, disabledNames);
    } else {
      enginesToTry = preferredEngineOrder;
    }

    for (YouTubeEngine engine in enginesToTry) {
      final result = await _trySingleEngine(
        engine,
        videoId,
        preferredQuality: preferredQuality,
        rethrowVideoUnavailable: true,
      );
      if (result != null) {
        return result;
      }
    }

    logger.e('[Audio/YouTube] ❌ All methods failed');
    throw YouTubeException('Failed to get stream URL');
  }

  bool _isDefaultOrder(List<YouTubeEngine> order) {
    if (order.length != defaultEngineOrder.length) return false;
    for (var i = 0; i < order.length; i++) {
      if (order[i] != defaultEngineOrder[i]) return false;
    }
    return true;
  }

  /// Tests a single YouTube engine by resolving a public test video and returns elapsed latency.
  Future<Duration> testEngine(
    YouTubeEngine engine, {
    String testVideoId = 'dQw4w9WgXcQ',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (!isEngineSupportedOnCurrentPlatform(engine)) {
      throw UnsupportedError('$engine is not supported on this platform.');
    }
    final watch = Stopwatch()..start();
    final result = await _trySingleEngine(
      engine,
      testVideoId,
      preferredQuality: 'AUTO',
      throwOnError: true,
    ).timeout(timeout);
    watch.stop();
    if (result == null || result.url.isEmpty) {
      throw YouTubeException('Engine returned no valid stream URL.');
    }
    return watch.elapsed;
  }

  Future<YouTubeStreamResult?> _trySingleEngine(
    YouTubeEngine engine,
    String videoId, {
    String? preferredQuality,
    bool rethrowVideoUnavailable = false,
    bool throwOnError = false,
  }) async {
    final isDesktop = isDesktopPlatform;
    if (!isEngineSupportedOnCurrentPlatform(engine)) {
      if (throwOnError) {
        throw UnsupportedError('$engine is not supported on this platform.');
      }
      return null;
    }

    String streamURL = '';
    YouTubeStreamResult? streamResult;
    bool alreadyValidated = false;
    Object? lastError;

    switch (engine) {
      case YouTubeEngine.YouTubeKit:
        logger.d(
          '[YouTube/YouTubeKit] Attempting to get stream URL for video ID: $videoId',
        );
        try {
          final result = await _getStreamDetailsUsingYouTubeKit(videoId);
          streamResult = result;
          streamURL = result.url;

          const chunkSize = 200;
          for (int i = 0; i < streamURL.length; i += chunkSize) {
            final end = (i + chunkSize < streamURL.length)
                ? i + chunkSize
                : streamURL.length;
            logger.d(
              '[YouTube/YouTubeKit] URL part ${(i ~/ chunkSize) + 1}: ${streamURL.substring(i, end)}',
            );
          }
        } catch (e) {
          lastError = e;
          logger.w('[YouTube/YouTubeKit] YouTubeKit failed.', error: e);
        }

        break;
      case YouTubeEngine.NewPipeExtractor:
        if (isDesktop) {
          try {
            streamURL = await _getStreamUrlUsingNewPipeDesktop(videoId);
            streamResult = YouTubeStreamResult(url: streamURL, format: 'm4a', bitrate: 160);
            alreadyValidated = true;
          } catch (e) {
            lastError = e;
            logger.w(
              "[YouTube/NewPipe] NewPipeExtractor (desktop) failed, falling back",
              error: e,
            );
          }
        } else {
          try {
            streamURL = await _getStreamUrlUsingNewPipeAndroid(videoId);
            streamResult = YouTubeStreamResult(url: streamURL, format: 'm4a', bitrate: 160);
            alreadyValidated = true;
          } catch (e) {
            lastError = e;
            logger.w(
              "[YouTube/NewPipe] NewPipeExtractor failed, falling back to YT-DLP",
              error: e,
            );
          }
        }

        break;
      case YouTubeEngine.InnerTubeX:
        logger.d(
          '[YouTube/InnerTubeX] Attempting to get stream details for video ID: $videoId',
        );
        try {
          final details = await WispInnerTubeXEngine.instance.getStreamDetails(
            videoId,
            quality: preferredQuality,
          );
          final url = details['url'] as String?;
          if (url != null && url.isNotEmpty) {
            streamURL = url;
            final format = (details['format'] as String?) ?? 'opus';
            final rawBitrate = (details['bitrate'] as num?)?.toInt() ?? 160;
            final bitrate = rawBitrate > 1000 ? (rawBitrate ~/ 1000) : rawBitrate;
            final rawHeaders = details['headers'];
            Map<String, String>? resolvedHeaders;
            if (rawHeaders is Map && rawHeaders.isNotEmpty) {
              resolvedHeaders = rawHeaders.map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              );
            }
            final expiresAtMs = (details['expiresAtEpochMs'] as num?)?.toInt();
            final expiresAt = expiresAtMs != null
                ? DateTime.fromMillisecondsSinceEpoch(expiresAtMs)
                : null;
            final isSabr = details['isSabr'] as bool? ?? false;
            final isProgressive = details['isProgressive'] as bool? ?? false;
            if (isSabr) {
              final uri = Uri.tryParse(streamURL);
              if (uri != null &&
                  (uri.host == '127.0.0.1' || uri.host == 'localhost')) {
                alreadyValidated = true;
              }
            }
            streamResult = YouTubeStreamResult(
              url: streamURL,
              format: format,
              bitrate: bitrate,
              headers: resolvedHeaders,
              expiresAt: expiresAt,
              isSabr: isSabr,
              isProgressive: isProgressive,
            );
            logger.d(
              '[YouTube/InnerTubeX] ✓ Got stream URL via InnerTubeX ($format @ $bitrate kbps, sabr=$isSabr, progressive=$isProgressive)',
            );
          }
        } catch (e) {
          lastError = e;
          logger.w('[YouTube/InnerTubeX] InnerTubeX failed.', error: e);
        }

        break;
      case YouTubeEngine.YT_DLP:
        if (WispYtdlpManager.instance.state.name != 'ready') {
          try {
            await WispYtdlpManager.instance.ensureReady().drain<void>();
          } catch (e) {
            lastError = e;
            logger.w('[YouTube/YT-DLP] ensureReady failed.', error: e);
            if (throwOnError) rethrow;
            break;
          }
        }

        logger.d(
          '[YouTube/YT-DLP] Attempting to get stream URL for video ID: $videoId',
        );
        try {
          final url = await WispYtdlpManager.instance.getStreamUrl(videoId);
          streamURL = url;
          streamResult = YouTubeStreamResult(url: streamURL, format: 'm4a', bitrate: 160);
          logger.d(
            '[YouTube/YT-DLP] ✓ Got stream URL via YT-DLP (${streamURL.length} chars)',
          );
        } on MissingPluginException catch (e) {
          lastError = e;
          logger.w('[YouTube/YT-DLP] YT-DLP channel unavailable.', error: e);
        } on PlatformException catch (e) {
          lastError = e;
          final String errorMsg = e.message ?? 'Unknown platform exception';

          if (rethrowVideoUnavailable && errorMsg.contains("Video unavailable")) {
            logger.w('[YouTube/YT-DLP] Video is unavailable.');
            throw VideoUnavailableException('Video is unavailable', e);
          }
        } catch (e) {
          lastError = e;
          logger.w('[YouTube/YT-DLP] YT-DLP failed.', error: e);
        }

        break;
      case YouTubeEngine.YoutubeExplode:
        try {
          final result = await _getStreamUsingYoutubeExplode(videoId);
          streamURL = result.url;
          streamResult = result;
          alreadyValidated = true;
        } catch (e) {
          lastError = e;
          logger.w('[YouTube/Explode] Fallback failed', error: e);
        }

        break;
    }

    if (streamURL.isNotEmpty) {
      if (!alreadyValidated &&
          !await isStreamUrlValid(streamURL, headers: streamResult?.headers)) {
        logger.w(
          "[YouTube] Stream URL from $engine is invalid (403/404), trying next engine...",
        );
        if (throwOnError) {
          throw YouTubeException('Stream URL returned 403/404/410.');
        }
        return null;
      }
      return streamResult ?? YouTubeStreamResult(url: streamURL, format: 'm4a', bitrate: 160);
    }

    if (throwOnError && lastError != null) {
      if (lastError is Exception) throw lastError;
      throw YouTubeException(lastError.toString());
    }
    return null;
  }

  Future<String> _getStreamUrlUsingNewPipeAndroid(String videoID) async {
    String streamURL = "";

    logger.d("[YouTube/NewPipe] Fetching stream URL for video ID: $videoID");
    try {
      final url = await NewPipeManager.instance.getStreamUrl(videoID);

      await isStreamUrlValid(url).then((isValid) {
        if (!isValid) {
          logger.w(
            "[YouTube/NewPipe] Stream URL is invalid (403/404), falling back to YT-DLP",
          );
          throw YouTubeException('Stream URL is invalid (403/404)');
        }
        streamURL = url;
      });

      logger.d(
        "[YouTube/NewPipe] ✓ NewPipeExtractor succeeded for video ID: $videoID",
      );
      logger.d(
        "[YouTube/NewPipe] ✓ Got stream URL via NewPipeExtractor (${streamURL.length} chars)",
      );

      return streamURL;
    } catch (e) {
      logger.w("[YouTube/NewPipe] NewPipeExtractor failed", error: e);
      rethrow;
    }
  }

  Future<String> _getStreamUrlUsingNewPipeDesktop(String videoID) async {
    logger.d(
      "[YouTube/NewPipe] (desktop) Fetching stream URL for video ID: $videoID",
    );

    try {
      final bestAudioUrl = await NewPipeManager.instance.getStreamUrl(videoID);

      if (!await isStreamUrlValid(bestAudioUrl)) {
        logger.w("[YouTube/NewPipe] (desktop) Stream URL is invalid (403/404)");
        throw YouTubeException('Stream URL is invalid (403/404)');
      }

      logger.d(
        "[YouTube/NewPipe] (desktop) ✓ Got stream URL via daemon (${bestAudioUrl.length} chars)",
      );
      return bestAudioUrl;
    } catch (e) {
      logger.w("[YouTube/NewPipe] (desktop) failed", error: e);
      rethrow;
    }
  }

  Future<YouTubeStreamResult> _getStreamDetailsUsingYouTubeKit(String videoID) async {
    logger.d("[YouTube/YouTubeKit] Fetching stream details for video ID: $videoID");
    final dynamic res = await _platform.invokeMethod(
      'getStreamUrlYoutubeKit',
      {'videoId': videoID},
    );

    if (res is Map) {
      final rawBitrate = res['bitrate'];
      final int bitrateKbps = rawBitrate is num
          ? (rawBitrate > 1000 ? rawBitrate ~/ 1000 : rawBitrate.toInt())
          : 160;
      final rawFormat = (res['format'] as String?)?.toLowerCase() ?? 'm4a';
      final format = (rawFormat == 'webm' || rawFormat == 'opus') ? 'opus' : rawFormat;
      final url = res['url'] as String;
      logger.d(
        '[YouTube/YouTubeKit] ✓ Got stream URL via YouTubeKit (${url.length} chars, format: $format, bitrate: ${bitrateKbps}k)',
      );
      return YouTubeStreamResult(
        url: url,
        format: format,
        bitrate: bitrateKbps,
      );
    } else if (res is String) {
      logger.d(
        '[YouTube/YouTubeKit] ✓ Got stream URL via YouTubeKit (${res.length} chars)',
      );
      return YouTubeStreamResult(
        url: res,
        format: 'm4a',
        bitrate: 160,
      );
    }

    throw YouTubeException('Unexpected response from YouTubeKit: $res');
  }

  Future<YouTubeStreamResult> _getStreamUsingYoutubeExplode(String videoId) async {
    try {
      logger.d('[YouTube/Explode] Fetching manifest for video ID: $videoId');
      final manifest = await _youtube.videos.streamsClient.getManifest(
        videoId,
        ytClients: [
          YoutubeApiClient.androidSdkless,
          YoutubeApiClient.ios,
          YoutubeApiClient.safari,
        ],
      );

      final audioStreams = manifest.audioOnly;
      if (audioStreams.isEmpty) {
        throw YouTubeException(
          'No audio-only streams available for video: $videoId',
        );
      }

      // Streams are merged across clients, so the single highest-bitrate pick
      // could still belong to a client that 403s. Walk the sorted list and
      // return the first one that actually resolves.
      final sortedStreams = audioStreams.sortByBitrate().reversed.toList();
      for (final stream in sortedStreams) {
        final url = stream.url.toString();
        if (await isStreamUrlValid(url)) {
          final containerName = stream.container.name.toLowerCase();
          final format = (containerName == 'webm' || containerName == 'opus') ? 'opus' : 'm4a';
          final bitrateKbps = stream.bitrate.kiloBitsPerSecond.round();
          logger.d(
            '[YouTube/Explode] ✓ Got stream URL (${url.length} chars, format: $format, bitrate: ${bitrateKbps}k)',
          );
          return YouTubeStreamResult(
            url: url,
            format: format,
            bitrate: bitrateKbps > 0 ? bitrateKbps : 160,
          );
        }
        logger.w(
          '[YouTube/Explode] Stream candidate returned non-200, trying next',
        );
      }

      throw YouTubeException(
        'All audio-only stream candidates returned non-200 for video: $videoId',
      );
    } catch (e) {
      logger.e('[YouTube/Explode] Failed to get stream URL', error: e);
      throw YouTubeException(
        'Failed to get stream URL via youtube_explode_dart',
        e,
      );
    }
  }

  /// Finds the first excluded term in text unless it is present in the query.
  String? _findExcludedTerm(
    String text,
    String originalQuery,
    List<String> excludedTerms,
  ) {
    final originalQueryLower = originalQuery.toLowerCase();

    for (final term in excludedTerms) {
      if (text.contains(term)) {
        if (!originalQueryLower.contains(term)) {
          return term;
        }
      }
    }
    return null;
  }


  String _extractDescription(Video video) {
    try {
      final dynamic dynamicVideo = video;
      final description = dynamicVideo.description;
      if (description == null) return '';
      return description.toString().toLowerCase();
    } catch (_) {
      return '';
    }
  }

  int _maxAllowedDurationDiff(int durationSecs) {
    final relativeDiff = (durationSecs * 0.12).round();
    if (relativeDiff < 20) return 20;
    if (relativeDiff > 45) return 45;
    return relativeDiff;
  }

  static const List<String> _excludedTitleTerms = [
    'live',
    'concert',
    'cover',
    'remix',
    'karaoke',
    'instrumental',
    'acoustic',
    'piano version',
    'guitar',
    'reaction',
    'tutorial',
    'lesson',
    'how to',
    '8d',
    'edit',
    'lyrics',
    'lyric',
  ];

  static const List<String> _excludedDescriptionTerms = [
    'live performance',
    'performed live',
    'recorded live',
    'live at',
    'performing at',
    'perform',
  ];

  double? _scoreVideo(
    Video video, {
    required String artist,
    required String title,
    int? durationSecs,
  }) {
    double score = 0.0;

    final titleLower = video.title.toLowerCase();
    final descriptionLower = _extractDescription(video);
    final channelLower = video.author.toLowerCase();
    final artistLower = artist.trim().toLowerCase();
    final titleQueryLower = title.trim().toLowerCase();

    final excludedTitleTerm = _findExcludedTerm(
      titleLower,
      titleQueryLower,
      _excludedTitleTerms,
    );
    if (excludedTitleTerm != null) {
      logger.d(
        '[Audio/YouTube] Excluded: ${video.title} (unwanted title term: "$excludedTitleTerm")',
      );
      return null;
    }

    final excludedDescTerm = _findExcludedTerm(
      descriptionLower,
      titleQueryLower,
      _excludedDescriptionTerms,
    );
    if (excludedDescTerm != null) {
      logger.d(
        '[Audio/YouTube] Excluded: ${video.title} (unwanted description term: "$excludedDescTerm")',
      );
      return null;
    }

    if (titleLower.contains('audio')) score += 5.0;
    if (titleLower.contains('official audio')) score += 10.0;
    if (titleLower.contains('official')) score += 3.0;

    // Official channel check
    if (channelLower.contains('topic') ||
        channelLower.contains('vevo') ||
        channelLower.contains('official')) {
      score += 15.0; // Boosted for official channels
    }
    if (channelLower == artistLower || channelLower.contains(artistLower)) {
      score += 15.0; // Direct artist channel match
    }

    // Close "Title - Artist" match
    if (titleQueryLower.isNotEmpty && titleLower.contains(titleQueryLower)) {
      score += 5.0;
      // Exact match for title or exact 'Artist - Title' format
      if (titleLower == titleQueryLower ||
          titleLower == '$artistLower - $titleQueryLower' ||
          titleLower == '$titleQueryLower - $artistLower') {
        score += 10.0;
      }
    }
    if (artistLower.isNotEmpty && titleLower.contains(artistLower)) {
      score += 5.0;
    }

    if (titleLower.contains(' - ')) score += 3.0;

    // Duration match check
    if (durationSecs != null && durationSecs > 0 && video.duration != null) {
      final videoDurationSecs = video.duration!.inSeconds;
      final diff = (videoDurationSecs - durationSecs).abs();
      final maxAllowedDiff = _maxAllowedDurationDiff(durationSecs);
      if (diff > maxAllowedDiff) {
        logger.d(
          '[Audio/YouTube] Excluded: ${video.title} (duration mismatch: video=${videoDurationSecs}s, expected=${durationSecs}s, diff=${diff}s > max=${maxAllowedDiff}s)',
        );
        return null;
      }

      if (diff <= 5) {
        score += 15.0; // Very close duration
      } else if (diff <= 15) {
        score += 8.0; // Reasonably close duration
      } else if (diff <= 30) {
        score += 3.0;
      }
    }

    return score;
  }

  Map<String, dynamic> dumpJson() {
    logger.d("[Audio/YouTube] dumpJson not implemented.");
    return {"error": "Cartridge not implemented"};
  }

  /// Dispose instance resources (process-wide engine singletons are shut
  /// down centrally during application exit).
  void dispose() {
    _youtube.close();
  }
}

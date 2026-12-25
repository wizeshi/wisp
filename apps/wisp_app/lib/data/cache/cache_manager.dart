// Copyright © 2026 wizeshi

/// Audio file cache and download queue manager
library;

import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/network/app_http_client.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/cache/audio/audio_storage_service.dart';
import 'package:wisp/data/cache/audio/track_download_state_coordinator.dart';
import 'package:wisp/data/cache/models/audio_cache_entry.dart';
import 'package:wisp/data/sources/audio/models/audio_quality_info.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/services/notifications/desktop_notification_center.dart';
import 'package:wisp/services/system/connectivity_service.dart';

export 'package:wisp/data/cache/audio/audio_storage_service.dart';
export 'package:wisp/data/cache/audio/track_download_state_coordinator.dart';
export 'package:wisp/data/cache/models/audio_cache_entry.dart';
export 'package:wisp/data/sources/audio/models/audio_quality_info.dart';

/// Download task status
enum DownloadStatus { queued, downloading, completed, failed, cancelled }

enum QueueDownloadResult {
  queued,
  alreadyCached,
  alreadyQueued,
  blockedByNetworkPolicy,
  blockedByNetworkOnlyMode,
  storageLimitReached,
}

/// Resolved stream metadata for cache downloading
class DownloadStreamInfo {
  final String videoId;
  final String streamUrl;
  final String? format;
  final Map<String, String>? headers;
  final ActiveTrackQualityInfo? qualityInfo;

  const DownloadStreamInfo({
    required this.videoId,
    required this.streamUrl,
    this.format,
    this.headers,
    this.qualityInfo,
  });
}

/// A download task
class DownloadTask {
  final String trackId;
  final String trackTitle;
  final String artistName;
  final DateTime queuedAt;
  final bool isUserDownload;
  DownloadStatus status;
  double progress;
  String? errorMessage;
  int retryCount;
  HttpCancelToken? cancelToken;

  DownloadTask({
    required this.trackId,
    required this.trackTitle,
    required this.artistName,
    DateTime? queuedAt,
    this.isUserDownload = true,
    this.status = DownloadStatus.queued,
    this.progress = 0.0,
    this.errorMessage,
    this.retryCount = 0,
    this.cancelToken,
  }) : queuedAt = queuedAt ?? DateTime.now();
}

/// Callback types for download events
typedef DownloadProgressCallback =
    void Function(String trackId, double progress);
typedef DownloadCompleteCallback =
    void Function(String trackId, bool success, String? error);
typedef CacheChangedCallback = void Function();

/// Singleton cache and download manager
class AudioCacheManager extends ChangeNotifier {
  static AudioCacheManager? _instance;
  static AudioCacheManager get instance => _instance ??= AudioCacheManager._();

  AudioCacheManager._() {
    _storage.addListener(_handleStorageChanged);
  }

  final AudioStorageService _storage = AudioStorageService.instance;
  final TrackDownloadStateCoordinator _coordinator =
      TrackDownloadStateCoordinator();

  // Settings
  int _maxConcurrentDownloads = 2;
  int _preCacheCount = 1;
  bool _wifiOnlyDownloads = true;
  bool _autoCacheEnabled = true;
  bool _networkOnlyMode = false;

  // Queue state
  final Map<String, DownloadTask> _downloadQueue = {};
  final List<String> _activeDownloads = [];
  final Map<String, DateTime> _retryAfter = {};
  final Map<String, _PendingDownload> _pendingDownloads = {};
  bool _initialized = false;

  // Connectivity
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _isOnWifi = false;

  bool _isWifiOrEthernet(List<ConnectivityResult> results) {
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
  }

  // Callbacks
  DownloadProgressCallback? onDownloadProgress;
  DownloadCompleteCallback? onDownloadComplete;
  CacheChangedCallback? onCacheChanged;

  void _handleStorageChanged() {
    onCacheChanged?.call();
    notifyListeners();
  }

  // Coordinator accessor for granular per-track watchers
  TrackDownloadStateCoordinator get coordinator => _coordinator;

  /// Returns a granular `ValueListenable` scoped to [trackId].
  ///
  /// UI components should listen to this rather than listening to the entire
  /// [AudioCacheManager] to avoid unnecessary global rebuilds.
  ValueListenable<TrackDownloadProgress> watchTrack(String trackId) {
    return _coordinator.watch(trackId, isCached: isTrackCached(trackId));
  }

  void pruneInactiveDownloadNotifiers() {
    _coordinator.pruneInactiveNotifiers();
  }

  // Storage getters delegated to AudioStorageService
  AudioStorageService get storage => _storage;
  Directory? get cacheDirectory => _storage.cacheDirectory;
  int get maxCacheSizeBytes => _storage.maxCacheSizeBytes;
  int get maxCacheSizeMB => _storage.maxCacheSizeMB;
  int get currentCacheSizeBytes => _storage.totalCacheSizeBytes;
  int get currentCacheSizeMB => _storage.totalCacheSizeMB;
  int get userDownloadsSizeBytes => _storage.userDownloadsSizeBytes;
  int get userDownloadsSizeMB => _storage.userDownloadsSizeMB;
  int get autoCacheSizeBytes => _storage.autoCacheSizeBytes;
  int get autoCacheSizeMB => _storage.autoCacheSizeMB;
  int get cachedTrackCount => _storage.cachedTrackCount;
  int get userDownloadCount => _storage.userDownloadCount;
  int get autoCacheCount => _storage.autoCacheCount;
  StorageStatus get storageStatus => _storage.storageStatus;
  bool get isStorageFull => _storage.isStorageFull;
  Set<String> get cachedTrackIds => _storage.cachedTrackIds;

  List<AudioCacheEntry> get downloadedTracks => _storage.userDownloads;

  int get maxConcurrentDownloads => _maxConcurrentDownloads;
  int get preCacheCount => _preCacheCount;
  int get preDownloadCount => _preCacheCount;
  bool get wifiOnlyDownloads => _wifiOnlyDownloads;
  bool get autoCacheEnabled => _autoCacheEnabled;
  bool get networkOnlyMode => _networkOnlyMode;
  bool get isOnWifi => _isOnWifi;

  Map<String, DownloadTask> get downloadQueue =>
      Map.unmodifiable(_downloadQueue);

  List<DownloadTask> get recentActiveDownloads {
    final active =
        _downloadQueue.values
            .where(
              (task) =>
                  task.status == DownloadStatus.downloading ||
                  task.status == DownloadStatus.queued,
            )
            .toList()
          ..sort((a, b) {
            final rankA = a.status == DownloadStatus.downloading ? 0 : 1;
            final rankB = b.status == DownloadStatus.downloading ? 0 : 1;
            if (rankA != rankB) {
              return rankA.compareTo(rankB);
            }
            return b.queuedAt.compareTo(a.queuedAt);
          });
    return List.unmodifiable(active);
  }

  String _normalizeTrackId(String trackId) =>
      _storage.normalizeTrackId(trackId);

  /// Initialize the cache manager and storage service
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      await _storage.initialize();
      await _loadSettings();

      await ConnectivityService.instance.initialize();
      _connectivitySubscription = ConnectivityService.instance.onResultsChanged
          .listen(_handleConnectivityChange);
      _isOnWifi = ConnectivityService.instance.isOnWifiOrEthernet;

      _initialized = true;
      logger.i(
        '[AudioCacheManager] Initialized: ${_storage.cachedTrackCount} tracks (${_storage.totalCacheSizeMB}MB used)',
      );
      notifyListeners();
    } catch (e) {
      logger.e('[AudioCacheManager] Initialization error', error: e);
    }
  }

  void _handleConnectivityChange(List<ConnectivityResult> result) {
    final wasWifi = _isOnWifi;
    _isOnWifi = _isWifiOrEthernet(result);
    if (wasWifi != _isOnWifi) {
      logger.d(
        '[AudioCacheManager] Preferred network connectivity changed (WiFi/Ethernet): ${_isOnWifi ? 'connected' : 'disconnected'}',
      );
    }
    notifyListeners();
    if (_isOnWifi) {
      _processDownloadQueue();
    }
  }

  bool isTrackCached(String trackId) => _storage.isTrackCached(trackId);

  bool isTrackUserDownload(String trackId) =>
      _storage.isTrackUserDownload(trackId);

  AudioCacheEntry? getEntry(String trackId) => _storage.getEntry(trackId);

  String? getCachedPath(String trackId) {
    if (_networkOnlyMode) {
      logger.d('[AudioCacheManager] Cache disabled (network-only mode)');
      return null;
    }
    return _storage.getCachedPath(trackId);
  }

  Future<void> markAsPlayed(String trackId) =>
      _storage.updateLastPlayed(trackId);

  Future<void> updateLastPlayed(String trackId) =>
      _storage.updateLastPlayed(trackId);

  /// Queue a track for download.
  ///
  /// Set [isUserDownload] to true (default) for explicit user downloads,
  /// or false for transient auto-cache during streaming.
  Future<QueueDownloadResult> queueDownload({
    required String trackId,
    required String trackTitle,
    required String artistName,
    required Future<DownloadStreamInfo> Function() resolveAndGetStream,
    Map<String, String>? requestHeaders,
    bool isUserDownload = true,
  }) async {
    final key = _normalizeTrackId(trackId);
    if (!_initialized) await initialize();

    if (_networkOnlyMode) {
      logger.d(
        '[AudioCacheManager] Download skipped (network-only mode): $trackTitle',
      );
      return QueueDownloadResult.blockedByNetworkOnlyMode;
    }
    if (!await _hasPreferredNetwork()) {
      logger.d(
        '[AudioCacheManager] Download blocked by network policy at queue time: $trackTitle',
      );
      return QueueDownloadResult.blockedByNetworkPolicy;
    }

    if (isTrackCached(key)) {
      if (isUserDownload && !isTrackUserDownload(key)) {
        await _storage.promoteToUserDownload(key);
      }
      logger.d(
        '[AudioCacheManager] Download skipped (already cached): $trackTitle',
      );
      return QueueDownloadResult.alreadyCached;
    }

    if (_downloadQueue.containsKey(key)) {
      logger.d(
        '[AudioCacheManager] Download skipped (already queued): $trackTitle',
      );
      return QueueDownloadResult.alreadyQueued;
    }

    // If storage is full and this is auto-cache, pause auto-caching
    if (!isUserDownload && _storage.isStorageFull) {
      logger.w(
        '[AudioCacheManager] Auto-cache paused: Storage quota reached and no auto-cache entries left to prune.',
      );
      return QueueDownloadResult.storageLimitReached;
    }

    logger.i(
      '[AudioCacheManager] Queued download: $trackTitle - $artistName (userDownload: $isUserDownload)',
    );
    _downloadQueue[key] = DownloadTask(
      trackId: key,
      trackTitle: trackTitle,
      artistName: artistName,
      isUserDownload: isUserDownload,
    );

    _coordinator.setQueued(key);
    notifyListeners();

    _pendingDownloads[key] = _PendingDownload(
      resolveAndGetStream: resolveAndGetStream,
      requestHeaders: requestHeaders,
    );

    _processDownloadQueue();
    return QueueDownloadResult.queued;
  }

  void _processDownloadQueue() {
    if (_wifiOnlyDownloads && !_isOnWifi) {
      logger.d(
        '[AudioCacheManager] Skipping downloads - not on WiFi/Ethernet',
      );
      return;
    }

    final queuedCount = _downloadQueue.values
        .where((t) => t.status == DownloadStatus.queued)
        .length;
    if (queuedCount > 0) {
      logger.d(
        '[AudioCacheManager] Processing queue: $queuedCount queued, ${_activeDownloads.length}/$_maxConcurrentDownloads active',
      );
    }

    while (_activeDownloads.length < _maxConcurrentDownloads) {
      final now = DateTime.now();
      final nextTask = _downloadQueue.entries
          .where((e) => e.value.status == DownloadStatus.queued)
          .where((e) {
            final retryAt = _retryAfter[e.key];
            return retryAt == null || !retryAt.isAfter(now);
          })
          .map((e) => e.key)
          .firstOrNull;

      if (nextTask == null) break;

      _startDownload(nextTask);
    }
  }

  Future<bool> _hasPreferredNetwork() async {
    try {
      final result = _initialized
          ? ConnectivityService.instance.currentResults
          : await ConnectivityService.instance.checkConnectivity();
      if (result.contains(ConnectivityResult.none)) {
        if (_wifiOnlyDownloads) return _isOnWifi;
        return true;
      }
      if (_wifiOnlyDownloads && !_isWifiOrEthernet(result)) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _startDownload(String trackId) async {
    final task = _downloadQueue[trackId];
    final pending = _pendingDownloads[trackId];
    if (task == null) return;
    if (pending == null) {
      logger.w(
        '[AudioCacheManager] Missing pending download: ${task.trackTitle}',
      );
      task.status = DownloadStatus.failed;
      task.errorMessage = 'Missing download resolver';
      _downloadQueue.remove(trackId);
      _coordinator.setFailed(trackId, task.errorMessage);
      onDownloadComplete?.call(trackId, false, task.errorMessage);
      notifyListeners();
      return;
    }

    var shouldRemovePending = false;

    logger.i('[AudioCacheManager] Starting download: ${task.trackTitle}');
    task.status = DownloadStatus.downloading;
    task.cancelToken = HttpCancelToken();
    _activeDownloads.add(trackId);
    _coordinator.setProgress(trackId, 0.0);
    notifyListeners();

    if (!await _hasPreferredNetwork()) {
      task.status = DownloadStatus.queued;
      task.progress = 0;
      final delay = const Duration(seconds: 10);
      _retryAfter[trackId] = DateTime.now().add(delay);
      logger.w(
        '[AudioCacheManager] Network unavailable for ${task.trackTitle}; retrying in ${delay.inSeconds}s',
      );
      _activeDownloads.remove(trackId);
      _coordinator.setQueued(trackId);
      notifyListeners();
      Future.delayed(delay, () {
        _retryAfter.remove(trackId);
        _processDownloadQueue();
      });
      return;
    }

    String? tempPartPath;

    try {
      // Resolve video ID and get stream URL
      logger.d('[AudioCacheManager] Resolving video for: ${task.trackTitle}');
      final streamInfo = await pending.resolveAndGetStream();
      final resolvedId = streamInfo.videoId;
      final streamUrl = streamInfo.streamUrl;
      final format = streamInfo.format ?? 'm4a';

      final fileName = _storage.buildSafeCacheFileName(
        _normalizeTrackId(trackId),
        resolvedId,
        extension: format,
      );
      final finalFilePath = '${_storage.cacheDirectory!.path}/$fileName';
      tempPartPath = '$finalFilePath.part';

      final notificationId = trackId.hashCode;
      if (!isMobilePlatform) {
        DesktopNotificationCenter.instance.showProgress(
          id: notificationId,
          title: task.trackTitle,
          body: '${task.artistName} • 0%',
          progress: 0,
          maxProgress: 100,
        );
      }

      final sourceUri = Uri.tryParse(streamUrl);
      final isLocalSource = sourceUri != null && sourceUri.scheme == 'file';

      if (isLocalSource) {
        final localPath = sourceUri.toFilePath();
        final sourceFile = File(localPath);
        if (!await sourceFile.exists()) {
          throw Exception('Resolved local source file not found');
        }
        await sourceFile.copy(tempPartPath);
        task.progress = 1.0;
        _coordinator.setProgress(trackId, 1.0);
        onDownloadProgress?.call(trackId, 1.0);
      } else {
        final progressClock = Stopwatch()..start();
        var lastEmitMs = 0;
        var lastEmittedProgress = 0.0;
        var lastNotifiedPercent = 0;

        await _downloadFileWithProgress(
          url: streamUrl,
          destinationPath: tempPartPath,
          cancelToken: task.cancelToken,
          headers: {
            'User-Agent': YouTubeCartridge.userAgentForPlatform(),
            ...?pending.requestHeaders,
            ...?streamInfo.headers,
          },
          onReceiveProgress: (received, total) {
            if (total > 0) {
              final progress = received / total;
              task.progress = progress;
              final nowMs = progressClock.elapsedMilliseconds;
              final shouldEmit =
                  received >= total ||
                  (progress - lastEmittedProgress) >= 0.01 ||
                  (nowMs - lastEmitMs) >= 100;
              if (shouldEmit) {
                lastEmitMs = nowMs;
                lastEmittedProgress = progress;
                // Update ONLY the granular track coordinator so visible track rows don't storm
                _coordinator.setProgress(trackId, progress);
                onDownloadProgress?.call(trackId, progress);
              }

              // Update desktop notification strictly once per 5% bucket
              if (!isMobilePlatform) {
                final bucket = ((progress * 100).floor() ~/ 5) * 5;
                if (bucket > lastNotifiedPercent) {
                  lastNotifiedPercent = bucket;
                  DesktopNotificationCenter.instance.showProgress(
                    id: notificationId,
                    title: task.trackTitle,
                    body: '${task.artistName} • $bucket%',
                    progress: bucket,
                    maxProgress: 100,
                  );
                }
              }
            }
          },
        );
      }

      // Atomically register completed file into storage (fires _handleStorageChanged)
      final entry = await _storage.registerCompletedDownload(
        trackId: trackId,
        videoId: resolvedId,
        tempPartPath: tempPartPath,
        finalFilePath: finalFilePath,
        trackTitle: task.trackTitle,
        artistName: task.artistName,
        isUserDownload: task.isUserDownload,
        qualityInfo: streamInfo.qualityInfo,
      );

      task.status = DownloadStatus.completed;
      task.progress = 1.0;
      _downloadQueue.remove(trackId);
      _coordinator.setCompleted(trackId);

      onDownloadComplete?.call(trackId, true, null);

      if (!isMobilePlatform) {
        DesktopNotificationCenter.instance.showComplete(
          id: notificationId,
          title: 'Download complete',
          body: '${task.trackTitle} • ${task.artistName}',
        );
      }

      logger.i(
        '[AudioCacheManager] Downloaded: ${task.trackTitle} (${(entry.fileSize / 1024 / 1024).toStringAsFixed(1)}MB)',
      );
      shouldRemovePending = true;
      _retryAfter.remove(trackId);
    } catch (e) {
      final notificationId = trackId.hashCode;
      if (!isMobilePlatform) {
        DesktopNotificationCenter.instance.dismiss(notificationId);
      }

      // Clean up partial file on failure
      if (tempPartPath != null) {
        try {
          final tempFile = File(tempPartPath);
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } catch (_) {}
      }

      if (e is HttpCancelledException) {
        task.status = DownloadStatus.cancelled;
        _downloadQueue.remove(trackId);
        _coordinator.setRemoved(trackId);
        logger.i('[AudioCacheManager] Download cancelled: ${task.trackTitle}');
        shouldRemovePending = true;
        _retryAfter.remove(trackId);
      } else {
        task.retryCount++;
        if (task.retryCount < 3) {
          task.status = DownloadStatus.queued;
          task.progress = 0;
          _coordinator.setQueued(trackId);
          final delay = Duration(seconds: task.retryCount * 2);
          _retryAfter[trackId] = DateTime.now().add(delay);
          logger.w(
            '[AudioCacheManager] Retry ${task.retryCount}/3 for ${task.trackTitle} in ${delay.inSeconds}s',
          );
          Future.delayed(delay, () {
            _retryAfter.remove(trackId);
            _processDownloadQueue();
          });
        } else {
          task.status = DownloadStatus.failed;
          task.errorMessage = e.toString();
          _downloadQueue.remove(trackId);
          _coordinator.setFailed(trackId, e.toString());
          logger.e(
            '[AudioCacheManager] Download failed: ${task.trackTitle}',
            error: e,
          );
          onDownloadComplete?.call(trackId, false, e.toString());
          shouldRemovePending = true;
          _retryAfter.remove(trackId);
        }
      }
    } finally {
      _activeDownloads.remove(trackId);
      if (shouldRemovePending) {
        _pendingDownloads.remove(trackId);
        _downloadQueue.remove(trackId);
      }
      notifyListeners();
      _processDownloadQueue();
    }
  }

  void cancelDownload(String trackId) {
    final key = _normalizeTrackId(trackId);
    final task = _downloadQueue[key];
    if (task != null) {
      logger.i('[AudioCacheManager] Cancelling download: ${task.trackTitle}');
      task.cancelToken?.cancel();
      _downloadQueue.remove(key);
      _pendingDownloads.remove(key);
      _retryAfter.remove(key);
      _activeDownloads.remove(key);
      _coordinator.setRemoved(key);
      if (!isMobilePlatform) {
        DesktopNotificationCenter.instance.dismiss(key.hashCode);
      }
      notifyListeners();
    }
  }

  void cancelAllDownloads() {
    for (final task in _downloadQueue.values) {
      task.cancelToken?.cancel();
      _coordinator.setRemoved(task.trackId);
      if (!isMobilePlatform) {
        DesktopNotificationCenter.instance.dismiss(task.trackId.hashCode);
      }
    }
    _downloadQueue.clear();
    _pendingDownloads.clear();
    _retryAfter.clear();
    _activeDownloads.clear();
    notifyListeners();
  }

  bool isDownloading(String trackId) {
    final key = _normalizeTrackId(trackId);
    final task = _downloadQueue[key];
    return task != null &&
        (task.status == DownloadStatus.queued ||
            task.status == DownloadStatus.downloading);
  }

  double? getDownloadProgress(String trackId) {
    final key = _normalizeTrackId(trackId);
    return _downloadQueue[key]?.progress;
  }

  DownloadStatus? getDownloadStatus(String trackId) {
    final key = _normalizeTrackId(trackId);
    return _downloadQueue[key]?.status;
  }

  Future<void> removeFromCache(String trackId) async {
    final key = _normalizeTrackId(trackId);
    await _storage.removeEntry(key);
    _coordinator.setRemoved(key);
  }

  /// Clear all cache entries
  Future<void> clearCache() async {
    cancelAllDownloads();
    await _storage.clearAll();
  }

  /// Clear only auto-cached entries
  Future<void> clearAutoCache() async {
    await _storage.clearAutoCache();
  }

  /// Clear only user downloads
  Future<void> clearUserDownloads() async {
    await _storage.clearUserDownloads();
  }

  // Settings
  Future<void> setMaxCacheSize(int sizeBytes) async {
    await _storage.setMaxCacheSizeBytes(sizeBytes);
  }

  Future<void> setMaxConcurrentDownloads(int count) async {
    _maxConcurrentDownloads = count.clamp(1, 5);
    await _saveSettings();
    _processDownloadQueue();
    notifyListeners();
  }

  Future<void> setPreCacheCount(int count) async {
    _preCacheCount = count.clamp(0, 5);
    await _saveSettings();
    notifyListeners();
  }

  Future<void> setPreDownloadCount(int count) => setPreCacheCount(count);

  Future<void> setWifiOnlyDownloads(bool value) async {
    _wifiOnlyDownloads = value;
    await _saveSettings();
    if (!value || _isOnWifi) {
      _processDownloadQueue();
    }
    notifyListeners();
  }

  Future<void> setAutoCacheEnabled(bool value) async {
    _autoCacheEnabled = value;
    await _saveSettings();
    notifyListeners();
  }

  Future<void> setNetworkOnlyMode(bool value) async {
    _networkOnlyMode = value;
    await _saveSettings();
    if (value) {
      cancelAllDownloads();
    }
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _maxConcurrentDownloads = prefs.getInt('cache_max_concurrent') ?? 2;
      _preCacheCount = prefs.getInt('cache_pre_cache') ??
          prefs.getInt('cache_pre_download') ??
          1;
      _wifiOnlyDownloads = prefs.getBool('cache_wifi_only') ?? true;
      _autoCacheEnabled = prefs.getBool('cache_auto_cache') ?? true;
      _networkOnlyMode = prefs.getBool('cache_network_only') ?? false;
    } catch (e) {
      logger.e('[AudioCacheManager] Error loading settings', error: e);
    }
  }

  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('cache_max_concurrent', _maxConcurrentDownloads);
      await prefs.setInt('cache_pre_cache', _preCacheCount);
      await prefs.setBool('cache_wifi_only', _wifiOnlyDownloads);
      await prefs.setBool('cache_auto_cache', _autoCacheEnabled);
      await prefs.setBool('cache_network_only', _networkOnlyMode);
    } catch (e) {
      logger.e('[AudioCacheManager] Error saving settings', error: e);
    }
  }

  Future<void> _downloadFileWithProgress({
    required String url,
    required String destinationPath,
    required Map<String, String> headers,
    required void Function(int received, int total) onReceiveProgress,
    HttpCancelToken? cancelToken,
  }) async {
    final request = http.Request('GET', Uri.parse(url))
      ..headers.addAll(headers);
    final response = await AppHttpClient.instance.send(
      request,
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 30),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      unawaited(response.stream.listen(null).cancel());
      throw HttpException(
        'Download failed with HTTP ${response.statusCode}',
        uri: Uri.parse(url),
      );
    }

    final total = response.contentLength ?? -1;
    final sink = File(destinationPath).openWrite();
    var received = 0;
    final completer = Completer<void>();
    late final StreamSubscription<List<int>> sub;

    sub = response.stream.listen(
      (chunk) {
        received += chunk.length;
        sink.add(chunk);
        if (total > 0) {
          onReceiveProgress(received, total);
        }
      },
      onError: (Object e, StackTrace st) {
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      cancelOnError: true,
    );

    cancelToken?.onCancel(() {
      unawaited(sub.cancel());
      if (!completer.isCompleted) {
        completer.completeError(HttpCancelledException(cancelToken.reason));
      }
    });

    try {
      await completer.future.timeout(const Duration(minutes: 5));
      await sink.flush();
    } finally {
      await sub.cancel();
      await sink.close();
    }
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    _storage.removeListener(_handleStorageChanged);
    _coordinator.dispose();
    cancelAllDownloads();
    super.dispose();
  }
}

class _PendingDownload {
  final Future<DownloadStreamInfo> Function() resolveAndGetStream;
  final Map<String, String>? requestHeaders;

  _PendingDownload({required this.resolveAndGetStream, this.requestHeaders});
}

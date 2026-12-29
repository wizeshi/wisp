// Copyright © 2026 wizeshi

/// Central network connectivity state service wrapping connectivity_plus
library;

import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:wisp/core/utils/logger.dart';

typedef ReachabilityProbe = Future<bool> Function();

class ConnectivityService {
  ConnectivityService._();

  static final ConnectivityService instance = ConnectivityService._();

  static const Duration _failedProbeCooldown = Duration(seconds: 5);
  static const Duration _probeOverrideLogCooldown = Duration(seconds: 60);

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  bool _isOnline = true;
  List<ConnectivityResult> _lastResults = const [ConnectivityResult.none];
  final ValueNotifier<bool> isOnlineNotifier = ValueNotifier<bool>(true);

  ReachabilityProbe? _reachabilityProbe;
  bool? _mockOnlineOverride;
  Future<bool>? _inFlightProbe;
  DateTime? _lastFailedProbeAt;
  DateTime? _lastProbeOverrideLogAt;
  int _statusGeneration = 0;

  /// Whether internet network connectivity is currently available.
  bool get isOnline => _isOnline;

  /// Latest raw connectivity result interfaces.
  List<ConnectivityResult> get currentResults => List.unmodifiable(_lastResults);

  /// Whether the device is currently on Wi-Fi or Ethernet.
  bool get isOnWifiOrEthernet =>
      _lastResults.contains(ConnectivityResult.wifi) ||
      _lastResults.contains(ConnectivityResult.ethernet);

  /// Stream of online boolean status changes.
  final StreamController<bool> _connectivityStreamController =
      StreamController<bool>.broadcast();
  Stream<bool> get onConnectivityChanged =>
      _connectivityStreamController.stream;

  /// Stream of raw [ConnectivityResult] list changes.
  final StreamController<List<ConnectivityResult>> _resultsStreamController =
      StreamController<List<ConnectivityResult>>.broadcast();
  Stream<List<ConnectivityResult>> get onResultsChanged =>
      _resultsStreamController.stream;
  bool _disposed = false;

  /// Initialize connectivity listeners at app startup.
  Future<void> initialize() async {
    if (_subscription != null) return;

    try {
      final results = await _connectivity.checkConnectivity();
      await _updateStatus(results, forceProbe: true);
    } catch (e) {
      logger.w('[ConnectivityService] Failed initial connectivity check: $e');
      _isOnline = true;
      isOnlineNotifier.value = true;
    }

    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      unawaited(_updateStatus(results));
    });
  }

  Future<bool> _defaultReachabilityProbe() async {
    if (kIsWeb) return false;

    const targets = <(String, int)>[
      ('1.1.1.1', 443),
      ('dns.google', 443),
    ];

    final completer = Completer<bool>();
    var remaining = targets.length;

    for (final (host, port) in targets) {
      unawaited(() async {
        Socket? socket;
        try {
          socket = await Socket.connect(
            host,
            port,
            timeout: const Duration(seconds: 2),
          );
          if (!completer.isCompleted) {
            completer.complete(true);
          }
        } catch (_) {
          // Handled below once all attempts finish.
        } finally {
          socket?.destroy();
          remaining--;
          if (remaining == 0 && !completer.isCompleted) {
            completer.complete(false);
          }
        }
      }());
    }

    return completer.future;
  }

  Future<bool> _probeReachability({bool force = false}) {
    if (!force &&
        _lastFailedProbeAt != null &&
        DateTime.now().difference(_lastFailedProbeAt!) < _failedProbeCooldown) {
      return Future<bool>.value(false);
    }

    final existing = _inFlightProbe;
    if (existing != null) return existing;

    late final Future<bool> future;
    future = () async {
      var ok = false;
      try {
        ok = await (_reachabilityProbe ?? _defaultReachabilityProbe)();
      } catch (_) {
        ok = false;
      } finally {
        if (identical(_inFlightProbe, future)) {
          _inFlightProbe = null;
        }
      }
      _lastFailedProbeAt = ok ? null : DateTime.now();
      return ok;
    }();
    _inFlightProbe = future;
    return future;
  }

  Future<void> _updateStatus(
    List<ConnectivityResult> results, {
    bool forceProbe = false,
  }) async {
    final gen = ++_statusGeneration;

    _lastResults = List<ConnectivityResult>.from(results);
    if (!_disposed && !_resultsStreamController.isClosed) {
      _resultsStreamController.add(_lastResults);
    }

    if (_mockOnlineOverride != null) return;

    final platformOnline =
        results.isNotEmpty &&
        !results.every((r) => r == ConnectivityResult.none);
    if (platformOnline) {
      _lastFailedProbeAt = null;
      _applyOnlineState(true, results);
      return;
    }

    final reachable = await _probeReachability(force: forceProbe);
    if (gen != _statusGeneration || _disposed || _mockOnlineOverride != null) {
      return;
    }

    if (reachable) {
      final now = DateTime.now();
      if (_lastProbeOverrideLogAt == null ||
          now.difference(_lastProbeOverrideLogAt!) >=
              _probeOverrideLogCooldown) {
        _lastProbeOverrideLogAt = now;
        logger.w(
          '[ConnectivityService] OS reported offline ($results) but reachability probe succeeded; treating as online',
        );
      }
      _applyOnlineState(true, results, reason: 'probe');
    } else {
      _applyOnlineState(false, results);
    }
  }

  void _applyOnlineState(
    bool online,
    List<ConnectivityResult> results, {
    String? reason,
  }) {
    if (_isOnline != online) {
      _isOnline = online;
      isOnlineNotifier.value = online;
      if (!_disposed && !_connectivityStreamController.isClosed) {
        _connectivityStreamController.add(online);
      }
      logger.i(
        '[ConnectivityService] Connectivity changed: ${online ? 'online' : 'offline'} ($results${reason != null ? ', via $reason' : ''})',
      );
    }
  }

  /// Perform an active check returning raw [ConnectivityResult] entries.
  Future<List<ConnectivityResult>> checkConnectivity({
    bool forceProbe = false,
  }) async {
    if (_mockOnlineOverride != null) return _lastResults;
    try {
      final results = await _connectivity.checkConnectivity();
      await _updateStatus(results, forceProbe: forceProbe);
      return _lastResults;
    } catch (e) {
      logger.w('[ConnectivityService] checkConnectivity failed: $e');
      return _lastResults;
    }
  }

  /// Perform an active connectivity check.
  Future<bool> checkOnline({bool forceProbe = false}) async {
    if (_mockOnlineOverride != null) return _mockOnlineOverride!;
    await checkConnectivity(forceProbe: forceProbe);
    return _isOnline;
  }

  @visibleForTesting
  void setMockOnline(bool online) {
    _mockOnlineOverride = online;
    _statusGeneration++;
    _lastFailedProbeAt = null;
    _lastResults = online
        ? const [ConnectivityResult.wifi]
        : const [ConnectivityResult.none];
    if (!_disposed && !_resultsStreamController.isClosed) {
      _resultsStreamController.add(_lastResults);
    }
    _isOnline = online;
    isOnlineNotifier.value = online;
    if (!_disposed && !_connectivityStreamController.isClosed) {
      _connectivityStreamController.add(online);
    }
  }

  @visibleForTesting
  void resetForTesting({ReachabilityProbe? probe}) {
    _mockOnlineOverride = null;
    _reachabilityProbe = probe;
    _inFlightProbe = null;
    _lastFailedProbeAt = null;
    _lastProbeOverrideLogAt = null;
    _statusGeneration = 0;
    _isOnline = true;
    isOnlineNotifier.value = true;
    _lastResults = const [ConnectivityResult.none];
  }

  @visibleForTesting
  Future<bool> applyPlatformResultsForTesting(
    List<ConnectivityResult> results, {
    bool forceProbe = false,
  }) async {
    await _updateStatus(results, forceProbe: forceProbe);
    return _isOnline;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _subscription?.cancel();
    _subscription = null;
    _connectivityStreamController.close();
    _resultsStreamController.close();
  }
}

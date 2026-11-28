// Copyright © 2026 wizeshi

/// Central network connectivity state service wrapping connectivity_plus
library;

import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:wisp/core/utils/logger.dart';

class ConnectivityService {
  ConnectivityService._();

  static final ConnectivityService instance = ConnectivityService._();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  bool _isOnline = true;
  List<ConnectivityResult> _lastResults = const [ConnectivityResult.none];
  final ValueNotifier<bool> isOnlineNotifier = ValueNotifier<bool>(true);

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
      _updateStatus(results);
    } catch (e) {
      logger.w('[ConnectivityService] Failed initial connectivity check: $e');
      _isOnline = true;
      isOnlineNotifier.value = true;
    }

    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      _updateStatus(results);
    });
  }

  void _updateStatus(List<ConnectivityResult> results) {
    _lastResults = List<ConnectivityResult>.from(results);
    if (!_disposed && !_resultsStreamController.isClosed) {
      _resultsStreamController.add(_lastResults);
    }

    final online =
        results.isNotEmpty &&
        !results.every((r) => r == ConnectivityResult.none);
    if (_isOnline != online) {
      _isOnline = online;
      isOnlineNotifier.value = online;
      if (!_disposed && !_connectivityStreamController.isClosed) {
        _connectivityStreamController.add(online);
      }
      logger.d(
        '[ConnectivityService] Connectivity changed: ${online ? 'online' : 'offline'} ($results)',
      );
    }
  }

  /// Perform an active check returning raw [ConnectivityResult] entries.
  Future<List<ConnectivityResult>> checkConnectivity() async {
    try {
      final results = await _connectivity.checkConnectivity();
      _updateStatus(results);
      return _lastResults;
    } catch (e) {
      logger.w('[ConnectivityService] checkConnectivity failed: $e');
      return _lastResults;
    }
  }

  /// Perform an active connectivity check.
  Future<bool> checkOnline() async {
    await checkConnectivity();
    return _isOnline;
  }

  @visibleForTesting
  void setMockOnline(bool online) {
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

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _subscription?.cancel();
    _subscription = null;
    _connectivityStreamController.close();
    _resultsStreamController.close();
  }
}

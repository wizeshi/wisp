import 'dart:async';

/// Tracks in-flight RPC requests against a long-running JVM daemon process and
/// triggers an idle shutdown after [idleTimeout] with no active requests.
class JvmDaemonIdleTracker {
  static const Duration defaultIdleTimeout = Duration(minutes: 3);

  final Duration idleTimeout;
  final bool Function() _isRunning;
  final Future<void> Function() _onIdleShutdown;

  int _inFlight = 0;
  Timer? _idleTimer;

  JvmDaemonIdleTracker({
    this.idleTimeout = defaultIdleTimeout,
    required bool Function() isRunning,
    required Future<void> Function() onIdleShutdown,
  })  : _isRunning = isRunning,
        _onIdleShutdown = onIdleShutdown;

  /// Number of currently executing tracked requests.
  int get inFlightCount => _inFlight;

  /// Whether an idle shutdown timer is currently armed.
  bool get isIdleTimerActive => _idleTimer?.isActive ?? false;

  /// Runs [action] while keeping the idle shutdown timer suppressed. When the
  /// last in-flight request completes and the daemon is still running, arms the
  /// idle shutdown timer.
  Future<T> runTracked<T>(Future<T> Function() action) async {
    cancel();
    _inFlight++;
    try {
      return await action();
    } finally {
      if (_inFlight > 0) {
        _inFlight--;
      }
      scheduleIfIdle();
    }
  }

  /// Arms or resets the idle shutdown timer if no requests are in flight and
  /// the daemon is running.
  void scheduleIfIdle() {
    cancel();
    if (_inFlight > 0 || !_isRunning()) return;
    _idleTimer = Timer(idleTimeout, () {
      _idleTimer = null;
      if (_inFlight == 0 && _isRunning()) {
        unawaited(_onIdleShutdown());
      }
    });
  }

  /// Cancels any pending idle shutdown timer.
  void cancel() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }
}

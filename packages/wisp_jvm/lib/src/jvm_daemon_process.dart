import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:wisp_jvm/src/windows_job_object.dart';

/// Base wrapper for a long-running Java daemon child process.
class JvmDaemonProcess {
  static final Set<JvmDaemonProcess> _active = <JvmDaemonProcess>{};

  @visibleForTesting
  static int get activeCount => _active.length;

  /// Shuts down every currently tracked JVM daemon process.
  static Future<void> shutdownAll({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final daemons = _active.toList();
    await Future.wait(
      daemons.map((d) => d.shutdown(timeout: timeout).catchError((_) {})),
    );
  }

  final Process _process;
  final StreamController<String> _stdoutLines = StreamController<String>.broadcast();
  final StreamController<String> _stderrLines = StreamController<String>.broadcast();
  late final StreamSubscription<String> _stdoutSub;
  late final StreamSubscription<String> _stderrSub;
  bool _isTerminated = false;
  Future<void>? _shutdownFuture;

  JvmDaemonProcess(this._process, {bool bindToParentLifecycle = true}) {
    _active.add(this);
    if (bindToParentLifecycle && Platform.isWindows) {
      WindowsProcessJobObject.instance.attachPid(_process.pid);
    }

    _stdoutSub = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      _stdoutLines.add,
      onError: _stdoutLines.addError,
      onDone: () => _stdoutLines.close(),
    );

    _stderrSub = _process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      _stderrLines.add,
      onError: _stderrLines.addError,
      onDone: () => _stderrLines.close(),
    );

    unawaited(_process.exitCode.then((_) {
      _isTerminated = true;
      _active.remove(this);
    }));
  }

  Process get process => _process;
  Stream<String> get stdoutLines => _stdoutLines.stream;
  Stream<String> get stderrLines => _stderrLines.stream;
  Future<int> get exitCode => _process.exitCode;
  bool get isRunning => !_isTerminated;

  void writeLine(String line) {
    if (_isTerminated) {
      throw StateError('Cannot write to terminated JVM daemon process');
    }
    _process.stdin.writeln(line);
  }

  Future<void> shutdown({Duration timeout = const Duration(seconds: 3)}) {
    if (_isTerminated) {
      _active.remove(this);
      return Future<void>.value();
    }
    final existing = _shutdownFuture;
    if (existing != null) {
      return existing;
    }
    final future = _performShutdown(timeout);
    _shutdownFuture = future;
    return future;
  }

  Future<void> _performShutdown(Duration timeout) async {
    try {
      try {
        unawaited(_process.stdin.close().catchError((_) {}));
      } catch (_) {}

      try {
        _process.kill(ProcessSignal.sigterm);
      } catch (_) {
        try {
          _process.kill();
        } catch (_) {}
      }

      try {
        await _process.exitCode.timeout(timeout);
      } catch (_) {
        try {
          _process.kill(ProcessSignal.sigkill);
        } catch (_) {
          try {
            _process.kill();
          } catch (_) {}
        }
        try {
          await _process.exitCode.timeout(const Duration(seconds: 1));
        } catch (_) {}
      }
    } finally {
      _isTerminated = true;
      _active.remove(this);
      await _stdoutSub.cancel();
      await _stderrSub.cancel();
      if (!_stdoutLines.isClosed) await _stdoutLines.close();
      if (!_stderrLines.isClosed) await _stderrLines.close();
    }
  }
}


/// Manages the long-running NewPipeExtractor Java daemon
/// used to resolve YouTube stream URLs on desktop.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:wisp_jvm/wisp_jvm.dart';

typedef NewPipeProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments,
);

class NewPipeDaemonException implements Exception {
  final String message;
  NewPipeDaemonException(this.message);

  @override
  String toString() => 'NewPipeDaemonException: $message';
}

/// Owns a single instance of the NewPipeExtractor daemon process and
/// multiplexes concurrent stream-URL requests over its line-delimited JSON
/// stdin/stdout protocol via [JvmDaemonProcess].
///
/// Safe to call `getStreamUrl` concurrently from multiple call sites: each
/// call gets its own request id, and responses are routed back to the
/// caller that made the matching request regardless of completion order.
class NewPipeDaemonManager {
  NewPipeDaemonManager._internal({
    NewPipeProcessStarter? processStarter,
    Future<String> Function()? javaExecutableResolver,
    Future<String> Function()? jarPathResolver,
    Duration idleTimeout = JvmDaemonIdleTracker.defaultIdleTimeout,
  })  : _processStarter = processStarter ?? Process.start,
        _bindDaemonToParentLifecycle = processStarter == null,
        _javaExecutableResolver =
            javaExecutableResolver ?? JvmRuntimeManager.instance.getJavaExecutablePath,
        _jarPathResolver = jarPathResolver ?? _defaultJarPath,
        _idleTimeout = idleTimeout;

  @visibleForTesting
  factory NewPipeDaemonManager.forTesting({
    NewPipeProcessStarter? processStarter,
    Future<String> Function()? javaExecutableResolver,
    Future<String> Function()? jarPathResolver,
    Duration idleTimeout = JvmDaemonIdleTracker.defaultIdleTimeout,
  }) {
    return NewPipeDaemonManager._internal(
      processStarter: processStarter,
      javaExecutableResolver: javaExecutableResolver,
      jarPathResolver: jarPathResolver,
      idleTimeout: idleTimeout,
    );
  }

  static final NewPipeDaemonManager instance = NewPipeDaemonManager._internal();

  static const List<String> defaultJvmArgs = [
    '-Xmx128m',
    '-XX:+UseSerialGC',
    '-XX:MaxHeapFreeRatio=30',
    '-XX:MinHeapFreeRatio=10',
    '-Djava.net.preferIPv6Addresses=true',
  ];

  final NewPipeProcessStarter _processStarter;
  final bool _bindDaemonToParentLifecycle;
  final Future<String> Function() _javaExecutableResolver;
  final Future<String> Function() _jarPathResolver;
  final Duration _idleTimeout;

  late final JvmDaemonIdleTracker _idleTracker = JvmDaemonIdleTracker(
    idleTimeout: _idleTimeout,
    isRunning: () => isRunning,
    onIdleShutdown: shutdown,
  );

  JvmDaemonProcess? _daemon;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  int _idCounter = 0;
  Completer<void>? _starting;

  bool get isRunning => _daemon?.isRunning ?? false;

  static Future<String> _defaultJarPath() async {
    final supportDir = await WispSupportDirectory().get();
    return p.join(supportDir.path, 'newpipe', 'newpipestreamextractor.jar');
  }

  Future<String> _javaExecutable() async {
    return _javaExecutableResolver();
  }

  Future<String> _jarPath() => _jarPathResolver();

  /// Starts the daemon if it isn't already running. Concurrent callers block
  /// until startup is complete or fails.
  Future<void> _ensureStarted() async {
    if (_daemon != null && _daemon!.isRunning) return;

    final existing = _starting;
    if (existing != null) {
      return existing.future;
    }

    final starting = Completer<void>();
    starting.future.ignore();
    _starting = starting;

    try {
      final javaExec = await _javaExecutable();
      final jar = await _jarPath();

      if (!identical(_starting, starting)) {
        throw NewPipeDaemonException('NewPipe daemon shut down during startup');
      }

      final process = await _processStarter(
        javaExec,
        [...defaultJvmArgs, '-jar', jar],
      );

      final daemon = JvmDaemonProcess(
        process,
        bindToParentLifecycle: _bindDaemonToParentLifecycle,
      );
      if (!identical(_starting, starting)) {
        await daemon.shutdown(timeout: const Duration(seconds: 2));
        throw NewPipeDaemonException('NewPipe daemon shut down during startup');
      }
      _daemon = daemon;

      // Process stdout line-by-line
      _stdoutSub = daemon.stdoutLines.listen((line) {
        try {
          final response = json.decode(line) as Map<String, dynamic>;
          final id = response['id']?.toString();
          final completer = id != null ? _pending.remove(id) : null;
          if (completer != null && !completer.isCompleted) {
            completer.complete(response);
          }
        } catch (e) {
          // Ignore parse errors; lines might be debug output
        }
      });

      // Consume stderr stream cleanly
      _stderrSub = daemon.stderrLines.listen((line) {
        // Optionally log: print('[NewPipe Daemon] $line');
      });

      // Clean up on exit
      unawaited(daemon.exitCode.then((_) {
        if (identical(_daemon, daemon)) {
          _idleTracker.cancel();
          _daemon = null;
          unawaited(_stdoutSub?.cancel());
          _stdoutSub = null;
          unawaited(_stderrSub?.cancel());
          _stderrSub = null;
          for (final completer in _pending.values) {
            if (!completer.isCompleted) {
              completer.completeError(
                NewPipeDaemonException('NewPipe daemon exited unexpectedly'),
              );
            }
          }
          _pending.clear();
        }
        if (identical(_starting, starting)) {
          _starting = null;
        }
      }));

      if (!starting.isCompleted) {
        starting.complete();
      }
      if (identical(_starting, starting)) {
        _starting = null;
      }
    } catch (e, st) {
      if (!starting.isCompleted) {
        starting.completeError(e, st);
      }
      if (identical(_starting, starting)) {
        _starting = null;
      }
      rethrow;
    }
  }

  /// Requests a stream URL from the daemon. Each request gets a unique ID
  /// and the response is matched back by that ID, so concurrent requests
  /// are safe. If the daemon is not running, it is started.
  Future<String> getStreamUrl(
    String videoId, {
    Duration timeout = const Duration(seconds: 20),
  }) {
    return _idleTracker.runTracked(() async {
      await _ensureStarted();

      final daemon = _daemon;
      if (daemon == null || !daemon.isRunning) {
        throw NewPipeDaemonException('daemon failed to start');
      }

      final id = '${DateTime.now().microsecondsSinceEpoch}-${_idCounter++}';
      final completer = Completer<Map<String, dynamic>>();
      _pending[id] = completer;

      final url = 'https://www.youtube.com/watch?v=$videoId';
      final requestLine = json.encode({'id': id, 'url': url});

      try {
        daemon.writeLine(requestLine);
      } catch (e) {
        _pending.remove(id);
        throw NewPipeDaemonException('failed to write request to daemon: $e');
      }

      final response = await completer.future.timeout(
        timeout,
        onTimeout: () {
          _pending.remove(id);
          throw NewPipeDaemonException(
            'daemon timed out after $timeout for video $videoId',
          );
        },
      );

      if (response['error'] != null) {
        throw NewPipeDaemonException(
          'daemon error for video $videoId: ${response['error']}',
        );
      }

      final audioUrl = response['url'] as String?;
      if (audioUrl == null || audioUrl.isEmpty) {
        throw NewPipeDaemonException(
          'daemon returned no stream URL for video $videoId',
        );
      }

      return audioUrl;
    });
  }

  /// Shuts down the running daemon process, if any. Safe to call when already stopped.
  Future<void> shutdown() async {
    _idleTracker.cancel();
    final pendingStartup = _starting;
    _starting = null;
    if (pendingStartup != null && !pendingStartup.isCompleted) {
      pendingStartup.completeError(
        NewPipeDaemonException('NewPipe daemon shut down during startup'),
      );
    }

    final daemon = _daemon;
    _daemon = null;

    await _stdoutSub?.cancel();
    _stdoutSub = null;
    await _stderrSub?.cancel();
    _stderrSub = null;

    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          NewPipeDaemonException('NewPipe daemon shut down'),
        );
      }
    }
    _pending.clear();

    if (daemon == null) return;
    await daemon.shutdown(timeout: const Duration(seconds: 1));
  }
}

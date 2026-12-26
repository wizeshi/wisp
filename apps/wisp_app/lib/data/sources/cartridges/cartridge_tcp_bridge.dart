// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Service-agnostic TCP socket registry exposed to sandboxed JS cartridges
/// declaring the `"tcp"` permission in `manifest.json`.
class CartridgeTcpBridge {
  static const int maxSocketsPerOwner = 4;
  static const int maxReadBytes = 4 * 1024 * 1024;
  static const Duration maxSocketLifetime = Duration(seconds: 60);

  int _nextSocketId = 1;
  final Map<int, _ManagedTcpSocket> _sockets = {};

  Future<int> connect({
    required String ownerKey,
    required String host,
    required int port,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final trimmedHost = host.trim();
    if (trimmedHost.isEmpty) {
      throw ArgumentError.value(host, 'host', 'must not be empty');
    }
    if (port < 1 || port > 65535) {
      throw RangeError.range(port, 1, 65535, 'port');
    }

    var openForOwner = 0;
    for (final s in _sockets.values) {
      if (s.ownerKey == ownerKey && !s.closed) {
        openForOwner++;
      }
    }
    if (openForOwner >= maxSocketsPerOwner) {
      throw StateError(
        'TCP socket limit reached for cartridge "$ownerKey" (max $maxSocketsPerOwner)',
      );
    }

    final socket = await Socket.connect(trimmedHost, port, timeout: timeout);
    final id = _nextSocketId++;
    final managed = _ManagedTcpSocket(
      id: id,
      ownerKey: ownerKey,
      socket: socket,
      onDisposed: () => _sockets.remove(id),
      lifetime: maxSocketLifetime,
    );
    _sockets[id] = managed;
    return id;
  }

  Future<void> write({
    required String ownerKey,
    required int socketId,
    required Uint8List bytes,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final managed = _requireOwnedOpenSocket(ownerKey, socketId);
    managed.socket.add(bytes);
    await managed.socket.flush().timeout(timeout);
  }

  Future<Uint8List> readExact({
    required String ownerKey,
    required int socketId,
    required int length,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (length < 0 || length > maxReadBytes) {
      throw RangeError.range(length, 0, maxReadBytes, 'length');
    }
    final managed = _requireOwnedOpenSocket(ownerKey, socketId);
    return managed.readExact(length, timeout: timeout);
  }

  void close({required String ownerKey, required int socketId}) {
    final managed = _sockets[socketId];
    if (managed == null) return;
    if (managed.ownerKey != ownerKey) {
      throw StateError('Permission denied: socket $socketId belongs to another cartridge');
    }
    _sockets.remove(socketId);
    managed.close();
  }

  void closeAllForOwner(String ownerKey) {
    final ids = _sockets.entries
        .where((e) => e.value.ownerKey == ownerKey)
        .map((e) => e.key)
        .toList(growable: false);
    for (final id in ids) {
      _sockets.remove(id)?.close();
    }
  }

  void closeAll() {
    final all = _sockets.values.toList(growable: false);
    _sockets.clear();
    for (final managed in all) {
      managed.close();
    }
  }

  _ManagedTcpSocket _requireOwnedOpenSocket(String ownerKey, int socketId) {
    final managed = _sockets[socketId];
    if (managed == null) {
      throw SocketException('TCP socket $socketId not found or already closed');
    }
    if (managed.ownerKey != ownerKey) {
      throw StateError('Permission denied: socket $socketId belongs to another cartridge');
    }
    if (managed.closed) {
      _sockets.remove(socketId);
      throw SocketException('TCP socket $socketId is closed');
    }
    return managed;
  }
}

class _ManagedTcpSocket {
  final int id;
  final String ownerKey;
  final Socket socket;
  final void Function() onDisposed;
  final List<int> _incomingBuffer = [];
  Completer<void>? _dataNotifier;
  Object? _lastError;
  bool _closed = false;
  late final StreamSubscription<List<int>> _sub;
  late final Timer _lifetimeTimer;

  bool get closed => _closed;

  _ManagedTcpSocket({
    required this.id,
    required this.ownerKey,
    required this.socket,
    required this.onDisposed,
    required Duration lifetime,
  }) {
    _lifetimeTimer = Timer(lifetime, () {
      onDisposed();
      close();
    });

    _sub = socket.listen(
      (chunk) {
        if (_closed) return;
        if (_incomingBuffer.length + chunk.length >
            CartridgeTcpBridge.maxReadBytes) {
          _lastError = const SocketException('TCP receive buffer limit exceeded');
          final notifier = _dataNotifier;
          _dataNotifier = null;
          if (notifier != null && !notifier.isCompleted) {
            notifier.completeError(_lastError!);
          }
          onDisposed();
          close();
          return;
        }
        _incomingBuffer.addAll(chunk);
        final notifier = _dataNotifier;
        _dataNotifier = null;
        if (notifier != null && !notifier.isCompleted) {
          notifier.complete();
        }
      },
      onError: (Object error) {
        _lastError = error;
        final notifier = _dataNotifier;
        _dataNotifier = null;
        if (notifier != null && !notifier.isCompleted) {
          notifier.completeError(error);
        }
      },
      onDone: () {
        _closed = true;
        onDisposed();
        final notifier = _dataNotifier;
        _dataNotifier = null;
        if (notifier != null && !notifier.isCompleted) {
          notifier.complete();
        }
      },
    );
  }

  Future<Uint8List> readExact(
    int length, {
    required Duration timeout,
  }) async {
    if (length == 0) return Uint8List(0);
    final deadline = DateTime.now().add(timeout);
    while (_incomingBuffer.length < length) {
      if (_lastError != null) {
        final err = _lastError!;
        _lastError = null;
        throw err;
      }
      if (_closed) {
        throw const SocketException('TCP connection closed while reading');
      }
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('TCP readExact timed out', timeout);
      }
      final notifier = Completer<void>();
      _dataNotifier = notifier;
      await notifier.future.timeout(remaining);
    }
    final result = Uint8List.fromList(_incomingBuffer.sublist(0, length));
    _incomingBuffer.removeRange(0, length);
    return result;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _lifetimeTimer.cancel();
    final notifier = _dataNotifier;
    _dataNotifier = null;
    if (notifier != null && !notifier.isCompleted) {
      notifier.complete();
    }
    try {
      unawaited(_sub.cancel());
    } catch (_) {}
    try {
      socket.destroy();
    } catch (_) {}
  }
}

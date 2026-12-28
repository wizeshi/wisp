// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Service-agnostic WebSocket registry exposed to sandboxed JS cartridges
/// declaring the `"websocket"` permission in `manifest.json`.
///
/// Unlike [CartridgeTcpBridge], WebSockets are long-lived control channels
/// (e.g. Dealer / push streams) so they have no 60-second lifetime cap.
class CartridgeWebSocketBridge {
  static const int maxSocketsPerOwner = 2;
  static const int maxMessageBytes = 4 * 1024 * 1024;
  static const Duration defaultPingInterval = Duration(seconds: 20);

  int _nextSocketId = 1;
  final Map<int, _ManagedWebSocket> _sockets = {};

  Future<int> connect({
    required String ownerKey,
    required String url,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    void Function(int wsId)? onConnected,
    required void Function(int wsId, Map<String, dynamic> event) onEvent,
  }) async {
    final trimmedUrl = url.trim();
    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null ||
        (uri.scheme != 'ws' && uri.scheme != 'wss') ||
        uri.host.isEmpty) {
      throw ArgumentError.value(
        url,
        'url',
        'must be a valid ws:// or wss:// URL',
      );
    }

    var openForOwner = 0;
    for (final s in _sockets.values) {
      if (s.ownerKey == ownerKey && !s.closed) {
        openForOwner++;
      }
    }
    if (openForOwner >= maxSocketsPerOwner) {
      throw StateError(
        'WebSocket limit reached for cartridge "$ownerKey" (max $maxSocketsPerOwner)',
      );
    }

    final socket = await WebSocket.connect(
      trimmedUrl,
      headers: headers.isEmpty ? null : headers,
    ).timeout(timeout);
    socket.pingInterval = defaultPingInterval;

    final id = _nextSocketId++;
    final managed = _ManagedWebSocket(
      id: id,
      ownerKey: ownerKey,
      socket: socket,
      onEvent: (event) => onEvent(id, event),
      onDisposed: () => _sockets.remove(id),
    );
    _sockets[id] = managed;
    onConnected?.call(id);
    managed.startListening();
    return id;
  }

  void send({
    required String ownerKey,
    required int wsId,
    String? data,
    Uint8List? bytes,
  }) {
    final managed = _requireOwnedOpenSocket(ownerKey, wsId);
    if (bytes != null) {
      if (bytes.length > maxMessageBytes) {
        throw RangeError.range(bytes.length, 0, maxMessageBytes, 'bytes.length');
      }
      managed.socket.add(bytes);
    } else {
      final text = data ?? '';
      if (utf8.encode(text).length > maxMessageBytes) {
        throw RangeError.range(text.length, 0, maxMessageBytes, 'data.length');
      }
      managed.socket.add(text);
    }
  }

  void close({
    required String ownerKey,
    required int wsId,
    int? code,
    String? reason,
  }) {
    final managed = _sockets[wsId];
    if (managed == null) return;
    if (managed.ownerKey != ownerKey) {
      throw StateError(
        'Permission denied: WebSocket $wsId belongs to another cartridge',
      );
    }
    _sockets.remove(wsId);
    managed.close(code: code, reason: reason);
  }

  void closeAllForOwner(String ownerKey) {
    final ids = _sockets.entries
        .where((e) => e.value.ownerKey == ownerKey)
        .map((e) => e.key)
        .toList(growable: false);
    for (final id in ids) {
      _sockets.remove(id)?.close(code: WebSocketStatus.normalClosure);
    }
  }

  void closeAll() {
    final all = _sockets.values.toList(growable: false);
    _sockets.clear();
    for (final managed in all) {
      managed.close(code: WebSocketStatus.normalClosure);
    }
  }

  _ManagedWebSocket _requireOwnedOpenSocket(String ownerKey, int wsId) {
    final managed = _sockets[wsId];
    if (managed == null) {
      throw WebSocketException('WebSocket $wsId not found or already closed');
    }
    if (managed.ownerKey != ownerKey) {
      throw StateError(
        'Permission denied: WebSocket $wsId belongs to another cartridge',
      );
    }
    if (managed.closed) {
      _sockets.remove(wsId);
      throw WebSocketException('WebSocket $wsId is closed');
    }
    return managed;
  }
}

class _ManagedWebSocket {
  final int id;
  final String ownerKey;
  final WebSocket socket;
  final void Function(Map<String, dynamic> event) onEvent;
  final void Function() onDisposed;

  StreamSubscription<dynamic>? _sub;
  bool _closed = false;
  bool _closeEmitted = false;

  bool get closed => _closed;

  _ManagedWebSocket({
    required this.id,
    required this.ownerKey,
    required this.socket,
    required this.onEvent,
    required this.onDisposed,
  });

  void startListening() {
    if (_closed || _sub != null) return;
    _sub = socket.listen(
      (dynamic message) {
        if (_closed) return;
        if (message is String) {
          if (utf8.encode(message).length >
              CartridgeWebSocketBridge.maxMessageBytes) {
            onEvent({
              'type': 'error',
              'message': 'WebSocket text message exceeded max size',
            });
            onDisposed();
            close(code: WebSocketStatus.messageTooBig, reason: 'Message too big');
            return;
          }
          onEvent({
            'type': 'message',
            'isBinary': false,
            'data': message,
          });
        } else if (message is List<int>) {
          if (message.length > CartridgeWebSocketBridge.maxMessageBytes) {
            onEvent({
              'type': 'error',
              'message': 'WebSocket binary message exceeded max size',
            });
            onDisposed();
            close(code: WebSocketStatus.messageTooBig, reason: 'Message too big');
            return;
          }
          onEvent({
            'type': 'message',
            'isBinary': true,
            'dataBase64': base64Encode(message),
          });
        }
      },
      onError: (Object error) {
        if (_closed) return;
        onEvent({
          'type': 'error',
          'message': error.toString(),
        });
      },
      onDone: () {
        final code = socket.closeCode;
        final reason = socket.closeReason;
        _closed = true;
        onDisposed();
        _emitCloseOnce(code: code, reason: reason);
      },
    );
  }

  void _emitCloseOnce({int? code, String? reason}) {
    if (_closeEmitted) return;
    _closeEmitted = true;
    onEvent({
      'type': 'close',
      'code': code,
      'reason': reason,
    });
  }

  void close({int? code, String? reason}) {
    if (_closed) return;
    _closed = true;
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      try {
        unawaited(sub.cancel());
      } catch (_) {}
    }
    try {
      unawaited(
        socket.close(
          code ?? WebSocketStatus.normalClosure,
          reason,
        ),
      );
    } catch (_) {}
    _emitCloseOnce(code: code ?? WebSocketStatus.normalClosure, reason: reason);
  }
}

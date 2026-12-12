// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Exception thrown when an in-flight HTTP request is cancelled via [HttpCancelToken].
class HttpCancelledException implements Exception {
  final String? reason;

  const HttpCancelledException([this.reason]);

  @override
  String toString() =>
      reason == null || reason!.isEmpty
          ? 'HttpCancelledException'
          : 'HttpCancelledException: $reason';
}

/// Cooperative cancellation token for `package:http` requests and downloads.
class HttpCancelToken {
  bool _isCancelled = false;
  String? _reason;
  final List<VoidCallback> _listeners = [];

  bool get isCancelled => _isCancelled;
  String? get reason => _reason;

  void onCancel(VoidCallback listener) {
    if (_isCancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void cancel([String? reason]) {
    if (_isCancelled) return;
    _isCancelled = true;
    _reason = reason;
    final listeners = List<VoidCallback>.from(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }
}

/// Shared persistent HTTP client registry backed by `package:http` [IOClient].
class AppHttpClient {
  AppHttpClient._();

  static final AppHttpClient instance = AppHttpClient._();

  IOClient? _client;
  HttpClient? _rawClient;
  IOClient? _bridgeClient;
  HttpClient? _rawBridgeClient;

  /// Shared pooled HTTP client with standard TLS certificate validation.
  http.Client get client {
    if (_client != null) return _client!;
    final ioClient = HttpClient()
      ..idleTimeout = const Duration(seconds: 30)
      ..maxConnectionsPerHost = 6
      ..connectionTimeout = const Duration(seconds: 15);
    _rawClient = ioClient;
    return _client = IOClient(ioClient);
  }

  /// Shared pooled HTTP client for sandboxed JS cartridges.
  http.Client get bridgeClient {
    if (_bridgeClient != null) return _bridgeClient!;
    final ioClient = HttpClient()
      ..idleTimeout = const Duration(seconds: 30)
      ..maxConnectionsPerHost = 6
      ..connectionTimeout = const Duration(seconds: 15);
    ioClient.badCertificateCallback = (cert, host, port) => true;
    _rawBridgeClient = ioClient;
    return _bridgeClient = IOClient(ioClient);
  }

  /// Sends [request] using [client] and returns the streamed response,
  /// throwing [HttpCancelledException] if [cancelToken] is cancelled.
  Future<http.StreamedResponse> send(
    http.BaseRequest request, {
    HttpCancelToken? cancelToken,
    Duration? timeout,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw HttpCancelledException(cancelToken?.reason);
    }

    final future = client.send(request);
    final response =
        timeout != null ? await future.timeout(timeout) : await future;
    if (cancelToken?.isCancelled ?? false) {
      unawaited(response.stream.listen(null).cancel());
      throw HttpCancelledException(cancelToken?.reason);
    }
    return response;
  }

  /// Fetches full response bytes while honoring [cancelToken].
  Future<Uint8List> getBytes(
    String url, {
    Map<String, String>? headers,
    HttpCancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final request = http.Request('GET', Uri.parse(url));
    if (headers != null) {
      request.headers.addAll(headers);
    }
    final response = await send(
      request,
      cancelToken: cancelToken,
      timeout: timeout,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      unawaited(response.stream.listen(null).cancel());
      throw HttpException(
        'HTTP ${response.statusCode} while fetching $url',
        uri: Uri.parse(url),
      );
    }

    final builder = BytesBuilder(copy: false);
    final completer = Completer<Uint8List>();
    late final StreamSubscription<List<int>> sub;

    sub = response.stream.listen(
      builder.add,
      onError: (Object e, StackTrace st) {
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(builder.takeBytes());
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

    return completer.future;
  }

  void closeBridgeClient({bool force = false}) {
    if (force) {
      _rawBridgeClient?.close(force: true);
    } else {
      _bridgeClient?.close();
    }
    _rawBridgeClient = null;
    _bridgeClient = null;
  }

  void close({bool force = true}) {
    if (force) {
      _rawClient?.close(force: true);
    } else {
      _client?.close();
    }
    _rawClient = null;
    _client = null;
    closeBridgeClient(force: force);
  }
}

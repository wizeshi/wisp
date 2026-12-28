// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/scrobble_models.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source.dart';

/// A modular scrobbling source powered by the shared sandboxed JavaScript runtime.
class JsScrobbleSource extends ScrobbleSource {
  @override
  final String id;

  @override
  final String name;

  @override
  final String? description;

  @override
  final String? serviceId;

  @override
  final Set<ScrobbleCapability> capabilities;

  @override
  final Set<String> supportedSources;

  @override
  final int priority;

  final Set<String> allowedServices;
  final Set<String> permissions;
  String? script;
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  JsScrobbleSource({
    required this.id,
    required this.name,
    this.description,
    this.serviceId,
    this.capabilities = const {ScrobbleCapability.scrobble},
    this.supportedSources = const {},
    this.priority = 0,
    this.allowedServices = const {},
    this.permissions = const {},
    required this.script,
  });

  @override
  Future<void> initialize() async {
    _isInitialized = true;
  }

  Future<void> _ensureLoaded() async {
    final code = script;
    if (code == null) return;
    await SharedJsRuntime.instance.loadCartridge(
      id: id,
      name: name,
      script: code,
      serviceId: serviceId,
      type: 'scrobbling',
      allowedServices: allowedServices,
      permissions: permissions,
    );
    script = null;
  }

  @override
  Future<bool> isConfigured() async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeScrobbling(
        id,
        'isConfigured',
        const [],
      );
      return raw == true;
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('is not a function')) {
        return true;
      }
      logger.w('[JsScrobbleSource/$id] isConfigured failed: $e');
      return false;
    }
  }

  @override
  Future<ScrobbleResult> scrobble(ScrobblePayload payload) async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeScrobbling(
        id,
        'scrobble',
        [payload.toJson()],
      );
      return ScrobbleResult.fromJs(raw);
    } catch (e, stack) {
      logger.w(
        '[JsScrobbleSource/$id] scrobble failed: $e',
        error: e,
        stackTrace: stack,
      );
      return ScrobbleResult(
        ok: false,
        retryable: true,
        error: e.toString(),
      );
    }
  }

  @override
  Future<ScrobbleResult> updateNowPlaying(NowPlayingPayload payload) async {
    if (!supportsNowPlaying) {
      return const ScrobbleResult(ok: true);
    }
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeScrobbling(
        id,
        'updateNowPlaying',
        [payload.toJson()],
      );
      return ScrobbleResult.fromJs(raw);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('is not a function')) {
        return const ScrobbleResult(ok: true);
      }
      logger.w('[JsScrobbleSource/$id] updateNowPlaying failed: $e');
      return ScrobbleResult(
        ok: false,
        retryable: false,
        error: msg,
      );
    }
  }

  @override
  void dispose() {
    SharedJsRuntime.instance.unloadCartridge(id, type: 'scrobbling');
    _isInitialized = false;
  }
}

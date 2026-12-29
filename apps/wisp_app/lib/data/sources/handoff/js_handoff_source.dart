// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';

/// A modular handoff source powered by the shared sandboxed JavaScript runtime.
class JsHandoffSource extends HandoffSource {
  @override
  final String id;

  @override
  final String name;

  @override
  final String? description;

  @override
  final String? serviceId;

  @override
  final Set<HandoffCapability> capabilities;

  @override
  final Set<String> supportedSources;

  @override
  final int priority;

  final Set<String> allowedServices;
  final Set<String> permissions;
  String? script;

  final StreamController<HandoffClusterSnapshot> _clusterController =
      StreamController<HandoffClusterSnapshot>.broadcast();
  final StreamController<HandoffConnectionStatus> _statusController =
      StreamController<HandoffConnectionStatus>.broadcast();
  final StreamController<HandoffIncomingCommand> _commandController =
      StreamController<HandoffIncomingCommand>.broadcast();
  final StreamController<String> _yieldController =
      StreamController<String>.broadcast();

  StreamSubscription<Map<String, dynamic>>? _runtimeEventSub;
  HandoffClusterSnapshot? _latestCluster;
  late HandoffConnectionStatus _status;
  bool _disposed = false;

  JsHandoffSource({
    required this.id,
    required this.name,
    this.description,
    this.serviceId,
    this.capabilities = const {
      HandoffCapability.twoWayControl,
      HandoffCapability.transfer,
      HandoffCapability.deviceDiscovery,
    },
    this.supportedSources = const {},
    this.priority = 0,
    this.allowedServices = const {},
    this.permissions = const {},
    required this.script,
  }) {
    _status = HandoffConnectionStatus.disconnected(id);
  }

  @override
  Stream<HandoffClusterSnapshot> get clusterStream => _clusterController.stream;

  @override
  Stream<HandoffConnectionStatus> get statusStream => _statusController.stream;

  @override
  Stream<HandoffIncomingCommand> get commandStream => _commandController.stream;

  @override
  Stream<String> get yieldStream => _yieldController.stream;

  @override
  HandoffClusterSnapshot? get latestCluster => _latestCluster;

  @override
  HandoffConnectionStatus get status => _status;

  String get _fallbackSource =>
      (serviceId != null && serviceId!.trim().isNotEmpty)
          ? serviceId!.trim().toLowerCase()
          : id.toLowerCase();

  @override
  Future<void> initialize() async {
    _runtimeEventSub?.cancel();
    _runtimeEventSub = SharedJsRuntime.instance.onHandoffEvent.listen(
      _onRuntimeEvent,
    );
  }

  void _onRuntimeEvent(Map<String, dynamic> rawEnvelope) {
    if (_disposed) return;
    final cartridgeKey = (rawEnvelope['cartridgeKey'] ?? '').toString();
    if (cartridgeKey != 'handoff/$id' && cartridgeKey != id) {
      return;
    }
    final rawEvent = rawEnvelope['event'];
    if (rawEvent is! Map) return;
    final event = rawEvent.cast<String, dynamic>();
    final type = (event['type'] ?? '').toString().toLowerCase();

    try {
      switch (type) {
        case 'cluster':
          final rawData = event['data'];
          if (rawData is Map) {
            final snapshot = HandoffClusterSnapshot.fromJson(
              rawData.cast<String, dynamic>(),
              cartridgeId: id,
              fallbackSource: _fallbackSource,
            );
            _latestCluster = snapshot;
            if (!_clusterController.isClosed) {
              _clusterController.add(snapshot);
            }
          }
          break;
        case 'status':
          final rawData = event['data'];
          final statusMap = rawData is Map
              ? rawData.cast<String, dynamic>()
              : event;
          final nextStatus = HandoffConnectionStatus.fromJson(
            statusMap,
            cartridgeId: id,
          );
          _status = nextStatus;
          if (!_statusController.isClosed) {
            _statusController.add(nextStatus);
          }
          break;
        case 'command':
          final rawData = event['data'];
          if (rawData is Map) {
            final cmd = HandoffIncomingCommand.fromJson(
              rawData.cast<String, dynamic>(),
              cartridgeId: id,
            );
            if (cmd.action.isNotEmpty && !_commandController.isClosed) {
              _commandController.add(cmd);
            }
          }
          break;
        case 'yield':
          final reason =
              (event['reason'] ??
                      (event['data'] is Map ? event['data']['reason'] : null) ??
                      'remote_device_active')
                  .toString();
          if (!_yieldController.isClosed) {
            _yieldController.add(reason);
          }
          break;
        default:
          break;
      }
    } catch (e) {
      logger.w('[JsHandoffSource/$id] Failed to handle event "$type": $e');
    }
  }

  Future<void> _ensureLoaded() async {
    final code = script;
    if (code == null) return;
    await SharedJsRuntime.instance.loadCartridge(
      id: id,
      name: name,
      script: code,
      serviceId: serviceId,
      type: 'handoff',
      allowedServices: allowedServices,
      permissions: permissions,
    );
    script = null;
  }

  @override
  Future<bool> isConfigured() async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeHandoff(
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
      logger.w('[JsHandoffSource/$id] isConfigured failed: $e');
      return false;
    }
  }

  @override
  Future<HandoffResult> start({String? deviceName, String? deviceKind}) async {
    try {
      await _ensureLoaded();
      final args = (deviceName != null || deviceKind != null)
          ? <dynamic>[
              <String, dynamic>{
                'deviceName': ?deviceName,
                'deviceKind': ?deviceKind,
              },
            ]
          : const <dynamic>[];
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'start',
        args,
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      logger.w('[JsHandoffSource/$id] start failed: $e');
      return HandoffResult(ok: false, error: e.toString());
    }
  }

  @override
  Future<HandoffResult> stop() async {
    try {
      if (script != null &&
          !SharedJsRuntime.instance.isCartridgeLoaded(id, type: 'handoff')) {
        return const HandoffResult(ok: true);
      }
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'stop',
        const [],
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('is not a function')) {
        return const HandoffResult(ok: true);
      }
      logger.w('[JsHandoffSource/$id] stop failed: $e');
      return HandoffResult(ok: false, error: msg);
    }
  }

  @override
  Future<HandoffResult> refresh() async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'refresh',
        const [],
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('is not a function')) {
        return const HandoffResult(ok: true);
      }
      logger.w('[JsHandoffSource/$id] refresh failed: $e');
      return HandoffResult(ok: false, error: msg);
    }
  }

  @override
  Future<HandoffResult> publishLocalState(HandoffLocalState state) async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'publishLocalState',
        [state.toJson()],
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('is not a function')) {
        return const HandoffResult(ok: true);
      }
      logger.d('[JsHandoffSource/$id] publishLocalState failed: $e');
      return HandoffResult(ok: false, error: msg);
    }
  }

  @override
  Future<HandoffResult> transferTo(String deviceId, {bool play = true}) async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'transferTo',
        [deviceId, {'play': play}],
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      logger.w('[JsHandoffSource/$id] transferTo failed: $e');
      return HandoffResult(ok: false, error: e.toString());
    }
  }

  @override
  Future<HandoffResult> sendCommand(
    String action,
    Map<String, dynamic> payload, {
    String? targetDeviceId,
  }) async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'sendCommand',
        [
          {
            'action': action,
            'payload': payload,
            'targetDeviceId': ?targetDeviceId,
          },
        ],
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      logger.w('[JsHandoffSource/$id] sendCommand($action) failed: $e');
      return HandoffResult(ok: false, error: e.toString());
    }
  }

  @override
  Future<HandoffResult> setVolume(String targetDeviceId, double volume01) async {
    try {
      await _ensureLoaded();
      final raw = await SharedJsRuntime.instance.invokeHandoff(
        id,
        'setVolume',
        [targetDeviceId, volume01.clamp(0.0, 1.0)],
      );
      return HandoffResult.fromJs(raw);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('is not a function')) {
        return const HandoffResult(ok: false, error: 'Volume not supported');
      }
      logger.w('[JsHandoffSource/$id] setVolume failed: $e');
      return HandoffResult(ok: false, error: msg);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _runtimeEventSub?.cancel();
    _runtimeEventSub = null;
    SharedJsRuntime.instance.unloadCartridge(id, type: 'handoff');
    unawaited(_clusterController.close());
    unawaited(_statusController.close());
    unawaited(_commandController.close());
    unawaited(_yieldController.close());
  }
}

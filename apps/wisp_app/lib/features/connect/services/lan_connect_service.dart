// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:permission_handler/permission_handler.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/services/connect_packet_models.dart';
import 'package:wisp/features/connect/services/connect_packet_router.dart';
import 'package:wisp/features/connect/services/connect_transport.dart';
import 'package:flutter_multicast_lock/flutter_multicast_lock.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/services/system/connectivity_service.dart';

class LanConnectService implements ConnectTransport {
  static const int _discoveryPort = 47110;
  static const int _controlPort = 47111;
  static const int _tcpPort = 47112;

  final StreamController<ConnectDevice> _discoveredDeviceController =
      StreamController.broadcast();
  final StreamController<ConnectPairRequest> _pairRequestController =
      StreamController.broadcast();
  final StreamController<ConnectPairResponse> _pairResponseController =
      StreamController.broadcast();
  final StreamController<ConnectSnapshotSync> _snapshotController =
      StreamController.broadcast();
  final StreamController<ConnectStateDeltaSync> _stateDeltaController =
      StreamController.broadcast();
  final StreamController<ConnectPositionPulseSync> _positionPulseController =
      StreamController.broadcast();
  final StreamController<ConnectCommandIntent> _commandIntentController =
      StreamController.broadcast();
  final StreamController<ConnectCommandApply> _commandApplyController =
      StreamController.broadcast();
  final StreamController<ConnectCommandAck> _commandAckController =
      StreamController.broadcast();
  final StreamController<ConnectUnlinkEvent> _unlinkController =
      StreamController.broadcast();
  final StreamController<String> _deviceLeftController =
      StreamController.broadcast();
  final ConnectPacketRouter _packetRouter = const ConnectPacketRouter();

  @override
  Stream<ConnectDevice> get discoveredDeviceStream =>
      _discoveredDeviceController.stream;
  @override
  Stream<ConnectPairRequest> get pairRequestStream =>
      _pairRequestController.stream;
  @override
  Stream<ConnectPairResponse> get pairResponseStream =>
      _pairResponseController.stream;
  @override
  Stream<ConnectSnapshotSync> get snapshotStream => _snapshotController.stream;
  @override
  Stream<ConnectStateDeltaSync> get stateDeltaStream =>
      _stateDeltaController.stream;
  @override
  Stream<ConnectPositionPulseSync> get positionPulseStream =>
      _positionPulseController.stream;
  @override
  Stream<ConnectCommandIntent> get commandIntentStream =>
      _commandIntentController.stream;
  @override
  Stream<ConnectCommandApply> get commandApplyStream =>
      _commandApplyController.stream;
  @override
  Stream<ConnectCommandAck> get commandAckStream =>
      _commandAckController.stream;
  @override
  Stream<ConnectUnlinkEvent> get unlinkStream => _unlinkController.stream;
  @override
  Stream<String> get deviceLeftStream => _deviceLeftController.stream;

  RawDatagramSocket? _discoverySocket;
  StreamSubscription<RawSocketEvent>? _discoverySocketSub;
  RawDatagramSocket? _controlSocket;
  StreamSubscription<RawSocketEvent>? _controlSocketSub;
  FlutterMulticastLock? _multicastLock;
  ServerSocket? _tcpServer;
  StreamSubscription<Socket>? _tcpServerSub;
  final Map<String, Socket> _peerTcpConnections = {};
  final Map<String, String> _peerConnectionSourceByAddress = {};
  final Map<String, String> _peerDeviceIdByAddress = {};
  final Map<String, String> _peerAddressByDeviceId = {};
  Timer? _heartbeatTimer;
  final Map<String, DateTime> _lastDiscoveryReplyAt = {};

  static const Duration _discoveryReplyThrottle = Duration(seconds: 2);
  static const Duration _iosScanCooldown = Duration(seconds: 5);
  static const int _iosScanBatchSize = 32;
  static const Duration _iosScanBatchDelay = Duration(milliseconds: 30);

  bool _started = false;
  bool _stopping = false;
  bool _iosScanInFlight = false;
  DateTime? _lastIosScanAt;
  Future<void>? _startFuture;
  String? _localDeviceId;
  String? _localDeviceName;
  String? _localPlatform;
  Map<String, String> _localCartridgeDeviceIds = const {};

  @override
  void setLocalCartridgeDeviceIds(Map<String, String> cartridgeDeviceIds) {
    final normalized = <String, String>{};
    cartridgeDeviceIds.forEach((key, value) {
      final k = key.trim().toLowerCase();
      final v = value.trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        normalized[k] = v;
      }
    });
    if (normalized.length == _localCartridgeDeviceIds.length &&
        normalized.entries.every(
          (e) => _localCartridgeDeviceIds[e.key] == e.value,
        )) {
      return;
    }
    _localCartridgeDeviceIds = Map.unmodifiable(normalized);
    if (_started && !_stopping) {
      broadcastDiscovery();
    }
  }

  /// permission_handler needs a live Android Activity attached to the
  /// Flutter engine to check/request permissions — Android's underlying
  /// permission APIs are Activity-scoped, not just Context-scoped. Right
  /// at app startup there's a narrow, timing-dependent window where the
  /// engine exists but onAttachedToActivity() hasn't fired yet (more
  /// likely on cold starts / slower devices), during which any
  /// permission_handler call throws PlatformException with the code
  /// 'PermissionHandler.PermissionManager' and this exact message. That's
  /// a transient startup race, not a real denial or misconfiguration — so
  /// it's handled here with a short, bounded retry rather than failing
  /// LAN discovery outright the first time this happens to lose the race.
  Future<bool> _requestLocalNetworkPermission() async {
    // Linux and macOS do not need a runtime prompt. On iOS, permission_handler
    // maps accessLocalNetwork to UnknownPermissionStrategy (returning
    // permanentlyDenied without throwing), so defer to iOS's native socket
    // Local Network prompt instead.
    if (Platform.isMacOS || Platform.isLinux || Platform.isIOS) return true;

    const maxAttempts = 5;
    const retryDelay = Duration(milliseconds: 200);

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final status = await Permission.accessLocalNetwork.request();
        if (!status.isGranted) {
          logger.w('[Connect/LAN] Local network permission denied: $status');
        }
        return status.isGranted;
      } on MissingPluginException {
        if (Platform.isIOS) {
          logger.d(
            '[Connect/LAN] accessLocalNetwork permission check unavailable on iOS; deferring to OS socket prompt.',
          );
          return true;
        }
        rethrow;
      } on PlatformException catch (error) {
        if (Platform.isIOS) {
          logger.w(
            '[Connect/LAN] Local network permission request error on iOS: $error; deferring to OS socket prompt.',
          );
          return true;
        }
        final isActivityNotReady =
            error.code == 'PermissionHandler.PermissionManager' &&
            (error.message?.contains(
                  'Unable to detect current Android Activity',
                ) ??
                false);
        if (!isActivityNotReady || attempt == maxAttempts) {
          rethrow;
        }
        logger.w(
          '[Connect/LAN] Android Activity not attached yet '
          '(attempt $attempt/$maxAttempts), retrying...',
        );
        await Future.delayed(retryDelay);
      }
    }
    return false;
  }

  @override
  Future<void> start({
    required String localDeviceId,
    required String localDeviceName,
    required String localPlatform,
  }) {
    if (_started) return Future<void>.value();
    final pending = _startFuture;
    if (pending != null) return pending;

    late final Future<void> runFuture;
    runFuture = _startInternal(
      localDeviceId: localDeviceId,
      localDeviceName: localDeviceName,
      localPlatform: localPlatform,
    ).whenComplete(() {
      if (identical(_startFuture, runFuture)) {
        _startFuture = null;
      }
    });
    _startFuture = runFuture;
    return runFuture;
  }

  Future<void> _startInternal({
    required String localDeviceId,
    required String localDeviceName,
    required String localPlatform,
  }) async {
    if (_started) return;

    _localDeviceId = localDeviceId;
    _localDeviceName = localDeviceName;
    _localPlatform = localPlatform;
    _multicastLock = Platform.isAndroid ? FlutterMulticastLock() : null;

    try {
      if (!await _requestLocalNetworkPermission()) {
        logger.e(
          '[Connect/LAN] Local network permission denied, cannot start LAN service.',
        );
        throw Exception('Local network permission denied');
      }
      if (_stopping) {
        await _stopResources();
        return;
      }

      if (Platform.isAndroid && _multicastLock != null) {
        _multicastLock!.acquireMulticastLock();
        if (await _multicastLock!.isMulticastLockHeld()) {
          logger.i('[Connect/LAN] Multicast lock acquired successfully');
        }
      }
      if (_stopping) {
        await _stopResources();
        return;
      }

      _discoverySocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _discoveryPort,
        reuseAddress: true,
        reusePort: false,
      );
      if (_stopping) {
        await _stopResources();
        return;
      }
      _discoverySocket!.broadcastEnabled = true;
      _discoverySocketSub = _discoverySocket!.listen(
        _onDiscoverySocketEvent,
        onError: (e, st) {
          logger.w(
            '[Connect/LAN] Discovery socket stream error',
            error: e,
            stackTrace: st,
          );
        },
      );

      _controlSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _controlPort,
        reuseAddress: true,
        reusePort: false,
      );
      if (_stopping) {
        await _stopResources();
        return;
      }
      _controlSocket!.broadcastEnabled = true;
      _controlSocketSub = _controlSocket!.listen(_onControlSocketEvent);

      logger.i(
        '[Connect/LAN] STARTUP: About to bind TCP server on port $_tcpPort',
      );
      _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, _tcpPort);
      if (_stopping) {
        await _stopResources();
        return;
      }
      logger.i(
        '[Connect/LAN] STARTUP: TCP server socket bound successfully, address=${_tcpServer?.address}, port=${_tcpServer?.port}',
      );

      _tcpServerSub = _tcpServer!.listen(
        _onTcpServerConnection,
        onError: (error) {
          logger.w('[Connect/LAN] TCP server error', error: error);
        },
      );
      logger.i('[Connect/LAN] STARTUP: TCP server listen() callback attached');

      _broadcastDiscovery();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        try {
          _sendHeartbeatsToKnownPeers();
        } catch (error) {
          logger.e(
            '[Connect/LAN] Failed to send heartbeats. Stacktrace:',
            error: error,
          );
        }
      });
      _started = true;
      logger.i(
        '[Connect/LAN] Discovery started on UDP $_discoveryPort, TCP server on $_tcpPort',
      );
    } catch (error) {
      logger.e('[Connect/LAN] Failed to start', error: error);
      await _stopResources();
      rethrow;
    }
  }

  Future<void> _stopResources() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _sendGoodbyeToKnownPeers();
    _lastDiscoveryReplyAt.clear();
    _peerDeviceIdByAddress.clear();
    _peerAddressByDeviceId.clear();

    await _discoverySocketSub?.cancel();
    _discoverySocketSub = null;
    _discoverySocket?.close();
    _discoverySocket = null;

    await _controlSocketSub?.cancel();
    _controlSocketSub = null;
    _controlSocket?.close();
    _controlSocket = null;

    if (Platform.isAndroid) {
      _multicastLock?.releaseMulticastLock();
    }
    _multicastLock = null;

    await _tcpServerSub?.cancel();
    _tcpServerSub = null;
    // Close TCP server and destroy all peer connections without waiting on FIN.
    try {
      await _tcpServer?.close();
    } catch (_) {}
    _tcpServer = null;
    for (final socket in _peerTcpConnections.values) {
      try {
        socket.destroy();
      } catch (_) {}
    }
    _peerTcpConnections.clear();

    _lastIosScanAt = null;
    _started = false;
  }

  @override
  Future<void> stop() async {
    _stopping = true;
    try {
      final pending = _startFuture;
      if (pending != null) {
        try {
          await pending.timeout(
            const Duration(milliseconds: 250),
            onTimeout: () {},
          );
        } catch (_) {}
      }
      await _stopResources();
    } finally {
      _stopping = false;
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _discoveredDeviceController.close();
    await _pairRequestController.close();
    await _pairResponseController.close();
    await _snapshotController.close();
    await _stateDeltaController.close();
    await _positionPulseController.close();
    await _commandIntentController.close();
    await _commandApplyController.close();
    await _commandAckController.close();
    await _unlinkController.close();
    await _deviceLeftController.close();
  }

  @override
  void requestPair({
    required ConnectDevice target,
    required String fromDeviceId,
    required String fromDeviceName,
    required String fromPlatform,
    required ConnectLinkMode mode,
    required HandoffSecurityLevel securityLevel,
  }) {
    final address = target.address;
    if (address == null || address.isEmpty) return;

    _sendControlDatagram(
      address,
      ConnectPacketEnvelope(
        packetType: 'handoff.pair_request',
        payload: {
          'from_device_id': fromDeviceId,
          'from_device_name': fromDeviceName,
          'from_platform': fromPlatform,
          'control_port': _controlPort,
          'requested_mode': mode.toJson(),
          'security_level': securityLevel.toJson(),
        },
        metadata: {'ts': DateTime.now().toIso8601String()},
      ),
    );
    logger.d('[Handoff/LAN] -> pair_request to=$address from=$fromDeviceId');
  }

  @override
  void respondPair({
    required String targetAddress,
    required bool accepted,
    required String localDeviceId,
    required String localDeviceName,
    required String localPlatform,
    required ConnectLinkMode mode,
    String? rejectionReason,
  }) {
    _sendControlDatagram(
      targetAddress,
      ConnectPacketEnvelope(
        packetType: accepted ? 'handoff.pair_accept' : 'handoff.pair_reject',
        payload: {
          'from_device_id': localDeviceId,
          'from_device_name': localDeviceName,
          'from_platform': localPlatform,
          'control_port': _controlPort,
          'link_mode': mode.toJson(),
          'rejection_reason': ?rejectionReason,
        },
        metadata: {'ts': DateTime.now().toIso8601String()},
      ),
    );
    logger.d(
      '[Handoff/LAN] -> ${accepted ? 'pair_accept' : 'pair_reject'} to=$targetAddress from=$localDeviceId',
    );
    // If accepted, initiate TCP connection to peer for large payload transfers
    if (accepted) {
      _connectToPeer(targetAddress).catchError((error) {
        logger.w(
          '[Connect/LAN] Failed to establish TCP connection to $targetAddress',
          error: error,
        );
      });
    }
  }

  // TCP Helper Methods

  Future<void> _connectToPeer(String address) async {
    logger.d('[Connect/LAN] _connectToPeer called for $address');
    if (_peerTcpConnections.containsKey(address)) {
      logger.d(
        '[Connect/LAN] _connectToPeer: connection already exists for $address, skipping',
      );
      return;
    }

    try {
      final dest = InternetAddress.tryParse(address);
      if (dest == null) {
        logger.e(
          '[Connect/LAN] _connectToPeer FAIL: Cannot parse address: $address',
        );
        return;
      }
      if (dest.address == '0.0.0.0') {
        logger.e(
          '[Connect/LAN] _connectToPeer FAIL: Cannot connect to 0.0.0.0',
        );
        return;
      }

      logger.d(
        '[Connect/LAN] _connectToPeer: attempting outbound connection to $address:$_tcpPort',
      );
      final socket = await Socket.connect(
        dest,
        _tcpPort,
        timeout: const Duration(seconds: 5),
      );
      _peerTcpConnections[address] = socket;

      logger.i(
        '[Connect/LAN] SUCCESS: TCP connection established to $address:$_tcpPort',
      );
      _attachTcpSocket(
        peerAddress: address,
        socket: socket,
        source: 'outbound_connect',
      );
    } catch (error) {
      logger.e(
        '[Connect/LAN] FAIL: Failed to connect TCP to $address after 5s timeout',
        error: error,
      );
      rethrow;
    }
  }

  void _closePeerConnection(String address) {
    final socket = _peerTcpConnections[address];
    if (socket == null) {
      return;
    }
    _closePeerConnectionForSocket(address, socket);
  }

  void _closePeerConnectionForSocket(String address, Socket socket) {
    final activeSocket = _peerTcpConnections[address];
    if (activeSocket == null) {
      return;
    }
    if (!identical(activeSocket, socket)) {
      logger.d(
        '[Connect/LAN] Skip closing stale socket callback for $address (active socket differs)',
      );
      return;
    }

    _peerTcpConnections.remove(address);
    _peerConnectionSourceByAddress.remove(address);
    socket.close().catchError((error) {
      logger.w(
        '[Connect/LAN] Error closing TCP socket to $address',
        error: error,
      );
    });
    logger.d('[Connect/LAN] TCP connection closed to $address');
  }

  void _rememberPeerDevice(String address, String? deviceId) {
    final normalized = (deviceId ?? '').trim();
    if (normalized.isEmpty) {
      return;
    }
    _peerDeviceIdByAddress[address] = normalized;
    _peerAddressByDeviceId[normalized] = address;
  }

  void _forgetPeerDevice(String? deviceId) {
    final normalized = (deviceId ?? '').trim();
    if (normalized.isEmpty) return;
    final address = _peerAddressByDeviceId.remove(normalized);
    if (address != null) {
      _peerDeviceIdByAddress.remove(address);
    }
  }

  bool _shouldKeepIncomingSocket({required String peerAddress}) {
    final localId = (_localDeviceId ?? '').trim();
    final peerId = (_peerDeviceIdByAddress[peerAddress] ?? '').trim();
    if (localId.isEmpty || peerId.isEmpty) {
      // Unknown peer identity: prefer incoming to heal stale outbound channels.
      return true;
    }

    // Deterministic rule: lower device ID keeps outbound, higher keeps inbound.
    final localKeepsOutbound = localId.compareTo(peerId) < 0;
    return !localKeepsOutbound;
  }

  void _attachTcpSocket({
    required String peerAddress,
    required Socket socket,
    required String source,
  }) {
    _peerConnectionSourceByAddress[peerAddress] = source;
    logger.i(
      '[Connect/LAN] STARTUP: Attaching socket.listen() to TCP socket from $peerAddress source=$source',
    );

    // Byte-level frame buffer to prevent split-UTF8 errors and O(N^2) string concat.
    const maxFrameBytes = 16 * 1024 * 1024;
    final frameBuffer = BytesBuilder(copy: false);
    Future<void> pendingLines = Future<void>.value();

    socket.listen(
      (List<int> data) {
        try {
          if (data.isEmpty) return;
          frameBuffer.add(data);
          if (frameBuffer.length > maxFrameBytes) {
            logger.w(
              '[Connect/LAN] Dropping oversized TCP buffer (>${maxFrameBytes}B) from $peerAddress',
            );
            frameBuffer.clear();
            _closePeerConnectionForSocket(peerAddress, socket);
            return;
          }

          final bytes = frameBuffer.takeBytes();
          final completedLines = <String>[];
          var start = 0;
          for (var i = 0; i < bytes.length; i++) {
            if (bytes[i] == 0x0A) {
              if (i > start) {
                final line = utf8
                    .decode(
                      Uint8List.sublistView(bytes, start, i),
                      allowMalformed: true,
                    )
                    .trim();
                if (line.isNotEmpty) {
                  completedLines.add(line);
                }
              }
              start = i + 1;
            }
          }
          if (start < bytes.length) {
            frameBuffer.add(
              Uint8List.fromList(Uint8List.sublistView(bytes, start)),
            );
          }

          if (completedLines.isEmpty) return;

          pendingLines = pendingLines.then(
            (_) => _processTcpLines(completedLines, peerAddress),
          );
        } catch (error) {
          logger.e(
            '[Connect/LAN] FAIL: Error processing TCP data from $peerAddress',
            error: error,
          );
        }
      },
      onError: (error) {
        logger.e(
          '[Connect/LAN] FAIL: TCP socket error from $peerAddress error=$error',
          error: error,
        );
        _closePeerConnectionForSocket(peerAddress, socket);
      },
      onDone: () {
        _closePeerConnectionForSocket(peerAddress, socket);
      },
    );
  }

  Future<void> _processTcpLines(
    List<String> lines,
    String peerAddress,
  ) async {
    for (final line in lines) {
      try {
        final jsonMap = (await JsonUtils.decode(line)) as Map<String, dynamic>;
        final packet = ConnectPacketEnvelope.fromJson(jsonMap);
        _packetRouter.route(
          packet: packet,
          localDeviceId: _localDeviceId ?? '',
          sourceAddress: peerAddress,
          onPairRequest: _pairRequestController.add,
          onPairResponse: _pairResponseController.add,
          onSnapshotSync: _snapshotController.add,
          onStateDelta: _stateDeltaController.add,
          onPositionPulse: _positionPulseController.add,
          onCommandIntent: _commandIntentController.add,
          onCommandApply: _commandApplyController.add,
          onCommandAck: _commandAckController.add,
          onUnlink: _unlinkController.add,
        );
      } catch (error) {
        logger.e(
          '[Connect/LAN] FAIL: Failed to parse TCP packet from $peerAddress',
          error: error,
        );
      }
    }
  }

  void _sendViaTcpBytes(
    String address,
    ConnectPacketEnvelope packet,
    List<int> data,
  ) {
    final socket = _peerTcpConnections[address];
    if (socket == null) {
      logger.e(
        '[Connect/LAN] FATAL: No TCP connection to $address, cannot send ${packet.packetType}. Active connections: ${_peerTcpConnections.keys.toList()}',
      );
      throw Exception('TCP connection not established to $address');
    }

    try {
      socket.add(data);
      logger.d(
        '[Connect/LAN] -> TCP ${packet.packetType} to=$address len=${data.length}B payload_keys=${packet.payload.keys.toList()}',
      );
    } catch (error) {
      logger.e(
        '[Connect/LAN] Failed to send TCP packet to $address packet=${packet.packetType}',
        error: error,
      );
      _closePeerConnection(address);
      rethrow;
    }
  }

  Future<void> _onTcpServerConnection(Socket socket) async {
    final peerAddress = socket.remoteAddress.address;
    final peerPort = socket.remotePort;
    final timestamp = DateTime.now().toIso8601String();
    logger.i(
      '[Connect/LAN] STARTUP: _onTcpServerConnection callback fired! timestamp=$timestamp',
    );
    logger.i(
      '[Connect/LAN] TRACE: Incoming TCP connection from $peerAddress:$peerPort at $timestamp',
    );

    // If we already have a connection to this peer, resolve deterministically.
    final existingSocket = _peerTcpConnections[peerAddress];
    if (existingSocket != null && !identical(existingSocket, socket)) {
      final keepIncoming = _shouldKeepIncomingSocket(peerAddress: peerAddress);
      if (!keepIncoming) {
        logger.w(
          '[Connect/LAN] TRACE: Keeping existing TCP connection for $peerAddress (deterministic duplicate resolution), closing incoming at $timestamp',
        );
        socket.close();
        return;
      }
      logger.w(
        '[Connect/LAN] TRACE: Replacing existing TCP connection for $peerAddress with inbound socket (deterministic duplicate resolution) at $timestamp',
      );
      _closePeerConnectionForSocket(peerAddress, existingSocket);
    }

    _peerTcpConnections[peerAddress] = socket;
    logger.i('[Connect/LAN] TRACE: Stored TCP connection from $peerAddress');
    _attachTcpSocket(
      peerAddress: peerAddress,
      socket: socket,
      source: 'inbound_accept',
    );
  }

  // Public Transport API

  @override
  void sendSnapshot({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectPlaybackSnapshot snapshot,
    bool includeOriginalQueue = true,
    bool includeResolvedYoutubeIds = true,
  }) {
    final payloadSnapshot = snapshot.toJson()
      ..removeWhere((key, value) {
        if (key == 'original_queue' && !includeOriginalQueue) {
          return true;
        }
        if (key == 'resolved_youtube_ids' && !includeResolvedYoutubeIds) {
          return true;
        }
        return false;
      });

    final packet = ConnectPacketEnvelope(
      packetType: 'audio.snapshot_sync',
      payload: {'from_device_id': fromDeviceId, 'snapshot': payloadSnapshot},
      metadata: {'ts': DateTime.now().toIso8601String()},
    );
    final encoded = packet.encode();
    final bytes = utf8.encode(encoded);
    final byteLength = bytes.length;

    // Use TCP for large snapshots, UDP for small ones
    const int safeUdpPayload = 40000;
    if (byteLength > safeUdpPayload) {
      logger.d(
        '[Handoff/LAN] snapshot_sync size=${byteLength}B (over UDP limit) using TCP target=$targetAddress queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
      );
      try {
        final framedBytes = Uint8List(byteLength + 1)
          ..setRange(0, byteLength, bytes)
          ..[byteLength] = 0x0A;
        _sendViaTcpBytes(targetAddress, packet, framedBytes);
        logger.d(
          '[Handoff/LAN] -> snapshot_sync to=$targetAddress via TCP from=$fromDeviceId queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
        );
      } catch (error) {
        logger.e('[Handoff/LAN] Failed to send snapshot via TCP', error: error);
        rethrow;
      }
    } else {
      logger.d(
        '[Handoff/LAN] snapshot_sync size=${byteLength}B target=$targetAddress queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
      );
      _sendControlDatagramBytes(targetAddress, packet, bytes);
      logger.d(
        '[Handoff/LAN] -> snapshot_sync to=$targetAddress from=$fromDeviceId queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
      );
    }
  }

  @override
  void sendStateDelta({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectStateDelta delta,
  }) {
    _sendControlDatagram(
      targetAddress,
      ConnectPacketEnvelope(
        packetType: 'audio.state_delta',
        payload: {'from_device_id': fromDeviceId, 'delta': delta.toJson()},
        metadata: {'ts': DateTime.now().toIso8601String()},
      ),
    );
    logger.d(
      '[Handoff/LAN] -> state_delta to=$targetAddress from=$fromDeviceId seq=${delta.seq}',
    );
  }

  @override
  void sendPositionPulse({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectPositionPulse pulse,
  }) {
    _sendControlDatagram(
      targetAddress,
      ConnectPacketEnvelope(
        packetType: 'audio.position_pulse',
        payload: {'from_device_id': fromDeviceId, 'pulse': pulse.toJson()},
        metadata: {'ts': DateTime.now().toIso8601String()},
      ),
    );
    logger.d(
      '[Handoff/LAN] -> position_pulse to=$targetAddress from=$fromDeviceId posMs=${pulse.positionMs}',
    );
  }

  @override
  void sendCommandIntent({
    required String targetAddress,
    required String fromDeviceId,
    required String command,
    Map<String, dynamic> payload = const {},
  }) {
    final packet = ConnectPacketEnvelope(
      packetType: 'audio.command_intent',
      payload: {
        'from_device_id': fromDeviceId,
        'command': command,
        'payload': payload,
      },
      metadata: {'ts': DateTime.now().toIso8601String()},
    );
    final rawBytes = utf8.encode(packet.encode());
    final byteLength = rawBytes.length;
    if (command == 'set_queue') {
      logger.d(
        '[Handoff/LAN] command_intent using TCP target=$targetAddress cmd=$command size=${byteLength}B',
      );
      final framed = Uint8List(byteLength + 1)
        ..setRange(0, byteLength, rawBytes)
        ..[byteLength] = 0x0A;
      _sendViaTcpBytes(targetAddress, packet, framed);
    } else {
      _sendControlDatagramBytes(targetAddress, packet, rawBytes);
    }
    logger.d(
      '[Handoff/LAN] -> command_intent to=$targetAddress from=$fromDeviceId cmd=$command payload=$payload',
    );
  }

  @override
  void sendCommandApply({
    required String targetAddress,
    required String fromDeviceId,
    required int sequence,
    required String command,
    Map<String, dynamic> payload = const {},
  }) {
    final packet = ConnectPacketEnvelope(
      packetType: 'audio.command_apply',
      payload: {
        'from_device_id': fromDeviceId,
        'sequence': sequence,
        'command': command,
        'payload': payload,
      },
      metadata: {'ts': DateTime.now().toIso8601String()},
    );
    final rawBytes = utf8.encode(packet.encode());
    final byteLength = rawBytes.length;
    if (command == 'set_queue') {
      logger.d(
        '[Handoff/LAN] command_apply using TCP target=$targetAddress seq=$sequence cmd=$command size=${byteLength}B',
      );
      final framed = Uint8List(byteLength + 1)
        ..setRange(0, byteLength, rawBytes)
        ..[byteLength] = 0x0A;
      _sendViaTcpBytes(targetAddress, packet, framed);
    } else {
      _sendControlDatagramBytes(targetAddress, packet, rawBytes);
    }
    logger.d(
      '[Handoff/LAN] -> command_apply to=$targetAddress from=$fromDeviceId seq=$sequence cmd=$command payload=$payload',
    );
  }

  @override
  void sendCommandAck({
    required String targetAddress,
    required String fromDeviceId,
    required int sequence,
    required bool isPlaying,
    required int positionMs,
    ConnectPlaybackSnapshot? snapshot,
  }) {
    // Try to send ack with embedded snapshot via UDP if it fits
    const int safeUdpPayload = 40000;
    if (snapshot != null) {
      final packetWithSnapshot = ConnectPacketEnvelope(
        packetType: 'audio.command_ack',
        payload: {
          'from_device_id': fromDeviceId,
          'sequence': sequence,
          'is_playing': isPlaying,
          'position_ms': positionMs,
          'snapshot': snapshot.toJson(),
        },
        metadata: {'ts': DateTime.now().toIso8601String()},
      );
      final rawBytes = utf8.encode(packetWithSnapshot.encode());
      final byteLength = rawBytes.length;
      if (byteLength <= safeUdpPayload) {
        _sendControlDatagramBytes(targetAddress, packetWithSnapshot, rawBytes);
        logger.d(
          '[Handoff/LAN] -> command_ack to=$targetAddress from=$fromDeviceId seq=$sequence playing=$isPlaying posMs=$positionMs size=${byteLength}B',
        );
        return;
      }

      // Too large for UDP: send lightweight ack via UDP, then snapshot via TCP
      _sendControlDatagram(
        targetAddress,
        ConnectPacketEnvelope(
          packetType: 'audio.command_ack',
          payload: {
            'from_device_id': fromDeviceId,
            'sequence': sequence,
            'is_playing': isPlaying,
            'position_ms': positionMs,
          },
          metadata: {'ts': DateTime.now().toIso8601String()},
        ),
      );
      logger.d(
        '[Handoff/LAN] -> command_ack to=$targetAddress from=$fromDeviceId seq=$sequence playing=$isPlaying posMs=$positionMs (ack only, snapshot follows via TCP)',
      );
      // Send snapshot via TCP
      try {
        sendSnapshot(
          targetAddress: targetAddress,
          fromDeviceId: fromDeviceId,
          snapshot: snapshot,
        );
      } catch (error) {
        logger.w(
          '[Handoff/LAN] Failed to send snapshot after command_ack',
          error: error,
        );
      }
      return;
    }

    _sendControlDatagram(
      targetAddress,
      ConnectPacketEnvelope(
        packetType: 'audio.command_ack',
        payload: {
          'from_device_id': fromDeviceId,
          'sequence': sequence,
          'is_playing': isPlaying,
          'position_ms': positionMs,
        },
        metadata: {'ts': DateTime.now().toIso8601String()},
      ),
    );
    logger.d(
      '[Handoff/LAN] -> command_ack to=$targetAddress from=$fromDeviceId seq=$sequence playing=$isPlaying posMs=$positionMs',
    );
  }

  @override
  void sendUnlink({
    required String targetAddress,
    required String fromDeviceId,
  }) {
    _sendControlDatagram(
      targetAddress,
      ConnectPacketEnvelope(
        packetType: 'handoff.unlink',
        payload: {'from_device_id': fromDeviceId},
        metadata: {'ts': DateTime.now().toIso8601String()},
      ),
    );
    logger.d('[Handoff/LAN] -> unlink to=$targetAddress from=$fromDeviceId');

    // Close TCP connection to this peer
    _closePeerConnection(targetAddress);
  }

  void _onDiscoverySocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;

    final datagram = _discoverySocket?.receive();
    if (datagram == null) return;

    try {
      final message = utf8.decode(datagram.data);
      final jsonMap = json.decode(message) as Map<String, dynamic>;
      final packet = ConnectPacketEnvelope.fromJson(jsonMap);
      final isHello =
          packet.packetType == 'hello' || packet.packetType == 'connect.hello';
      final isHelloReply =
          packet.packetType == 'hello_reply' ||
          packet.packetType == 'connect.hello_reply';
      final isHeartbeat =
          packet.packetType == 'heartbeat' ||
          packet.packetType == 'connect.heartbeat';
      final isGoodbye =
          packet.packetType == 'goodbye' ||
          packet.packetType == 'connect.goodbye';

      if (!isHello && !isHelloReply && !isHeartbeat && !isGoodbye) {
        return;
      }

      final payload = packet.payload;
      final deviceId = (payload['device_id'] as String?) ?? '';
      if (deviceId.isEmpty) return;
      if (_localDeviceId != null && deviceId == _localDeviceId) return;

      if (isGoodbye) {
        _forgetPeerDevice(deviceId);
        _deviceLeftController.add(deviceId);
        logger.d(
          '[Handoff/LAN] <- goodbye from=$deviceId address=${datagram.address.address}',
        );
        return;
      }

      _rememberPeerDevice(datagram.address.address, deviceId);

      if (isHello) {
        _replyToDiscoveryHello(datagram.address.address, deviceId);
      }

      final rawCartridgeIds = payload['cartridge_device_ids'];
      final cartridgeDeviceIds = <String, String>{};
      if (rawCartridgeIds is Map) {
        rawCartridgeIds.forEach((key, value) {
          final k = key?.toString().trim().toLowerCase() ?? '';
          final v = value?.toString().trim() ?? '';
          if (k.isNotEmpty && v.isNotEmpty) {
            cartridgeDeviceIds[k] = v;
          }
        });
      }

      final device = ConnectDevice(
        id: deviceId,
        name: (payload['name'] as String?) ?? 'Unknown device',
        platform: (payload['platform'] as String?) ?? 'unknown',
        address: datagram.address.address,
        lastSeenAt: DateTime.now(),
        cartridgeDeviceIds: cartridgeDeviceIds.isEmpty
            ? const {}
            : Map.unmodifiable(cartridgeDeviceIds),
      );

      _discoveredDeviceController.add(device);
      logger.d(
        '[Handoff/LAN] <- ${packet.packetType} from=${device.id} name=${device.name} platform=${device.platform} address=${device.address}',
      );
    } catch (error, stackTrace) {
      logger.e(
        '[Connect/LAN] Error parsing incoming discovery packet',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _replyToDiscoveryHello(String targetAddress, String deviceId) {
    final localDeviceId = _localDeviceId;
    final localDeviceName = _localDeviceName;
    final localPlatform = _localPlatform;
    if (localDeviceId == null ||
        localDeviceName == null ||
        localPlatform == null) {
      return;
    }

    final now = DateTime.now();
    final replyKey = '$targetAddress|$deviceId';
    final lastReplyAt = _lastDiscoveryReplyAt[replyKey];
    if (lastReplyAt != null &&
        now.difference(lastReplyAt) < _discoveryReplyThrottle) {
      return;
    }
    _lastDiscoveryReplyAt.remove(replyKey);
    _lastDiscoveryReplyAt[replyKey] = now;
    while (_lastDiscoveryReplyAt.length > 128) {
      _lastDiscoveryReplyAt.remove(_lastDiscoveryReplyAt.keys.first);
    }

    final packet = ConnectPacketEnvelope(
      packetType: 'connect.hello_reply',
      payload: {
        'device_id': localDeviceId,
        'name': localDeviceName,
        'platform': localPlatform,
        'control_port': _controlPort,
        if (_localCartridgeDeviceIds.isNotEmpty)
          'cartridge_device_ids': _localCartridgeDeviceIds,
      },
      metadata: {'ts': now.toIso8601String()},
    );

    final payload = packet.toJson()
      ..addAll({
        'type': 'hello_reply',
        'device_id': localDeviceId,
        'name': localDeviceName,
        'platform': localPlatform,
        'control_port': _controlPort,
        if (_localCartridgeDeviceIds.isNotEmpty)
          'cartridge_device_ids': _localCartridgeDeviceIds,
        'ts': now.toIso8601String(),
      });

    try {
      final dest = InternetAddress.tryParse(targetAddress);
      if (dest == null) {
        logger.w(
          '[Connect/LAN] Invalid discovery reply address: $targetAddress',
        );
      } else {
        _discoverySocket?.send(
          utf8.encode(json.encode(payload)),
          dest,
          _discoveryPort,
        );
      }
    } catch (error) {
      logger.w(
        '[Connect/LAN] Failed to send discovery reply to $targetAddress',
        error: error,
      );
    }
  }

  void _onControlSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;

    final datagram = _controlSocket?.receive();
    if (datagram == null) return;

    final sourceAddress = datagram.address.address;
    final String message;
    try {
      message = utf8.decode(datagram.data, allowMalformed: true);
    } catch (error) {
      logger.w(
        '[Connect/LAN] Failed to decode UDP control datagram from $sourceAddress',
        error: error,
      );
      return;
    }
    unawaited(_handleControlMessage(message, sourceAddress));
  }

  Future<void> _handleControlMessage(
    String message,
    String sourceAddress,
  ) async {
    try {
      final jsonMap =
          (await JsonUtils.decode(message)) as Map<String, dynamic>;
      final packet = ConnectPacketEnvelope.fromJson(jsonMap);
      _rememberPeerDevice(
        sourceAddress,
        packet.payload['from_device_id'] as String?,
      );
      logger.d(
        '[Connect/LAN] control datagram from=$sourceAddress packet=${packet.packetType} from_device_id=${packet.payload['from_device_id'] ?? 'unknown'}',
      );
      _packetRouter.route(
        packet: packet,
        localDeviceId: _localDeviceId ?? '',
        sourceAddress: sourceAddress,
        onPairRequest: _pairRequestController.add,
        onPairResponse: _pairResponseController.add,
        onSnapshotSync: _snapshotController.add,
        onStateDelta: _stateDeltaController.add,
        onPositionPulse: _positionPulseController.add,
        onCommandIntent: _commandIntentController.add,
        onCommandApply: _commandApplyController.add,
        onCommandAck: _commandAckController.add,
        onUnlink: _unlinkController.add,
      );
    } catch (error) {
      logger.w('[Handoff/LAN] Failed to parse control datagram', error: error);
    }
  }

  @override
  void broadcastDiscovery() {
    _broadcastDiscovery();
  }

  void _sendHeartbeatsToKnownPeers() {
    if (_peerAddressByDeviceId.isEmpty) return;
    final socket = _discoverySocket;
    final localDeviceId = _localDeviceId;
    final localDeviceName = _localDeviceName;
    final localPlatform = _localPlatform;
    if (socket == null ||
        localDeviceId == null ||
        localDeviceName == null ||
        localPlatform == null) {
      return;
    }

    final packet = ConnectPacketEnvelope(
      packetType: 'connect.heartbeat',
      payload: {
        'device_id': localDeviceId,
        'name': localDeviceName,
        'platform': localPlatform,
        if (_localCartridgeDeviceIds.isNotEmpty)
          'cartridge_device_ids': _localCartridgeDeviceIds,
      },
      metadata: {'ts': DateTime.now().toIso8601String()},
    );
    final payload = packet.toJson()
      ..addAll({
        'type': 'heartbeat',
        'device_id': localDeviceId,
        'name': localDeviceName,
        'platform': localPlatform,
        if (_localCartridgeDeviceIds.isNotEmpty)
          'cartridge_device_ids': _localCartridgeDeviceIds,
        'ts': DateTime.now().toIso8601String(),
      });

    final data = utf8.encode(json.encode(payload));
    final targets = _peerAddressByDeviceId.values.toSet();
    for (final address in targets) {
      try {
        final dest = InternetAddress.tryParse(address);
        if (dest != null && dest.address != '0.0.0.0') {
          socket.send(data, dest, _discoveryPort);
        }
      } catch (error) {
        logger.w('[Connect/LAN] Failed to send heartbeat to $address: $error');
      }
    }
  }

  void _sendGoodbyeToKnownPeers() {
    final socket = _discoverySocket;
    final localDeviceId = _localDeviceId;
    if (socket == null || localDeviceId == null) {
      return;
    }

    final packet = ConnectPacketEnvelope(
      packetType: 'connect.goodbye',
      payload: {
        'device_id': localDeviceId,
      },
      metadata: {'ts': DateTime.now().toIso8601String()},
    );
    final payload = packet.toJson()
      ..addAll({
        'type': 'goodbye',
        'device_id': localDeviceId,
        'ts': DateTime.now().toIso8601String(),
      });

    final data = utf8.encode(json.encode(payload));
    final targets = _peerAddressByDeviceId.values.toSet();
    for (final address in targets) {
      try {
        final dest = InternetAddress.tryParse(address);
        if (dest != null && dest.address != '0.0.0.0') {
          socket.send(data, dest, _discoveryPort);
        }
      } catch (error) {
        logger.w('[Connect/LAN] Failed to send goodbye to $address: $error');
      }
    }
  }

  /// Returns true if [address] is a valid RFC 1918 private IPv4 address.
  @visibleForTesting
  static bool isPrivateIpv4(String address) {
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final octets = parts.map(int.tryParse).toList(growable: false);
    if (octets.any((o) => o == null || o < 0 || o > 255)) return false;
    final a = octets[0]!;
    final b = octets[1]!;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    return false;
  }

  /// Selects the active local private IPv4 address, preferring `en0` (iOS Wi-Fi).
  @visibleForTesting
  static String? selectLocalPrivateIpv4(
    List<({String name, List<String> addresses})> interfaces,
  ) {
    String? fallback;
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!isPrivateIpv4(addr)) continue;
        if (iface.name == 'en0') return addr;
        fallback ??= addr;
      }
    }
    return fallback;
  }

  /// Builds `/24` directed unicast host targets (`.1`–`.254`), excluding self.
  @visibleForTesting
  static List<String> buildSlash24Targets(String localIpv4) {
    final parts = localIpv4.split('.');
    if (parts.length != 4) return const [];
    final octets = parts.map(int.tryParse).toList(growable: false);
    if (octets.any((o) => o == null || o < 0 || o > 255)) return const [];
    final prefix = '${octets[0]}.${octets[1]}.${octets[2]}.';
    final selfOctet = octets[3]!;
    return [
      for (var host = 1; host <= 254; host++)
        if (host != selfOctet) '$prefix$host',
    ];
  }

  Future<void> _scanIosSubnetDiscovery(
    RawDatagramSocket socket,
    List<int> data,
  ) async {
    if (_iosScanInFlight || _stopping) return;
    if (!ConnectivityService.instance.isOnWifiOrEthernet) {
      logger.d('[Connect/LAN] Skipping iOS /24 scan: not on Wi-Fi/Ethernet.');
      return;
    }
    final lastScan = _lastIosScanAt;
    if (lastScan != null &&
        DateTime.now().difference(lastScan) < _iosScanCooldown) {
      logger.d('[Connect/LAN] Skipping iOS /24 scan: cooldown active.');
      return;
    }

    _iosScanInFlight = true;
    _lastIosScanAt = DateTime.now();
    try {
      final rawInterfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final localIp = selectLocalPrivateIpv4([
        for (final iface in rawInterfaces)
          (
            name: iface.name,
            addresses: iface.addresses.map((a) => a.address).toList(),
          ),
      ]);
      if (localIp == null) {
        logger.d(
          '[Connect/LAN] Skipping iOS /24 scan: no private IPv4 interface found.',
        );
        return;
      }

      final targets = buildSlash24Targets(localIp);
      logger.d(
        '[Connect/LAN] Starting iOS paced /24 unicast scan from $localIp (${targets.length} hosts)',
      );

      for (var i = 0; i < targets.length; i += _iosScanBatchSize) {
        if (_stopping || !identical(_discoverySocket, socket)) break;
        final end = (i + _iosScanBatchSize).clamp(0, targets.length);
        var permissionDenied = false;
        for (var j = i; j < end; j++) {
          if (_stopping || !identical(_discoverySocket, socket)) break;
          try {
            socket.send(data, InternetAddress(targets[j]), _discoveryPort);
          } on SocketException catch (e) {
            final osCode = e.osError?.errorCode;
            // EPERM (1) or EACCES (13) indicates Local Network permission denied.
            if (i == 0 && j == 0 && (osCode == 1 || osCode == 13)) {
              logger.w(
                '[Connect/LAN] iOS Local Network permission denied on unicast probe: $e',
              );
              permissionDenied = true;
              break;
            }
          } catch (_) {}
        }
        if (permissionDenied) break;
        if (end < targets.length) {
          await Future.delayed(_iosScanBatchDelay);
        }
      }
    } catch (error) {
      logger.w('[Connect/LAN] iOS /24 discovery scan failed', error: error);
    } finally {
      _iosScanInFlight = false;
    }
  }

  void _broadcastDiscovery() async {
    final socket = _discoverySocket;
    final localDeviceId = _localDeviceId;
    final localDeviceName = _localDeviceName;
    final localPlatform = _localPlatform;
    if (socket == null ||
        localDeviceId == null ||
        localDeviceName == null ||
        localPlatform == null) {
      return;
    }
    final packet = ConnectPacketEnvelope(
      packetType: 'connect.hello',
      payload: {
        'device_id': localDeviceId,
        'name': localDeviceName,
        'platform': localPlatform,
        'control_port': _controlPort,
        if (_localCartridgeDeviceIds.isNotEmpty)
          'cartridge_device_ids': _localCartridgeDeviceIds,
      },
      metadata: {'ts': DateTime.now().toIso8601String()},
    );
    final payload = packet.toJson()
      ..addAll({
        'type': 'hello',
        'device_id': localDeviceId,
        'name': localDeviceName,
        'platform': localPlatform,
        'control_port': _controlPort,
        if (_localCartridgeDeviceIds.isNotEmpty)
          'cartridge_device_ids': _localCartridgeDeviceIds,
        'ts': DateTime.now().toIso8601String(),
      });

    final data = utf8.encode(json.encode(payload));
    if (Platform.isIOS) {
      unawaited(_scanIosSubnetDiscovery(socket, data));
      return;
    }
    try {
      socket.send(data, InternetAddress('255.255.255.255'), _discoveryPort);
    } on SocketException catch (_) {
      logger.e(
        '[Connect/LAN] Failed to broadcast discovery to global broadcast subnet (255.255.255.255).',
      );
    } catch (_) {}
  }

  void _sendControlDatagram(String address, ConnectPacketEnvelope packet) {
    final data = utf8.encode(packet.encode());
    _sendControlDatagramBytes(address, packet, data);
  }

  void _sendControlDatagramBytes(
    String address,
    ConnectPacketEnvelope packet,
    List<int> data,
  ) {
    final socket = _controlSocket;
    if (socket == null) return;

    final dest = InternetAddress.tryParse(address);
    if (dest == null) {
      logger.w(
        '[Connect/LAN] Refusing to send control datagram to invalid address: $address',
      );
      return;
    }
    if (dest.address == '0.0.0.0') {
      logger.w(
        '[Connect/LAN] Refusing to send control datagram to 0.0.0.0 (likely unknown peer)',
      );
      return;
    }

    try {
      logger.d(
        '[Connect/LAN] sending control datagram to=${dest.address} len=${data.length} packet=${packet.packetType}',
      );
      logger.d(
        '[Connect/LAN] about to call socket.send(len=${data.length}, dest=${dest.address}, port=$_controlPort)',
      );
      socket.send(data, dest, _controlPort);
    } catch (error, st) {
      logger.w(
        '[Connect/LAN] Failed to send control datagram to ${dest.address}',
        error: error,
        stackTrace: st,
      );
    }
  }
}

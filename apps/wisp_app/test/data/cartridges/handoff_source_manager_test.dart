// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/sources/cartridges/cartridge_package_model.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';

class _FakeHandoffSource extends HandoffSource {
  @override
  final String id;
  @override
  final String name;
  @override
  final Set<HandoffCapability> capabilities = const {
    HandoffCapability.twoWayControl,
    HandoffCapability.transfer,
    HandoffCapability.remoteVolume,
    HandoffCapability.deviceDiscovery,
  };

  final _clusterCtrl = StreamController<HandoffClusterSnapshot>.broadcast();
  final _statusCtrl = StreamController<HandoffConnectionStatus>.broadcast();
  final _commandCtrl = StreamController<HandoffIncomingCommand>.broadcast();
  final _yieldCtrl = StreamController<String>.broadcast();
  HandoffClusterSnapshot? _latestCluster;
  late HandoffConnectionStatus _status;

  _FakeHandoffSource(this.id, this.name) {
    _status = HandoffConnectionStatus.disconnected(id);
  }

  @override
  Stream<HandoffClusterSnapshot> get clusterStream => _clusterCtrl.stream;
  @override
  Stream<HandoffConnectionStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<HandoffIncomingCommand> get commandStream => _commandCtrl.stream;
  @override
  Stream<String> get yieldStream => _yieldCtrl.stream;
  @override
  HandoffClusterSnapshot? get latestCluster => _latestCluster;
  @override
  HandoffConnectionStatus get status => _status;

  void emitCluster(HandoffClusterSnapshot c) {
    _latestCluster = c;
    _clusterCtrl.add(c);
  }

  void emitStatus(HandoffConnectionStatus s) {
    _status = s;
    _statusCtrl.add(s);
  }

  void emitCommand(HandoffIncomingCommand cmd) => _commandCtrl.add(cmd);
  void emitYield(String reason) => _yieldCtrl.add(reason);

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> isConfigured() async => true;
  @override
  Future<HandoffResult> start({String? deviceName, String? deviceKind}) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> stop() async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> refresh() async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> publishLocalState(HandoffLocalState state) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> transferTo(String deviceId, {bool play = true}) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> sendCommand(
    String action,
    Map<String, dynamic> payload, {
    String? targetDeviceId,
  }) async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> setVolume(String targetDeviceId, double volume01) async =>
      const HandoffResult(ok: true);

  @override
  void dispose() {
    unawaited(_clusterCtrl.close());
    unawaited(_statusCtrl.close());
    unawaited(_commandCtrl.close());
    unawaited(_yieldCtrl.close());
  }
}

void main() {
  group('CartridgePackage handoff metadata', () {
    test('sorts handoff after scrobbling and scores full capabilities as tier 3', () {
      final scrobbler = CartridgePackage.fromJson({
        'id': 'spotify',
        'name': 'Spotify Scrobble',
        'version': '1.0.0',
        'type': 'scrobbling',
      });
      final handoff = CartridgePackage.fromJson({
        'id': 'spotify',
        'name': 'Spotify Connect',
        'version': '1.0.0',
        'type': 'handoff',
        'capabilities': ['two_way_control', 'transfer', 'remote_volume'],
      });

      expect(handoff.type, 'handoff');
      expect(handoff.effectiveCapabilityTier, 3);
      expect(CartridgePackage.comparePackages(scrobbler, handoff), lessThan(0));
    });
  });

  group('HandoffSourceManager', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wisp_handoff_mgr_');
      HandoffSourceManager.instance.resetForTesting();
    });

    tearDown(() async {
      HandoffSourceManager.instance.resetForTesting();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('loads valid handoff cartridge manifest from disk', () async {
      final pkgDir = Directory(p.join(tempDir.path, 'mock_connect'));
      await pkgDir.create(recursive: true);
      await File(p.join(pkgDir.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'id': 'mock_connect',
          'name': 'Mock Connect',
          'version': '1.0.0',
          'type': 'handoff',
          'capabilities': ['two_way_control', 'transfer', 'remote_volume'],
          'permissions': ['network', 'websocket'],
          'supportedSources': ['spotify'],
          'priority': 10,
        }),
      );
      await File(p.join(pkgDir.path, 'index.js')).writeAsString(
        'module.exports = { start: async () => ({ ok: true }), stop: async () => ({ ok: true }), transferTo: async () => ({ ok: true }), sendCommand: async () => ({ ok: true }) };',
      );

      await HandoffSourceManager.instance.loadDiskCartridgesForTesting([tempDir]);
      final loaded = HandoffSourceManager.instance.sources['mock_connect'];
      expect(loaded, isNotNull);
      expect(loaded!.name, 'Mock Connect');
      expect(loaded.supportsTransfer, isTrue);
      expect(loaded.supportsRemoteVolume, isTrue);
      expect(loaded.supportsTwoWayControl, isTrue);
    });

    test('forwards cluster, status, command, and yield events', () async {
      final mgr = HandoffSourceManager.instance;
      final fake = _FakeHandoffSource('fake', 'Fake Connect');
      mgr.registerSourceForTesting(fake);

      final clusters = <HandoffClusterSnapshot>[];
      final statuses = <HandoffConnectionStatus>[];
      final commands = <HandoffIncomingCommand>[];
      final yields = <({String cartridgeId, String reason})>[];
      final subs = [
        mgr.onCluster.listen(clusters.add),
        mgr.onStatus.listen(statuses.add),
        mgr.onCommand.listen(commands.add),
        mgr.onYield.listen(yields.add),
      ];

      fake.emitStatus(
        HandoffConnectionStatus(
          cartridgeId: 'fake',
          state: 'connected',
          localDeviceId: 'local-1',
          updatedAt: DateTime.now(),
        ),
      );
      fake.emitCluster(
        const HandoffClusterSnapshot(
          cartridgeId: 'fake',
          activeDeviceId: 'speaker-1',
          localDeviceId: 'local-1',
          devices: [
            HandoffRemoteDevice(
              cartridgeId: 'fake',
              id: 'speaker-1',
              name: 'Kitchen Speaker',
              kind: HandoffRemoteDeviceKind.speaker,
              isActive: true,
            ),
          ],
          updatedAtMs: 123,
        ),
      );
      fake.emitCommand(
        const HandoffIncomingCommand(cartridgeId: 'fake', action: 'pause'),
      );
      fake.emitYield('remote_device_active');

      await Future<void>.delayed(Duration.zero);

      expect(statuses.single.isConnected, isTrue);
      expect(mgr.latestStatuses['fake']?.isConnected, isTrue);
      expect(clusters.single.devices.single.name, 'Kitchen Speaker');
      expect(mgr.latestClusters['fake']?.activeDeviceId, 'speaker-1');
      expect(commands.single.action, 'pause');
      expect(yields.single.cartridgeId, 'fake');
      expect(yields.single.reason, 'remote_device_active');

      for (final s in subs) {
        await s.cancel();
      }
    });
  });
}

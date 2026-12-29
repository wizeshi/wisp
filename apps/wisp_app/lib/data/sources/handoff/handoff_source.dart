// Copyright © 2026 wizeshi

library;

import 'package:wisp/data/models/handoff_models.dart';

/// Base contract for modular `"handoff"` cartridges (e.g. Spotify Connect).
abstract class HandoffSource {
  String get id;
  String get name;
  String? get description => null;
  String? get serviceId => id;
  Set<HandoffCapability> get capabilities;
  Set<String> get supportedSources => const {};
  int get priority => 0;

  bool get supportsRemoteVolume =>
      capabilities.contains(HandoffCapability.remoteVolume);
  bool get supportsTransfer =>
      capabilities.contains(HandoffCapability.transfer);
  bool get supportsTwoWayControl =>
      capabilities.contains(HandoffCapability.twoWayControl);

  Stream<HandoffClusterSnapshot> get clusterStream;
  Stream<HandoffConnectionStatus> get statusStream;
  Stream<HandoffIncomingCommand> get commandStream;
  Stream<String> get yieldStream;

  HandoffClusterSnapshot? get latestCluster;
  HandoffConnectionStatus get status;

  Future<void> initialize();
  Future<bool> isConfigured();
  Future<HandoffResult> start({String? deviceName, String? deviceKind});
  Future<HandoffResult> stop();
  Future<HandoffResult> refresh();
  Future<HandoffResult> publishLocalState(HandoffLocalState state);
  Future<HandoffResult> transferTo(String deviceId, {bool play = true});
  Future<HandoffResult> sendCommand(
    String action,
    Map<String, dynamic> payload, {
    String? targetDeviceId,
  });
  Future<HandoffResult> setVolume(String targetDeviceId, double volume01);
  void dispose();
}

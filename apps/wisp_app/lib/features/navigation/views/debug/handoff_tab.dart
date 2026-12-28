// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';

import 'debug_components.dart';

class HandoffTab extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const HandoffTab({super.key, required this.padding});

  @override
  Widget build(BuildContext context) {
    final connect = context.watch<ConnectSessionProvider>();
    return WispSingleChildScrollView(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DebugSectionCard(
            title: 'Handoff / Connect State',
            children: [
              DebugMetricGrid(
                minTileWidth: 170,
                maxColumns: 3,
                children: [
                  DebugMetricTile(
                    label: 'Local Device',
                    value: connect.localDeviceName.isEmpty
                        ? 'Unnamed'
                        : connect.localDeviceName,
                    monospace: false,
                  ),
                  DebugMetricTile(
                    label: 'Phase',
                    value: connect.phase.name,
                  ),
                  DebugMetricTile(
                    label: 'Role',
                    value: connect.role.name,
                  ),
                  DebugMetricTile(
                    label: 'Is Linked',
                    value: formatDebugBool(connect.isLinked),
                  ),
                  DebugMetricTile(
                    label: 'Is Host',
                    value: formatDebugBool(connect.isHost),
                  ),
                  DebugMetricTile(
                    label: 'Is Target',
                    value: formatDebugBool(connect.isTarget),
                  ),
                  DebugMetricTile(
                    label: 'Active Link Mode',
                    value: connect.activeLinkMode.name,
                  ),
                  DebugMetricTile(
                    label: 'Discovered Devices',
                    value: connect.discoveredDevices.length.toString(),
                  ),
                  DebugMetricTile(
                    label: 'Linked Speed',
                    value: '${connect.linkedPlaybackSpeed.toStringAsFixed(2)}x',
                  ),
                ],
              ),
              DebugKeyValueRow(
                label: 'Linked Peer',
                value: connect.linkedPeerName ?? 'None',
                monospace: false,
              ),
              DebugKeyValueRow(
                label: 'Active Cartridge',
                value: connect.activeHandoffCartridgeId ?? 'None',
              ),
            ],
          ),
          const SizedBox(height: 12),
          DebugSectionCard(
            title: 'Handoff Cartridges',
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: connect.refreshConnectMenuData,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh'),
                ),
              ),
              if (connect.enabledHandoffCartridges.isEmpty)
                const DebugKeyValueRow(
                  label: 'Cartridges',
                  value: 'None enabled',
                  monospace: false,
                )
              else
                for (final source in connect.enabledHandoffCartridges) ...[
                  DebugKeyValueRow(
                    label: '${source.name} (${source.id})',
                    value:
                        connect.cartridgeStatuses[source.id]?.state ??
                        'disconnected',
                  ),
                  DebugKeyValueRow(
                    label: '  Local Device ID',
                    value:
                        connect.cartridgeStatuses[source.id]?.localDeviceId ??
                        '—',
                  ),
                  DebugKeyValueRow(
                    label: '  Remote Devices',
                    value: connect.cartridgeDevices
                        .where((d) => d.cartridgeId == source.id)
                        .length
                        .toString(),
                  ),
                ],
            ],
          ),
        ],
      ),
    );
  }
}

// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'debug_components.dart';

class CartridgeStateTab extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const CartridgeStateTab({super.key, required this.padding});

  @override
  Widget build(BuildContext context) {
    final metadataManager = context.watch<MetadataManager>();
    final scrobbleManager = context.watch<ScrobbleSourceManager>();
    final scrobbleTracker = context.watch<ScrobbleTrackerService>();
    final cartridges = metadataManager.allCartridges;
    final scrobblers = scrobbleManager.allSources;
    final colors = context.colors;

    return WispSingleChildScrollView(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cartridges.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Center(
                child: Text(
                  'No metadata cartridges registered',
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            )
          else
            for (var i = 0; i < cartridges.length; i++) ...[
              Builder(
                builder: (context) {
                  final cartridge = cartridges[i];
                  return DebugSectionCard(
                    title: cartridge.displayName,
                    leading: CartridgeIcon(
                      cartridgeId: cartridge.cartridgeId,
                      remoteIconUrl: cartridge.iconURL,
                      size: 24,
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (cartridge.isAuthenticated
                                ? debugSuccessColor(context)
                                : debugErrorColor(context))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        cartridge.isAuthenticated
                            ? 'Authenticated'
                            : 'Signed Out',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: cartridge.isAuthenticated
                              ? debugSuccessColor(context)
                              : debugErrorColor(context),
                        ),
                      ),
                    ),
                    children: [
                      DebugMetricGrid(
                        minTileWidth: 170,
                        maxColumns: 3,
                        children: [
                          DebugMetricTile(
                            label: 'Cartridge ID',
                            value: cartridge.cartridgeId,
                            copyable: true,
                          ),
                          DebugMetricTile(
                            label: 'Authenticated',
                            value: formatDebugBool(cartridge.isAuthenticated),
                            valueColor: cartridge.isAuthenticated
                                ? debugSuccessColor(context)
                                : debugErrorColor(context),
                          ),
                          DebugMetricTile(
                            label: 'Loading',
                            value: formatDebugBool(cartridge.isLoading),
                          ),
                        ],
                      ),
                      if (cartridge.userId != null)
                        DebugKeyValueRow(
                          label: 'User ID',
                          value: cartridge.userId!,
                          copyable: true,
                        ),
                      if (cartridge.userDisplayName != null)
                        DebugKeyValueRow(
                          label: 'User Display Name',
                          value: cartridge.userDisplayName!,
                          monospace: false,
                        ),
                      if (cartridge.errorMessage != null)
                        DebugKeyValueRow(
                          label: 'Error Message',
                          value: cartridge.errorMessage!,
                          valueColor: debugErrorColor(context),
                          copyable: true,
                        ),
                    ],
                  );
                },
              ),
              if (i < cartridges.length - 1) const SizedBox(height: 16),
            ],
          const SizedBox(height: 24),
          DebugSectionCard(
            title: 'Scrobbling Cartridges',
            trailing: scrobbleTracker.pendingQueueCount > 0
                ? GenericButton.outlined(
                    onPressed: () => scrobbleTracker.flushRetryQueueNow(),
                    child: Text(
                      'Flush (${scrobbleTracker.pendingQueueCount})',
                    ),
                  )
                : null,
            children: [
              DebugMetricGrid(
                minTileWidth: 170,
                maxColumns: 3,
                children: [
                  DebugMetricTile(
                    label: 'Registered',
                    value: '${scrobblers.length}',
                  ),
                  DebugMetricTile(
                    label: 'Pending Retry Queue',
                    value: '${scrobbleTracker.pendingQueueCount}',
                  ),
                ],
              ),
              if (scrobblers.isEmpty)
                Text(
                  'No scrobbling cartridges registered',
                  style: TextStyle(color: colors.textSecondary),
                )
              else
                for (final s in scrobblers) ...[
                  Builder(
                    builder: (context) {
                      final st = scrobbleTracker.statuses[s.id];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DebugKeyValueRow(
                            label: '${s.name} (${s.id})',
                            value:
                                'caps=[${s.capabilities.map((c) => c.value).join(', ')}] '
                                'sources=[${s.supportedSources.isEmpty ? '*' : s.supportedSources.join(', ')}] '
                                'scrobbled=${st?.scrobbledCount ?? 0}',
                          ),
                          if (st?.lastSuccessAt != null)
                            DebugKeyValueRow(
                              label: '  Last success',
                              value: st!.lastSuccessAt!.toIso8601String(),
                            ),
                          if (st?.lastError != null)
                            DebugKeyValueRow(
                              label: '  Last error',
                              value: st!.lastError!,
                              valueColor: debugErrorColor(context),
                            ),
                        ],
                      );
                    },
                  ),
                ],
            ],
          ),
        ],
      ),
    );
  }
}

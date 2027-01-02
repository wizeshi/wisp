// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/connect/services/connect_packet_models.dart';
import 'package:wisp_audio_output_info/models/types.dart';

import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

class ConnectMenu extends StatefulWidget {
  final VoidCallback onClose;
  final ScrollController? scrollController;
  final bool compact;

  const ConnectMenu({
    super.key,
    required this.onClose,
    this.scrollController,
    this.compact = false,
  });

  @override
  State<ConnectMenu> createState() => _ConnectMenuState();
}

class _ConnectMenuState extends State<ConnectMenu> {
  @override
  void initState() {
    super.initState();
    if (Platform.isIOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<ConnectSessionProvider>().refreshConnectMenuData();
      });
    }
  }

  Future<void> _showSecurityRetryDialog(
    BuildContext context,
    ConnectSessionProvider connect,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final dialogColors = dialogContext.colors;
        return AlertDialog(
          backgroundColor: dialogColors.surfaceElevated,
          title: Text(
            dialogContext.l10n.connectRequestFailed,
            style: TextStyle(color: dialogColors.textPrimary),
          ),
          content: Text(
            dialogContext.l10n.handoffSecurityRetryBody,
            style: TextStyle(color: dialogColors.textSecondary),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                dialogContext.l10n.commonCancel,
                style: TextStyle(color: dialogColors.textSecondary),
              ),
            ),
            GenericFilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                connect.retryRejectedPairingWithLowerSecurity();
              },
              child: Text(
                dialogContext.l10n.commonRetry,
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.onPrimary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    final isMobile = isMobilePlatform;

    return Consumer<ConnectSessionProvider>(
      builder: (context, connect, child) {
        final devices = connect.discoveredDevices
            .where((device) => device.id != connect.localDeviceId)
            .toList();
        final availableOutputs = connect.availableOutputDevices;
        final activeAudioDeviceId =
            connect.activeConnectionKind == ConnectionKind.audio
            ? connect.activeAudioOutputDevice?.id
            : null;
        final errorMessage = connect.errorMessage;
        final securityRetryError =
            connect.errorCode == ConnectErrorCode.securityLevelTooLow;

        final outputDevices = availableOutputs
            .where(
              (device) =>
                  activeAudioDeviceId == null ||
                  device.id != activeAudioDeviceId,
            )
            .toList();

        return Container(
          color: context.colors.canvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ConnectMenuHeader(
                onClose: widget.onClose,
                accent: accent,
                compact: widget.compact,
                deviceName: connect.localDeviceName,
              ),
              const SizedBox(height: 4),
              if (connect.hasPendingSecurityWarning)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _ConnectNoticeCard(
                    accent: context.colors.isDark
                        ? Colors.amber
                        : Colors.amber.shade800,
                    icon: Icons.info_outline,
                    title: context.l10n.connectSecurityWarning,
                    message: connect.pendingSecurityWarningMessage!,
                    actionLabel: context.l10n.commonDismiss,
                    onAction: connect.clearPendingSecurityWarning,
                  ),
                ),
              if (connect.hasPendingSecurityWarning) const SizedBox(height: 12),
              if (errorMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _ConnectNoticeCard(
                    accent: context.colors.isDark
                        ? Colors.redAccent
                        : Colors.red.shade700,
                    icon: Icons.error_outline,
                    title: context.l10n.connectRequestFailed,
                    message: errorMessage,
                    actionLabel: securityRetryError ? context.l10n.commonRetry : context.l10n.commonDismiss,
                    onAction: securityRetryError
                        ? () => _showSecurityRetryDialog(context, connect)
                        : connect.clearErrorMessage,
                  ),
                ),
              if (errorMessage != null) const SizedBox(height: 12),
              if (connect.pendingPairRequest != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _PendingPairRequestCard(
                    connect: connect,
                    accent: accent,
                    request: connect.pendingPairRequest!,
                  ),
                ),
              if (connect.pendingPairRequest != null)
                const SizedBox(height: 12),
              if (connect.hasPendingTrustPrompt)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _PendingTrustPromptCard(
                    connect: connect,
                    accent: accent,
                  ),
                ),
              if (connect.hasPendingTrustPrompt) const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _CurrentOutputCard(
                  connect: connect,
                  accent: accent,
                  compact: widget.compact,
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _HandoffModeSection(connect: connect, accent: accent),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: WispListView(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  children: [
                    if (!isMobile && outputDevices.isNotEmpty) ...[
                      _ListSectionLabel(text: context.l10n.connectAudioOutputs),
                      const SizedBox(height: 8),
                      ...outputDevices.map(
                        (outputDevice) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _OutputDeviceCard(
                            connect: connect,
                            accent: accent,
                            device: outputDevice,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _ListSectionLabel(text: context.l10n.connectHandoffDevices),
                    const SizedBox(height: 8),
                    if (devices.isEmpty)
                      _ListInlineEmpty(
                        accent: accent,
                        text: context.l10n.connectNoHandoffDevices,
                      )
                    else
                      ...devices.map((device) {
                        final isSelected = connect.linkedDeviceId == device.id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _DeviceCard(
                            device: device,
                            selected: isSelected,
                            accent: accent,
                            onTap: () {
                              if (isSelected) {
                                connect.unlink(localResumed: true);
                                return;
                              }

                              // If a pairing request for this device is already pending,
                              // treat tap as cancel; otherwise begin pairing.
                              if (connect.pairingTargetDeviceId == device.id &&
                                  connect.phase == ConnectPhase.pairing) {
                                connect.cancelPairing();
                                return;
                              }

                              connect.beginPairing(
                                device.id,
                                mode: connect.nextOutgoingLinkMode,
                                rememberForDevice:
                                    connect.rememberModeForNextLink,
                              );
                            },
                          ),
                        );
                      }),
                    if (connect.enabledHandoffCartridges.isNotEmpty) ...[
                      for (final cartridge
                          in connect.enabledHandoffCartridges) ...[
                        const SizedBox(height: 12),
                        _ListSectionLabel(text: cartridge.name),
                        const SizedBox(height: 6),
                        Builder(
                          builder: (context) {
                            final status =
                                connect.cartridgeStatuses[cartridge.id];
                            final remoteDevices = connect.cartridgeDevices
                                .where((d) => d.cartridgeId == cartridge.id)
                                .toList(growable: false);
                            final statusText = status == null
                                ? context.l10n.connectStatusNotConnected
                                : switch (status.state) {
                                    'connected' =>
                                      remoteDevices.isEmpty
                                          ? context
                                                .l10n
                                                .handoffStatusConnectedNoDevices
                                          : context.l10n.connectStatusConnected,
                                    'connecting' =>
                                      context.l10n.handoffStatusConnecting,
                                    'reconnecting' =>
                                      context.l10n.handoffStatusReconnecting,
                                    'error' =>
                                      status.message ??
                                          context.l10n.connectStatusError,
                                    _ => context.l10n.handoffStatusDisconnected,
                                  };
                            if (remoteDevices.isEmpty) {
                              return _ListInlineEmpty(
                                accent: accent,
                                text: statusText,
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final device in remoteDevices)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _CartridgeDeviceCard(
                                      device: device,
                                      selected:
                                          connect.activeHandoffCartridgeId ==
                                              cartridge.id &&
                                          connect.linkedDeviceId == device.id,
                                      accent: accent,
                                      onTap: () {
                                        final isSelected =
                                            connect.activeHandoffCartridgeId ==
                                                cartridge.id &&
                                            connect.linkedDeviceId == device.id;
                                        if (isSelected) {
                                          connect.unlink(localResumed: true);
                                        } else {
                                          connect.selectCartridgeDevice(
                                            cartridge.id,
                                            device.id,
                                          );
                                        }
                                      },
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConnectMenuHeader extends StatelessWidget {
  final VoidCallback onClose;
  final Color accent;
  final bool compact;
  final String deviceName;

  const _ConnectMenuHeader({
    required this.onClose,
    required this.accent,
    required this.compact,
    required this.deviceName,
  });

  @override
  Widget build(BuildContext context) {
    final trimmedName = deviceName.trim();
    final title = trimmedName.isEmpty
        ? context.l10n.handoffTitle
        : context.l10n.handoffTitleWithDevice(trimmedName);

    return Padding(
      padding: EdgeInsets.fromLTRB(14, compact ? 8 : 16, 10, 10),
      child: Column(
        children: [
          if (compact) ...[
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.textMuted,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Icon(Icons.cast_connected, size: 20, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: compact ? 18 : 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!compact)
                GenericIconButton(
                  tooltip: context.l10n.commonClose,
                  onPressed: onClose,
                  icon: Icon(Icons.close, color: context.colors.textSecondary),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CurrentOutputCard extends StatefulWidget {
  final ConnectSessionProvider connect;
  final Color accent;
  final bool compact;

  const _CurrentOutputCard({
    required this.connect,
    required this.accent,
    required this.compact,
  });

  @override
  State<_CurrentOutputCard> createState() => _CurrentOutputCardState();
}

class _CurrentOutputCardState extends State<_CurrentOutputCard> {
  final GlobalKey _outputSwitcherKey = GlobalKey();

  void _openOutputSwitcher() {
    Rect? anchorRect;
    final renderObject = _outputSwitcherKey.currentContext?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      anchorRect = renderObject.localToGlobal(Offset.zero) & renderObject.size;
    }
    SystemUi.showOutputSwitcher(anchorRect: anchorRect);
  }

  @override
  Widget build(BuildContext context) {
    final connect = widget.connect;
    final accent = widget.accent;
    final connectionKind = connect.activeConnectionKind;
    final audioDevice = connect.activeAudioOutputDevice;
    final handoffType = connect.linkedDeviceType;

    final isMobile = isMobilePlatform;

    late final Widget icon;
    late final String title;
    late final String subtitle;
    switch (connectionKind) {
      case ConnectionKind.none:
        icon = _LocalOutputIcon(accent: accent);
        title = connect.localDeviceName;
        subtitle = context.l10n.connectThisDevice;
        break;
      case ConnectionKind.audio:
        icon = audioDevice == null
            ? _LocalOutputIcon(accent: accent)
            : _AudioOutputIcon(device: audioDevice, accent: accent);
        final kindLabel =
            audioDevice?.kind.localizedLabel(context.l10n) ??
            context.l10n.connectAudioDevice;
        subtitle = context.l10n.connectThisDeviceSubtitle(kindLabel);
        final name = audioDevice?.name?.trim();
        title = (name == null || name.isEmpty) ? kindLabel : name;
        break;
      case ConnectionKind.handoff:
        final type = handoffType ?? HandoffDeviceType.desktop;
        icon = _HandoffIcon(type: type, accent: accent);
        subtitle = type == HandoffDeviceType.mobile
            ? context.l10n.connectHandoffOnMobile
            : context.l10n.connectHandoffOnDesktop;
        title =
            connect.activeOutputDeviceName ?? context.l10n.connectHandoffDevice;
        break;
    }

    final colors = context.colors;
    final activeRemoteDevice = connect.isCartridgeHandoffActive
        ? connect.activeCartridgeDevice
        : null;
    final isLanHandoffHost =
        connectionKind == ConnectionKind.handoff &&
        !connect.isCartridgeHandoffActive &&
        connect.isHost &&
        connect.isLinked;
    final showRemoteVolume =
        isLanHandoffHost ||
        (activeRemoteDevice != null && activeRemoteDevice.supportsVolume);
    final remoteVolume =
        (connect.activeRemoteVolume ?? activeRemoteDevice?.volume ?? 0.5)
            .clamp(0.0, 1.0);
    final isCompactActionRow = isMobile || widget.compact;
    final compactActionConstraints = isMobile
        ? const BoxConstraints(minWidth: 36, minHeight: 36)
        : null;
    final compactActionPadding = isMobile ? const EdgeInsets.all(6) : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (isMobile)
                GenericIconButton(
                  key: _outputSwitcherKey,
                  tooltip: context.l10n.connectSwitchSystemOutput,
                  constraints: compactActionConstraints,
                  padding: compactActionPadding,
                  onPressed: _openOutputSwitcher,
                  icon: Icon(
                    Icons.output,
                    color: colors.textSecondary,
                    size: 20,
                  ),
                ),
              GenericIconButton(
                tooltip: context.l10n.connectRefreshDevices,
                constraints: compactActionConstraints,
                padding: compactActionPadding,
                onPressed: connect.refreshConnectMenuData,
                icon: Icon(
                  Icons.refresh,
                  color: colors.textSecondary,
                  size: 20,
                ),
              ),
              if (connectionKind == ConnectionKind.handoff)
                isCompactActionRow
                    ? GenericIconButton(
                        tooltip: context.l10n.connectUnlink,
                        constraints: compactActionConstraints,
                        padding: compactActionPadding,
                        onPressed: () => connect.unlink(localResumed: true),
                        icon: Icon(
                          Icons.link_off_rounded,
                          color: colors.textSecondary,
                          size: 20,
                        ),
                      )
                    : GenericTextButton(
                        onPressed: () => connect.unlink(localResumed: true),
                        child: Text(context.l10n.connectUnlink),
                      ),
            ],
          ),
          if (showRemoteVolume)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  GenericIconButton(
                    tooltip: remoteVolume <= 0.001
                        ? context.l10n.playerUnmute
                        : context.l10n.playerMute,
                    onPressed: connect.toggleRemoteMute,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      remoteVolume <= 0.001
                          ? Icons.volume_off_rounded
                          : remoteVolume < 0.5
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                      size: 18,
                      color: remoteVolume <= 0.001 ? colors.textMuted : accent,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: GenericSlider(
                      value: remoteVolume,
                      min: 0,
                      max: 1,
                      divisions: 100,
                      padding: EdgeInsets.zero,
                      trackHeight: 4,
                      minInteractiveHeight: isMobile ? 36 : 28,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                      activeTrackColor: accent,
                      inactiveTrackColor: colors.trackInactive,
                      thumbColor: colors.textPrimary,
                      overlayColor: accent.withValues(alpha: 0.18),
                      onChanged: connect.setRemoteVolume,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '${(remoteVolume * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CartridgeDeviceCard extends StatelessWidget {
  final HandoffRemoteDevice device;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _CartridgeDeviceCard({
    required this.device,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  IconData _deviceIcon() {
    return switch (device.kind) {
      HandoffRemoteDeviceKind.smartphone => Icons.smartphone,
      HandoffRemoteDeviceKind.tablet => Icons.tablet_mac,
      HandoffRemoteDeviceKind.speaker => Icons.speaker,
      HandoffRemoteDeviceKind.tv => Icons.tv,
      HandoffRemoteDeviceKind.avr => Icons.speaker_group,
      HandoffRemoteDeviceKind.gameConsole => Icons.sports_esports,
      HandoffRemoteDeviceKind.castVideo ||
      HandoffRemoteDeviceKind.castAudio => Icons.cast,
      HandoffRemoteDeviceKind.automobile => Icons.directions_car,
      HandoffRemoteDeviceKind.smartwatch => Icons.watch,
      _ => Icons.computer,
    };
  }

  String _localizedDeviceKind(
    AppLocalizations l10n,
    HandoffRemoteDeviceKind kind,
  ) => switch (kind) {
    HandoffRemoteDeviceKind.computer => l10n.handoffDeviceKindComputer,
    HandoffRemoteDeviceKind.tablet => l10n.handoffDeviceKindTablet,
    HandoffRemoteDeviceKind.smartphone => l10n.handoffDeviceKindSmartphone,
    HandoffRemoteDeviceKind.speaker => l10n.handoffDeviceKindSpeaker,
    HandoffRemoteDeviceKind.tv => l10n.handoffDeviceKindTv,
    HandoffRemoteDeviceKind.avr => l10n.handoffDeviceKindAvr,
    HandoffRemoteDeviceKind.stb => l10n.handoffDeviceKindStb,
    HandoffRemoteDeviceKind.audioDongle => l10n.handoffDeviceKindAudioDongle,
    HandoffRemoteDeviceKind.gameConsole => l10n.handoffDeviceKindGameConsole,
    HandoffRemoteDeviceKind.castVideo => l10n.handoffDeviceKindCastVideo,
    HandoffRemoteDeviceKind.castAudio => l10n.handoffDeviceKindCastAudio,
    HandoffRemoteDeviceKind.automobile => l10n.handoffDeviceKindAutomobile,
    HandoffRemoteDeviceKind.smartwatch => l10n.handoffDeviceKindSmartwatch,
    HandoffRemoteDeviceKind.chromebook => l10n.handoffDeviceKindChromebook,
    HandoffRemoteDeviceKind.unknown => l10n.connectRemoteDevice,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final subtitleParts = <String>[
      _localizedDeviceKind(context.l10n, device.kind),
      if (selected)
        context.l10n.connectStatusConnected
      else if (device.isActive)
        context.l10n.handoffStatusActive,
    ];
    return Material(
      color: selected ? accent.withValues(alpha: 0.18) : colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.6)
                  : colors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected
                      ? accent.withValues(alpha: 0.2)
                      : colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _deviceIcon(),
                  color: selected ? accent : colors.textSecondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitleParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected || device.isActive
                            ? accent
                            : colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle : Icons.chevron_right,
                color: selected ? accent : colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListSectionLabel extends StatelessWidget {
  final String text;

  const _ListSectionLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: context.colors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _ListInlineEmpty extends StatelessWidget {
  final Color accent;
  final String text;

  const _ListInlineEmpty({required this.accent, required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_tethering_off, size: 18, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectNoticeCard extends StatelessWidget {
  final Color accent;
  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  const _ConnectNoticeCard({
    required this.accent,
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: GenericTextButton(
                    onPressed: onAction,
                    foregroundColor: accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Text(actionLabel),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OutputDeviceCard extends StatelessWidget {
  final ConnectSessionProvider connect;
  final Color accent;
  final AudioOutputDevice device;

  const _OutputDeviceCard({
    required this.connect,
    required this.accent,
    required this.device,
  });

  @override
  Widget build(BuildContext context) {
    final selected =
        connect.activeConnectionKind == ConnectionKind.audio &&
        connect.activeAudioOutputDevice?.id == device.id;
    final subtitle = device.kind.label;
    final name = device.name?.trim();
    final title = (name == null || name.isEmpty) ? subtitle : name;

    final colors = context.colors;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.18)
          : colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => connect.setActiveAudioOutput(device),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.6)
                  : colors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              _AudioOutputIcon(device: device, accent: accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? accent : colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle : Icons.chevron_right,
                color: selected ? accent : colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HandoffModeSection extends StatelessWidget {
  final ConnectSessionProvider connect;
  final Color accent;

  const _HandoffModeSection({required this.connect, required this.accent});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final onAccent = colors.onColor(accent);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.connectHandoffMode,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<ConnectLinkMode>(
            style: ButtonStyle(
              side: WidgetStateProperty.resolveWith(
                (states) => BorderSide(
                  color: states.contains(WidgetState.selected)
                      ? accent
                      : colors.border,
                ),
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? onAccent
                    : colors.textSecondary,
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? accent.withValues(alpha: 0.92)
                    : Colors.transparent,
              ),
            ),
            segments: [
              ButtonSegment<ConnectLinkMode>(
                value: ConnectLinkMode.fullHandoff,
                label: Text(context.l10n.connectFullHandoff),
              ),
              ButtonSegment<ConnectLinkMode>(
                value: ConnectLinkMode.controlOnly,
                label: Text(context.l10n.connectControlsOnly),
              ),
            ],
            selected: {connect.nextOutgoingLinkMode},
            onSelectionChanged: (selection) {
              connect.setNextOutgoingLinkMode(selection.first);
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.connectRememberNextSession,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              GenericSwitch(
                value: connect.rememberModeForNextLink,
                onChanged: connect.setRememberModeForNextLink,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final ConnectDevice device;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _DeviceCard({
    required this.device,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.18)
          : colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.6)
                  : colors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              _HandoffIcon(
                type: HandoffDeviceTypeUi.fromPlatform(device.platform),
                accent: accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      selected
                          ? context.l10n.connectStatusConnected
                          : device.platform,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? accent : colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Selector<ConnectSessionProvider, bool>(
                selector: (context, connect) =>
                    connect.pairingTargetDeviceId == device.id &&
                    connect.phase == ConnectPhase.pairing,
                builder: (context, isPairingThisDevice, child) {
                  if (!isPairingThisDevice) {
                    return Icon(
                      selected ? Icons.check_circle : Icons.chevron_right,
                      color: selected ? accent : colors.textSecondary,
                    );
                  }

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      RepaintBoundary(
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      GenericIconButton(
                        icon: const Icon(Icons.close, size: 18),
                        color: colors.textSecondary,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () {
                          context.read<ConnectSessionProvider>().cancelPairing();
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingPairRequestCard extends StatelessWidget {
  final ConnectSessionProvider connect;
  final Color accent;
  final ConnectPairRequest request;

  const _PendingPairRequestCard({
    required this.connect,
    required this.accent,
    required this.request,
  });

  @override
  Widget build(BuildContext context) {
    final modeLabel = request.requestedMode == ConnectLinkMode.fullHandoff
        ? context.l10n.connectFullHandoff
        : context.l10n.connectControlsOnly;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.call_received, color: accent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.connectIncomingRequest,
                      style: TextStyle(
                        color: accent,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.l10n.handoffFromDevice(request.fromDeviceName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: context.colors.surfaceSubtle,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              modeLabel,
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GenericOutlinedButton(
                  onPressed: connect.rejectIncomingPair,
                  side: BorderSide(color: context.colors.border),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    context.l10n.connectDecline,
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GenericFilledButton(
                  onPressed: connect.acceptIncomingPair,
                  backgroundColor: accent,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    context.l10n.connectAccept,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PendingTrustPromptCard extends StatelessWidget {
  final ConnectSessionProvider connect;
  final Color accent;

  const _PendingTrustPromptCard({
    required this.connect,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final deviceName = connect.pendingTrustPromptDeviceName ??
        context.l10n.connectThisDeviceLower;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.verified_user_outlined, color: accent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.connectTrustDeviceTitle,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.l10n.handoffAllowAutoConnect(deviceName),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GenericOutlinedButton(
                  onPressed: connect.clearPendingTrustPrompt,
                  side: BorderSide(color: colors.border),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    context.l10n.connectNotNow,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GenericFilledButton(
                  onPressed: () {
                    connect.trustPendingIncomingDevice();
                  },
                  backgroundColor: accent,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    context.l10n.connectTrustDeviceAction,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Icon shell shared by both audio-device and handoff-device tiles.
class _OutputIconShell extends StatelessWidget {
  final IconData icon;
  final Color accent;

  const _OutputIconShell({required this.icon, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: accent, size: 20),
    );
  }
}

/// This device's own default output (no audio-device switch, no handoff).
class _LocalOutputIcon extends StatelessWidget {
  final Color accent;

  const _LocalOutputIcon({required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.play_circle_outline, color: accent, size: 20),
    );
  }
}

class _AudioOutputIcon extends StatelessWidget {
  final AudioOutputDevice device;
  final Color accent;

  const _AudioOutputIcon({required this.device, required this.accent});

  @override
  Widget build(BuildContext context) {
    IconData icon;
    if (device.connectionType == AudioConnectionType.bluetooth ||
        device.connectionType == AudioConnectionType.bluetoothLe) {
      icon = Icons.bluetooth_audio;
    } else {
      icon = switch (device.kind) {
        AudioOutputKind.headphones ||
        AudioOutputKind.headset => Icons.headphones,
        AudioOutputKind.earbuds => Symbols.earbud_case,
        AudioOutputKind.hearingAid => Icons.hearing,
        AudioOutputKind.speakers => Icons.speaker,
        AudioOutputKind.receiver ||
        AudioOutputKind.amplifier ||
        AudioOutputKind.soundbar => Icons.speaker_group,
        AudioOutputKind.television ||
        AudioOutputKind.hdmi ||
        AudioOutputKind.displayPort => Icons.tv,
        AudioOutputKind.lineOut || AudioOutputKind.digitalOut => Icons.cable,
        AudioOutputKind.virtual => Icons.devices_other,
        AudioOutputKind.remote => Icons.cast_connected,
        AudioOutputKind.unknown => Icons.speaker,
      };
    }
    return _OutputIconShell(icon: icon, accent: accent);
  }
}

class _HandoffIcon extends StatelessWidget {
  final HandoffDeviceType type;
  final Color accent;

  const _HandoffIcon({required this.type, required this.accent});

  @override
  Widget build(BuildContext context) {
    final icon = type == HandoffDeviceType.mobile
        ? Symbols.smartphone
        : Symbols.computer;
    return _OutputIconShell(icon: icon, accent: accent);
  }
}

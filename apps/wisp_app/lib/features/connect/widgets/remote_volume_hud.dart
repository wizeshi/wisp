// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';

/// Transient centered square overlay shown on mobile when adjusting remote
/// Handoff volume via hardware volume buttons or the native volume panel.
class RemoteVolumeHudOverlay extends StatefulWidget {
  const RemoteVolumeHudOverlay({super.key});

  @override
  State<RemoteVolumeHudOverlay> createState() => _RemoteVolumeHudOverlayState();
}

class _RemoteVolumeHudOverlayState extends State<RemoteVolumeHudOverlay> {
  StreamSubscription<RemoteVolumeFeedbackEvent>? _subscription;
  RemoteVolumeFeedbackEvent? _event;
  Timer? _hideTimer;
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final connect = context.read<ConnectSessionProvider>();
    _subscription ??= connect.remoteVolumeFeedbackStream.listen(_handleEvent);
  }

  void _handleEvent(RemoteVolumeFeedbackEvent event) {
    if (!mounted) return;
    _hideTimer?.cancel();
    setState(() {
      _event = event;
      _visible = true;
    });
    _hideTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  IconData _resolveIcon(RemoteVolumeFeedbackEvent event) {
    final kind = event.cartridgeDeviceKind;
    if (kind != null) {
      return switch (kind) {
        HandoffRemoteDeviceKind.smartphone => Icons.smartphone_rounded,
        HandoffRemoteDeviceKind.tablet => Icons.tablet_mac_rounded,
        HandoffRemoteDeviceKind.speaker ||
        HandoffRemoteDeviceKind.castAudio ||
        HandoffRemoteDeviceKind.audioDongle => Icons.speaker_rounded,
        HandoffRemoteDeviceKind.tv ||
        HandoffRemoteDeviceKind.stb ||
        HandoffRemoteDeviceKind.castVideo => Icons.tv_rounded,
        HandoffRemoteDeviceKind.avr => Icons.surround_sound_rounded,
        HandoffRemoteDeviceKind.gameConsole => Icons.sports_esports_rounded,
        HandoffRemoteDeviceKind.automobile => Icons.directions_car_rounded,
        HandoffRemoteDeviceKind.smartwatch => Icons.watch_rounded,
        HandoffRemoteDeviceKind.chromebook => Icons.laptop_chromebook_rounded,
        HandoffRemoteDeviceKind.computer ||
        HandoffRemoteDeviceKind.unknown => Icons.computer_rounded,
      };
    }
    return event.handoffType == HandoffDeviceType.mobile
        ? Icons.smartphone_rounded
        : Icons.computer_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    if (event == null) {
      return const SizedBox.shrink();
    }

    final clampedVol = event.volume01.clamp(0.0, 1.0);
    final labelStyle = (Theme.of(context).textTheme.bodyMedium ??
            const TextStyle())
        .copyWith(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.none,
        );
    return IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: AnimatedOpacity(
            opacity: _visible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: AnimatedScale(
              scale: _visible ? 1.0 : 0.92,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: Container(
                width: 164,
                height: 164,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _resolveIcon(event),
                      size: 56,
                      color: Colors.white,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      event.deviceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: labelStyle,
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: clampedVol,
                        minHeight: 6,
                        backgroundColor: Colors.white.withValues(alpha: 0.24),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

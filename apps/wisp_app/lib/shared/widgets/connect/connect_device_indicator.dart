import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';
import 'package:wisp_audio_output_info/models/types.dart';

typedef ConnectDeviceIndicatorBuilder = Widget Function(
  BuildContext context,
  bool showConnectStatus,
  Widget connectStatusWidget,
);

typedef ConnectDeviceIndicatorDetailedBuilder = Widget Function(
  BuildContext context,
  bool showConnectStatus,
  Widget connectStatusWidget,
  String? deviceName,
  IconData? deviceIcon,
);

class ConnectDeviceIndicator extends StatelessWidget {
  final ConnectDeviceIndicatorBuilder? builder;
  final ConnectDeviceIndicatorDetailedBuilder? detailedBuilder;
  final double? height;
  final Color? iconColor;
  final Color? textColor;

  const ConnectDeviceIndicator({
    super.key,
    this.builder,
    this.detailedBuilder,
    this.height,
    this.iconColor,
    this.textColor,
  }) : assert(
         builder != null || detailedBuilder != null,
         'Either builder or detailedBuilder must be provided',
       );

  static IconData _audioIconForKind(AudioOutputKind kind) {
    switch (kind) {
      case AudioOutputKind.speakers:
      case AudioOutputKind.amplifier:
      case AudioOutputKind.soundbar:
      case AudioOutputKind.lineOut:
      case AudioOutputKind.digitalOut:
      case AudioOutputKind.virtual:
      case AudioOutputKind.remote:
        return Icons.speaker;
      case AudioOutputKind.headphones:
      case AudioOutputKind.earbuds:
        return Icons.headphones;
      case AudioOutputKind.headset:
        return Icons.headset;
      case AudioOutputKind.hearingAid:
        return Icons.hearing;
      case AudioOutputKind.receiver:
        return Icons.speaker_phone;
      case AudioOutputKind.television:
      case AudioOutputKind.hdmi:
      case AudioOutputKind.displayPort:
        return Icons.tv;
      case AudioOutputKind.unknown:
        return Icons.question_mark;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.select<
      ConnectSessionProvider,
      ({
        ConnectionKind kind,
        HandoffDeviceType? handoffType,
        String? peerName,
        String? audioName,
        AudioOutputKind? audioKind,
      })
    >(
      (provider) => (
        kind: provider.activeConnectionKind,
        handoffType: provider.linkedDeviceType,
        peerName: provider.linkedPeerName,
        audioName: provider.activeAudioOutputDevice?.name,
        audioKind: provider.activeAudioOutputDevice?.kind,
      ),
    );

    final bool showConnectStatus;
    final String? deviceName;
    final IconData? deviceIcon;

    if (state.kind == ConnectionKind.handoff) {
      showConnectStatus = true;
      deviceName = state.peerName;
      deviceIcon = switch (state.handoffType) {
        HandoffDeviceType.desktop => Icons.computer,
        HandoffDeviceType.mobile => Icons.phone_android,
        null => null,
      };
    } else if (state.kind == ConnectionKind.audio) {
      showConnectStatus = true;
      deviceName = state.audioName;
      deviceIcon =
          state.audioKind != null ? _audioIconForKind(state.audioKind!) : null;
    } else {
      showConnectStatus = false;
      deviceName = null;
      deviceIcon = null;
    }

    const defaultHeight = 17.0;
    final effectiveHeight = height ?? defaultHeight;
    final iconSizeMultiplier = 16 * (effectiveHeight / defaultHeight);
    final textHeightMultiplier = 12 * (effectiveHeight / defaultHeight);

    final colors = context.colors;
    final connectStatusWidget = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          deviceIcon,
          color: iconColor ?? colors.textPrimary,
          size: iconSizeMultiplier,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: MarqueeText(
            text: deviceName ?? "",
            style: TextStyle(
              color: textColor ?? colors.textPrimary,
              fontSize: textHeightMultiplier,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );

    if (detailedBuilder != null) {
      return detailedBuilder!(
        context,
        showConnectStatus,
        connectStatusWidget,
        deviceName,
        deviceIcon,
      );
    }

    return builder!(
      context,
      showConnectStatus,
      connectStatusWidget,
    );
  }
}

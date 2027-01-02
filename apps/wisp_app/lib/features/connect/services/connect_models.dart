// Copyright © 2026 wizeshi

import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp_audio_output_info/models/types.dart';

enum ConnectPhase {
  idle,
  discovering,
  pairing,
  linkedSyncing,
  linkedPlaying,
  unlinking,
  localResumed,
  error,
}

enum ConnectRole { none, host, target }

enum ConnectLinkMode { fullHandoff, controlOnly }

/// The two mutually-exclusive ways playback can leave "this device".
/// Never both at once: picking one always tears down the other.
enum ConnectionKind {
  /// Nothing external is active; playback stays on this device's default
  /// output.
  none,

  /// Local output routing only: the AudioHandler's current output device
  /// has been switched to some other device known to the OS (headphones,
  /// speakers, a display, etc.) via that device's id. No peer is involved.
  audio,

  /// A full Connect handoff/control link to another device on the network.
  handoff,
}

/// The kind of peer device a handoff link is connected to, used purely for
/// display (e.g. choosing an icon/label). Replaces the old
/// ConnectOutputKind.handoffDesktop / handoffMobile split.
enum HandoffDeviceType { mobile, desktop }

extension HandoffDeviceTypeUi on HandoffDeviceType {
  String get label {
    switch (this) {
      case HandoffDeviceType.mobile:
        return 'Mobile';
      case HandoffDeviceType.desktop:
        return 'Desktop';
    }
  }

  /// Best-effort guess from a peer's reported `platform` string
  /// (e.g. 'android', 'ios', 'macos', 'windows', 'linux').
  static HandoffDeviceType fromPlatform(String? platform) {
    switch ((platform ?? '').trim().toLowerCase()) {
      case 'android':
      case 'ios':
      case 'iphone':
      case 'ipad':
        return HandoffDeviceType.mobile;
      default:
        return HandoffDeviceType.desktop;
    }
  }
}

enum HandoffSecurityLevel { keyExchange, pinBased }

extension HandoffSecurityLevelJson on HandoffSecurityLevel {
  String toJson() {
    switch (this) {
      case HandoffSecurityLevel.keyExchange:
        return 'key_exchange';
      case HandoffSecurityLevel.pinBased:
        return 'pin_based';
    }
  }

  static HandoffSecurityLevel fromJson(String? value) {
    switch (value) {
      case 'pin_based':
        return HandoffSecurityLevel.pinBased;
      case 'key_exchange':
      default:
        return HandoffSecurityLevel.keyExchange;
    }
  }

  String get label {
    switch (this) {
      case HandoffSecurityLevel.keyExchange:
        return 'Key-Exchange';
      case HandoffSecurityLevel.pinBased:
        return 'PIN-based';
    }
  }
}

extension ConnectLinkModeJson on ConnectLinkMode {
  String toJson() {
    switch (this) {
      case ConnectLinkMode.controlOnly:
        return 'control_only';
      case ConnectLinkMode.fullHandoff:
        return 'full_handoff';
    }
  }

  static ConnectLinkMode fromJson(String? value) {
    switch (value) {
      case 'control_only':
        return ConnectLinkMode.controlOnly;
      case 'full_handoff':
      default:
        return ConnectLinkMode.fullHandoff;
    }
  }
}

class ConnectDevice {
  final String id;
  final String name;
  final String platform;
  final String? address;
  final DateTime lastSeenAt;
  final Map<String, String> cartridgeDeviceIds;

  const ConnectDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.lastSeenAt,
    this.address,
    this.cartridgeDeviceIds = const {},
  });

  ConnectDevice copyWith({
    String? id,
    String? name,
    String? platform,
    String? address,
    DateTime? lastSeenAt,
    Map<String, String>? cartridgeDeviceIds,
  }) {
    return ConnectDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      address: address ?? this.address,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      cartridgeDeviceIds: cartridgeDeviceIds ?? this.cartridgeDeviceIds,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'platform': platform,
    'address': address,
    'last_seen_at': lastSeenAt.toIso8601String(),
    if (cartridgeDeviceIds.isNotEmpty)
      'cartridge_device_ids': cartridgeDeviceIds,
  };

  factory ConnectDevice.fromJson(Map<String, dynamic> json) {
    return ConnectDevice(
      id: json['id'] as String,
      name: json['name'] as String,
      platform: json['platform'] as String,
      address: json['address'] as String?,
      lastSeenAt: DateTime.parse(json['last_seen_at'] as String),
    );
  }
}

class TrustedDevice {
  final String id;
  final String name;
  final String platform;
  final DateTime trustedAt;
  final DateTime lastConnectionAt;

  const TrustedDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.trustedAt,
    required this.lastConnectionAt,
  });

  TrustedDevice copyWith({
    String? id,
    String? name,
    String? platform,
    DateTime? trustedAt,
    DateTime? lastConnectionAt,
  }) {
    return TrustedDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      trustedAt: trustedAt ?? this.trustedAt,
      lastConnectionAt: lastConnectionAt ?? this.lastConnectionAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'platform': platform,
    'trusted_at': trustedAt.toIso8601String(),
    'last_connection_at': lastConnectionAt.toIso8601String(),
  };

  factory TrustedDevice.fromJson(Map<String, dynamic> json) {
    return TrustedDevice(
      id: json['id'] as String,
      name: json['name'] as String,
      platform: json['platform'] as String,
      trustedAt: DateTime.parse(json['trusted_at'] as String),
      lastConnectionAt: DateTime.parse(json['last_connection_at'] as String),
    );
  }
}

class ConnectPlaybackSnapshot {
  final List<GenericSong> queue;
  final List<GenericSong> originalQueue;
  final int currentIndex;
  final int positionMs;
  final int? durationMs;
  final bool isPlaying;
  final bool shuffleEnabled;
  final String repeatMode;
  final PlaybackContext? playbackContext;
  final double? volume;
  final double? playbackSpeed;
  final Map<String, String> resolvedYoutubeIds;

  const ConnectPlaybackSnapshot({
    required this.queue,
    required this.originalQueue,
    required this.currentIndex,
    required this.positionMs,
    this.durationMs,
    required this.isPlaying,
    required this.shuffleEnabled,
    required this.repeatMode,
    required this.resolvedYoutubeIds,
    this.playbackContext,
    this.volume,
    this.playbackSpeed,
  });

  Map<String, dynamic> toJson() => {
    'queue': queue.map((t) => t.toJson()).toList(),
    'original_queue': originalQueue.map((t) => t.toJson()).toList(),
    'current_index': currentIndex,
    'position_ms': positionMs,
    'duration_ms': durationMs,
    'is_playing': isPlaying,
    'shuffle_enabled': shuffleEnabled,
    'repeat_mode': repeatMode,
    'context': playbackContext?.toJson(),
    'volume': volume,
    if (playbackSpeed != null) 'playback_speed': playbackSpeed,
    'resolved_youtube_ids': resolvedYoutubeIds,
  };

  factory ConnectPlaybackSnapshot.fromJson(Map<String, dynamic> json) {
    final queueJson = (json['queue'] as List<dynamic>? ?? const []);
    final originalQueueJson =
        (json['original_queue'] as List<dynamic>? ?? const []);
    final resolvedIdsJson =
        (json['resolved_youtube_ids'] as Map<String, dynamic>? ?? const {});

    return ConnectPlaybackSnapshot(
      queue: queueJson
          .map((item) => GenericSong.fromJson(item as Map<String, dynamic>))
          .toList(),
      originalQueue: originalQueueJson
          .map((item) => GenericSong.fromJson(item as Map<String, dynamic>))
          .toList(),
      currentIndex: (json['current_index'] as int?) ?? -1,
      positionMs: (json['position_ms'] as int?) ?? 0,
      durationMs:
          (json['duration_ms'] as int?) ??
          (json['duration_ms'] as num?)?.toInt(),
      isPlaying: (json['is_playing'] as bool?) ?? false,
      shuffleEnabled: (json['shuffle_enabled'] as bool?) ?? false,
      repeatMode: (json['repeat_mode'] as String?) ?? 'RepeatMode.off',
      playbackContext: json['context'] is Map<String, dynamic>
          ? PlaybackContext.fromJson(json['context'] as Map<String, dynamic>)
          : null,
      volume: (json['volume'] as num?)?.toDouble(),
      playbackSpeed: (json['playback_speed'] as num?)?.toDouble(),
      resolvedYoutubeIds: resolvedIdsJson.map(
        (key, value) => MapEntry(key, value.toString()),
      ),
    );
  }
}

class ConnectCommandEnvelope {
  final String id;
  final String command;
  final Map<String, dynamic> payload;
  final String originDeviceId;
  final int sequence;
  final DateTime issuedAt;

  const ConnectCommandEnvelope({
    required this.id,
    required this.command,
    required this.payload,
    required this.originDeviceId,
    required this.sequence,
    required this.issuedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'command': command,
    'payload': payload,
    'origin_device_id': originDeviceId,
    'sequence': sequence,
    'issued_at': issuedAt.toIso8601String(),
  };

  factory ConnectCommandEnvelope.fromJson(Map<String, dynamic> json) {
    return ConnectCommandEnvelope(
      id: json['id'] as String,
      command: json['command'] as String,
      payload: (json['payload'] as Map<String, dynamic>? ?? const {}),
      originDeviceId: json['origin_device_id'] as String,
      sequence: (json['sequence'] as int?) ?? 0,
      issuedAt: DateTime.parse(json['issued_at'] as String),
    );
  }
}

/// Delta state update: contains only changed fields.
/// Used for transient updates to avoid full snapshot resync.
class ConnectStateDelta {
  final String deviceId; // Sender device ID for tie-breaker
  final int seq; // Sequence number for ordering
  final int ts; // Sender timestamp in milliseconds (for last-writer-wins)

  // Optional delta fields (present if changed)
  final int? positionMs;
  final int? currentIndex;
  final bool? isPlaying;
  final bool? shuffleEnabled;
  final String? repeatMode;
  final int? durationMs;
  final List<GenericSong>?
  queue; // Full queue if changed; use snapshot for size changes
  final double? volume;
  final double? playbackSpeed;

  const ConnectStateDelta({
    required this.deviceId,
    required this.seq,
    required this.ts,
    this.positionMs,
    this.currentIndex,
    this.isPlaying,
    this.shuffleEnabled,
    this.repeatMode,
    this.durationMs,
    this.queue,
    this.volume,
    this.playbackSpeed,
  });

  Map<String, dynamic> toJson() => {
    'device_id': deviceId,
    'seq': seq,
    'ts': ts,
    if (positionMs != null) 'position_ms': positionMs,
    if (currentIndex != null) 'current_index': currentIndex,
    if (isPlaying != null) 'is_playing': isPlaying,
    if (shuffleEnabled != null) 'shuffle_enabled': shuffleEnabled,
    if (repeatMode != null) 'repeat_mode': repeatMode,
    if (durationMs != null) 'duration_ms': durationMs,
    if (queue != null) 'queue': queue!.map((t) => t.toJson()).toList(),
    if (volume != null) 'volume': volume,
    if (playbackSpeed != null) 'playback_speed': playbackSpeed,
  };

  factory ConnectStateDelta.fromJson(Map<String, dynamic> json) {
    final queueJson = (json['queue'] as List<dynamic>?);
    return ConnectStateDelta(
      deviceId: json['device_id'] as String? ?? '',
      seq: (json['seq'] as int?) ?? 0,
      ts: (json['ts'] as int?) ?? 0,
      positionMs: json['position_ms'] as int?,
      currentIndex: json['current_index'] as int?,
      isPlaying: json['is_playing'] as bool?,
      shuffleEnabled: json['shuffle_enabled'] as bool?,
      repeatMode: json['repeat_mode'] as String?,
      durationMs: json['duration_ms'] as int?,
      queue: queueJson
          ?.map((item) => GenericSong.fromJson(item as Map<String, dynamic>))
          .toList(),
      volume: (json['volume'] as num?)?.toDouble(),
      playbackSpeed: (json['playback_speed'] as num?)?.toDouble(),
    );
  }
}

/// Position pulse: periodic heartbeat from Target to Host for position sync.
/// Sent every 500ms while playing to keep Host's UI interpolation accurate.
class ConnectPositionPulse {
  final String deviceId; // Sender device ID
  final int seq; // Sequence number
  final int ts; // Sender timestamp in milliseconds
  final int positionMs; // Current playback position
  final int? bufferedMs; // Optional: buffered/pre-fetched amount

  const ConnectPositionPulse({
    required this.deviceId,
    required this.seq,
    required this.ts,
    required this.positionMs,
    this.bufferedMs,
  });

  Map<String, dynamic> toJson() => {
    'device_id': deviceId,
    'seq': seq,
    'ts': ts,
    'position_ms': positionMs,
    if (bufferedMs != null) 'buffered_ms': bufferedMs,
  };

  factory ConnectPositionPulse.fromJson(Map<String, dynamic> json) {
    return ConnectPositionPulse(
      deviceId: json['device_id'] as String? ?? '',
      seq: (json['seq'] as int?) ?? 0,
      ts: (json['ts'] as int?) ?? 0,
      positionMs: (json['position_ms'] as int?) ?? 0,
      bufferedMs: json['buffered_ms'] as int?,
    );
  }
}

extension AudioOutputKindUi on AudioOutputKind {
  /// Display label used when a device doesn't report its own name, and as
  /// a grouping label in output-picker UIs.
  String localizedLabel(AppLocalizations l10n) {
    switch (this) {
      case AudioOutputKind.speakers:
        return l10n.audioOutputKindSpeakers;
      case AudioOutputKind.headphones:
        return l10n.audioOutputKindHeadphones;
      case AudioOutputKind.headset:
        return l10n.audioOutputKindHeadset;
      case AudioOutputKind.earbuds:
        return l10n.audioOutputKindEarbuds;
      case AudioOutputKind.hearingAid:
        return l10n.audioOutputKindHearingAid;
      case AudioOutputKind.receiver:
        return l10n.audioOutputKindReceiver;
      case AudioOutputKind.amplifier:
        return l10n.audioOutputKindAmplifier;
      case AudioOutputKind.soundbar:
        return l10n.audioOutputKindSoundbar;
      case AudioOutputKind.television:
        return l10n.audioOutputKindTelevision;
      case AudioOutputKind.lineOut:
        return l10n.audioOutputKindLineOut;
      case AudioOutputKind.digitalOut:
        return l10n.audioOutputKindDigitalOut;
      case AudioOutputKind.hdmi:
        return l10n.audioOutputKindHdmi;
      case AudioOutputKind.displayPort:
        return l10n.audioOutputKindDisplayPort;
      case AudioOutputKind.virtual:
        return l10n.audioOutputKindVirtual;
      case AudioOutputKind.remote:
        return l10n.audioOutputKindRemote;
      case AudioOutputKind.unknown:
        return l10n.playerDeviceLabel;
    }
  }

  String get label {
    switch (this) {
      case AudioOutputKind.speakers:
        return 'Speakers';
      case AudioOutputKind.headphones:
        return 'Headphones';
      case AudioOutputKind.headset:
        return 'Headset';
      case AudioOutputKind.earbuds:
        return 'Earbuds';
      case AudioOutputKind.hearingAid:
        return 'Hearing Aid';
      case AudioOutputKind.receiver:
        return 'Receiver';
      case AudioOutputKind.amplifier:
        return 'Amplifier';
      case AudioOutputKind.soundbar:
        return 'Soundbar';
      case AudioOutputKind.television:
        return 'TV';
      case AudioOutputKind.lineOut:
        return 'Line Out';
      case AudioOutputKind.digitalOut:
        return 'Digital Out';
      case AudioOutputKind.hdmi:
        return 'HDMI';
      case AudioOutputKind.displayPort:
        return 'DisplayPort';
      case AudioOutputKind.virtual:
        return 'Virtual';
      case AudioOutputKind.remote:
        return 'Remote';
      case AudioOutputKind.unknown:
        return 'Device';
    }
  }
}

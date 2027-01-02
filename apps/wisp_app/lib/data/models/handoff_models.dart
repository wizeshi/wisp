// Copyright © 2026 wizeshi

/// Normalized models for modular `"handoff"` cartridges (Spotify Connect, etc.).
library;

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/connect/services/connect_models.dart';

/// Discrete capabilities declared by a `"handoff"` cartridge in `manifest.json`.
enum HandoffCapability {
  twoWayControl('two_way_control'),
  transfer('transfer'),
  remoteVolume('remote_volume'),
  deviceDiscovery('device_discovery');

  final String value;
  const HandoffCapability(this.value);

  static HandoffCapability? tryParse(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final cap in HandoffCapability.values) {
      if (cap.value == normalized || cap.name.toLowerCase() == normalized) {
        return cap;
      }
    }
    return null;
  }

  static Set<HandoffCapability> parseList(dynamic raw) {
    if (raw is! List) {
      return const {
        HandoffCapability.twoWayControl,
        HandoffCapability.transfer,
        HandoffCapability.deviceDiscovery,
      };
    }
    final out = <HandoffCapability>{};
    for (final item in raw) {
      final cap = tryParse(item?.toString() ?? '');
      if (cap != null) out.add(cap);
    }
    return out.isEmpty
        ? const {
            HandoffCapability.twoWayControl,
            HandoffCapability.transfer,
            HandoffCapability.deviceDiscovery,
          }
        : out;
  }
}

/// Device category reported by a remote handoff/Connect cluster.
enum HandoffRemoteDeviceKind {
  computer,
  tablet,
  smartphone,
  speaker,
  tv,
  avr,
  stb,
  audioDongle,
  gameConsole,
  castVideo,
  castAudio,
  automobile,
  smartwatch,
  chromebook,
  unknown;

  static HandoffRemoteDeviceKind tryParse(String? raw) {
    final norm = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    switch (norm) {
      case 'computer':
      case 'desktop':
      case 'webplayer':
        return HandoffRemoteDeviceKind.computer;
      case 'tablet':
      case 'ipad':
        return HandoffRemoteDeviceKind.tablet;
      case 'smartphone':
      case 'phone':
      case 'mobile':
      case 'iphone':
      case 'android':
        return HandoffRemoteDeviceKind.smartphone;
      case 'speaker':
        return HandoffRemoteDeviceKind.speaker;
      case 'tv':
      case 'television':
        return HandoffRemoteDeviceKind.tv;
      case 'avr':
      case 'receiver':
        return HandoffRemoteDeviceKind.avr;
      case 'stb':
        return HandoffRemoteDeviceKind.stb;
      case 'audiodongle':
        return HandoffRemoteDeviceKind.audioDongle;
      case 'gameconsole':
        return HandoffRemoteDeviceKind.gameConsole;
      case 'castvideo':
        return HandoffRemoteDeviceKind.castVideo;
      case 'castaudio':
        return HandoffRemoteDeviceKind.castAudio;
      case 'automobile':
      case 'car':
        return HandoffRemoteDeviceKind.automobile;
      case 'smartwatch':
      case 'watch':
        return HandoffRemoteDeviceKind.smartwatch;
      case 'chromebook':
        return HandoffRemoteDeviceKind.chromebook;
      default:
        return HandoffRemoteDeviceKind.unknown;
    }
  }

  HandoffDeviceType toHandoffDeviceType() {
    switch (this) {
      case HandoffRemoteDeviceKind.smartphone:
      case HandoffRemoteDeviceKind.tablet:
      case HandoffRemoteDeviceKind.smartwatch:
        return HandoffDeviceType.mobile;
      default:
        return HandoffDeviceType.desktop;
    }
  }
}

/// A device discovered in a handoff cartridge's remote cluster.
class HandoffRemoteDevice {
  final String cartridgeId;
  final String id;
  final String name;
  final HandoffRemoteDeviceKind kind;
  final bool isActive;
  final bool isLocal;
  final bool canControl;
  final double? volume; // 0.0 .. 1.0
  final bool supportsVolume;
  final String? brand;
  final String? model;

  const HandoffRemoteDevice({
    required this.cartridgeId,
    required this.id,
    required this.name,
    this.kind = HandoffRemoteDeviceKind.unknown,
    this.isActive = false,
    this.isLocal = false,
    this.canControl = true,
    this.volume,
    this.supportsVolume = true,
    this.brand,
    this.model,
  });

  factory HandoffRemoteDevice.fromJson(
    Map<String, dynamic> json, {
    required String cartridgeId,
  }) {
    final rawVol = (json['volume'] as num?)?.toDouble();
    final clampedVol = rawVol?.clamp(0.0, 1.0);
    return HandoffRemoteDevice(
      cartridgeId: cartridgeId,
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? json['id'] ?? 'Remote Device').toString(),
      kind: HandoffRemoteDeviceKind.tryParse(json['kind']?.toString()),
      isActive: json['isActive'] == true,
      isLocal: json['isLocal'] == true,
      canControl: json['canControl'] != false,
      volume: clampedVol,
      supportsVolume: json['supportsVolume'] != false,
      brand: json['brand']?.toString(),
      model: json['model']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'cartridgeId': cartridgeId,
    'id': id,
    'name': name,
    'kind': kind.name,
    'isActive': isActive,
    'isLocal': isLocal,
    'canControl': canControl,
    if (volume != null) 'volume': volume,
    'supportsVolume': supportsVolume,
    if (brand != null) 'brand': brand,
    if (model != null) 'model': model,
  };
}

/// Normalized track metadata sent across a handoff cartridge boundary.
class HandoffRemoteTrack {
  final String id;
  final String source;
  final String? uri;
  final String title;
  final List<Map<String, String>> artists;
  final Map<String, String>? album;
  final String? thumbnailUrl;
  final int durationMs;

  const HandoffRemoteTrack({
    required this.id,
    required this.source,
    this.uri,
    required this.title,
    this.artists = const [],
    this.album,
    this.thumbnailUrl,
    this.durationMs = 0,
  });

  factory HandoffRemoteTrack.fromJson(
    Map<String, dynamic> json, {
    String fallbackSource = '',
  }) {
    final uri = json['uri']?.toString();
    var id = (json['id'] ?? '').toString();
    var source = (json['source'] ?? '').toString().toLowerCase();
    if (id.isEmpty && uri != null && uri.isNotEmpty) {
      final parts = uri.split(':');
      if (parts.length >= 3) {
        source = source.isEmpty ? parts[0].toLowerCase() : source;
        id = parts.last;
      }
    }
    if (source.isEmpty) source = fallbackSource;

    final rawArtists = json['artists'] as List? ?? const [];
    final artists = rawArtists
        .whereType<Map>()
        .map(
          (a) => {
            'id': (a['id'] ?? '').toString(),
            'name': (a['name'] ?? '').toString(),
          },
        )
        .where((a) => (a['name'] ?? '').isNotEmpty || (a['id'] ?? '').isNotEmpty)
        .toList();

    final rawAlbum = json['album'];
    final album = rawAlbum is Map
        ? {
            'id': (rawAlbum['id'] ?? '').toString(),
            'name': (rawAlbum['name'] ?? '').toString(),
            if (rawAlbum['thumbnailUrl'] != null)
              'thumbnailUrl': rawAlbum['thumbnailUrl'].toString(),
          }
        : null;

    return HandoffRemoteTrack(
      id: id,
      source: source,
      uri: uri,
      title: (json['title'] ?? '').toString(),
      artists: artists,
      album: album,
      thumbnailUrl: json['thumbnailUrl']?.toString(),
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    if (uri != null) 'uri': uri,
    'title': title,
    'artists': artists,
    if (album != null) 'album': album,
    if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
    'durationMs': durationMs,
  };

  /// Converts this remote track into a displayable [GenericSong] fallback
  /// when metadata lookup is unavailable or still pending.
  GenericSong toFallbackSong() {
    final mappedArtists = artists
        .map(
          (a) => GenericSimpleArtist(
            id: a['id'] ?? '',
            source: source,
            name: (a['name']?.isNotEmpty == true) ? a['name']! : 'Unknown Artist',
            thumbnailUrl: '',
          ),
        )
        .toList();
    if (mappedArtists.isEmpty) {
      mappedArtists.add(
        GenericSimpleArtist(
          id: '',
          source: source,
          name: 'Unknown Artist',
          thumbnailUrl: '',
        ),
      );
    }

    final albumMap = album;
    final mappedAlbum = albumMap != null && (albumMap['name']?.isNotEmpty == true)
        ? GenericSimpleAlbum(
            id: albumMap['id'] ?? '',
            source: source,
            title: albumMap['name']!,
            thumbnailUrl: albumMap['thumbnailUrl'] ?? (thumbnailUrl ?? ''),
            artists: mappedArtists,
            label: '',
            releaseDate: DateTime.fromMillisecondsSinceEpoch(0),
          )
        : null;

    return GenericSong(
      id: id,
      source: source,
      title: title.isNotEmpty ? title : id,
      artists: mappedArtists,
      thumbnailUrl: thumbnailUrl ?? '',
      explicit: false,
      album: mappedAlbum,
      durationSecs: durationMs > 0 ? (durationMs / 1000).round() : 0,
    );
  }
}

/// Playback snapshot reported by a remote active device in the cluster.
class HandoffRemotePlayerState {
  final HandoffRemoteTrack? track;
  final List<HandoffRemoteTrack> queue;
  final bool isPlaying;
  final bool isPaused;
  final bool isBuffering;
  final int positionMs;
  final int timestampMs;
  final int durationMs;
  final bool shuffle;
  final String repeatMode; // 'off' | 'context' | 'track'
  final String? contextUri;
  final String? contextTitle;
  final double? volume;

  const HandoffRemotePlayerState({
    this.track,
    this.queue = const [],
    this.isPlaying = false,
    this.isPaused = false,
    this.isBuffering = false,
    this.positionMs = 0,
    this.timestampMs = 0,
    this.durationMs = 0,
    this.shuffle = false,
    this.repeatMode = 'off',
    this.contextUri,
    this.contextTitle,
    this.volume,
  });

  int extrapolatedPositionMs({int? nowMs}) {
    var pos = positionMs;
    if (isPlaying && !isPaused && !isBuffering && timestampMs > 0) {
      final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
      final elapsed = now - timestampMs;
      if (elapsed > 0) {
        pos += elapsed;
      }
    }
    if (pos < 0) pos = 0;
    if (durationMs > 0 && pos > durationMs) pos = durationMs;
    return pos;
  }

  factory HandoffRemotePlayerState.fromJson(
    Map<String, dynamic> json, {
    String fallbackSource = '',
  }) {
    final rawTrack = json['track'];
    final rawQueue = json['queue'] as List? ?? const [];
    final rawVol = (json['volume'] as num?)?.toDouble();
    return HandoffRemotePlayerState(
      track: rawTrack is Map
          ? HandoffRemoteTrack.fromJson(
              rawTrack.cast<String, dynamic>(),
              fallbackSource: fallbackSource,
            )
          : null,
      queue: rawQueue
          .whereType<Map>()
          .map(
            (item) => HandoffRemoteTrack.fromJson(
              item.cast<String, dynamic>(),
              fallbackSource: fallbackSource,
            ),
          )
          .toList(),
      isPlaying: json['isPlaying'] == true,
      isPaused: json['isPaused'] == true,
      isBuffering: json['isBuffering'] == true,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      shuffle: json['shuffle'] == true,
      repeatMode: (json['repeatMode'] ?? 'off').toString().toLowerCase(),
      contextUri: json['contextUri']?.toString(),
      contextTitle: json['contextTitle']?.toString(),
      volume: rawVol?.clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toJson() => {
    if (track != null) 'track': track!.toJson(),
    'queue': queue.map((q) => q.toJson()).toList(),
    'isPlaying': isPlaying,
    'isPaused': isPaused,
    'isBuffering': isBuffering,
    'positionMs': positionMs,
    'timestampMs': timestampMs,
    'durationMs': durationMs,
    'shuffle': shuffle,
    'repeatMode': repeatMode,
    if (contextUri != null) 'contextUri': contextUri,
    if (contextTitle != null) 'contextTitle': contextTitle,
    if (volume != null) 'volume': volume,
  };
}

/// Full cluster snapshot emitted by a handoff cartridge.
class HandoffClusterSnapshot {
  final String cartridgeId;
  final String? activeDeviceId;
  final String? localDeviceId;
  final List<HandoffRemoteDevice> devices;
  final HandoffRemotePlayerState? remotePlayer;
  final int updatedAtMs;

  const HandoffClusterSnapshot({
    required this.cartridgeId,
    this.activeDeviceId,
    this.localDeviceId,
    this.devices = const [],
    this.remotePlayer,
    required this.updatedAtMs,
  });

  HandoffRemoteDevice? get activeDevice {
    final targetId = activeDeviceId;
    if (targetId == null || targetId.isEmpty) return null;
    for (final d in devices) {
      if (d.id == targetId) return d;
    }
    return null;
  }

  factory HandoffClusterSnapshot.fromJson(
    Map<String, dynamic> json, {
    required String cartridgeId,
    String fallbackSource = '',
  }) {
    final rawDevices = json['devices'] as List? ?? const [];
    final rawPlayer = json['remotePlayer'];
    return HandoffClusterSnapshot(
      cartridgeId: cartridgeId,
      activeDeviceId: json['activeDeviceId']?.toString(),
      localDeviceId: json['localDeviceId']?.toString(),
      devices: rawDevices
          .whereType<Map>()
          .map(
            (d) => HandoffRemoteDevice.fromJson(
              d.cast<String, dynamic>(),
              cartridgeId: cartridgeId,
            ),
          )
          .where((d) => d.id.isNotEmpty)
          .toList(),
      remotePlayer: rawPlayer is Map
          ? HandoffRemotePlayerState.fromJson(
              rawPlayer.cast<String, dynamic>(),
              fallbackSource: fallbackSource,
            )
          : null,
      updatedAtMs:
          (json['updatedAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Connection lifecycle state reported by a handoff cartridge.
class HandoffConnectionStatus {
  final String cartridgeId;
  final String state; // disconnected | connecting | connected | reconnecting | error
  final String? localDeviceId;
  final String? connectionId;
  final String? message;
  final DateTime updatedAt;

  const HandoffConnectionStatus({
    required this.cartridgeId,
    required this.state,
    this.localDeviceId,
    this.connectionId,
    this.message,
    required this.updatedAt,
  });

  factory HandoffConnectionStatus.disconnected(String cartridgeId) {
    return HandoffConnectionStatus(
      cartridgeId: cartridgeId,
      state: 'disconnected',
      updatedAt: DateTime.now(),
    );
  }

  bool get isConnected => state == 'connected';

  factory HandoffConnectionStatus.fromJson(
    Map<String, dynamic> json, {
    required String cartridgeId,
  }) {
    return HandoffConnectionStatus(
      cartridgeId: cartridgeId,
      state: (json['state'] ?? 'disconnected').toString().toLowerCase(),
      localDeviceId: json['localDeviceId']?.toString(),
      connectionId: json['connectionId']?.toString(),
      message: json['message']?.toString(),
      updatedAt: DateTime.now(),
    );
  }
}

/// Normalized inbound playback command targeting this wisp device.
class HandoffIncomingCommand {
  final String cartridgeId;
  final String action;
  final Map<String, dynamic> payload;
  final String? senderDeviceId;
  final String? messageIdent;

  const HandoffIncomingCommand({
    required this.cartridgeId,
    required this.action,
    this.payload = const {},
    this.senderDeviceId,
    this.messageIdent,
  });

  factory HandoffIncomingCommand.fromJson(
    Map<String, dynamic> json, {
    required String cartridgeId,
  }) {
    final rawPayload = json['payload'];
    return HandoffIncomingCommand(
      cartridgeId: cartridgeId,
      action: (json['action'] ?? '').toString().toLowerCase(),
      payload: rawPayload is Map
          ? rawPayload.cast<String, dynamic>()
          : const {},
      senderDeviceId: json['senderDeviceId']?.toString(),
      messageIdent: json['messageIdent']?.toString(),
    );
  }
}

/// Local player state pushed outbound to a handoff cartridge.
class HandoffLocalState {
  final bool isPlaying;
  final bool isPaused;
  final bool isBuffering;
  final int positionMs;
  final int durationMs;
  final bool shuffle;
  final String repeatMode; // 'off' | 'context' | 'track'
  final double volume; // 0.0 .. 1.0
  final HandoffRemoteTrack? track;
  final List<HandoffRemoteTrack> prevTracks;
  final List<HandoffRemoteTrack> nextTracks;
  final String? contextType;
  final String? contextId;
  final String? contextSource;
  final String? contextUri;
  final String? contextName;
  final int contextIndex;
  final int timestampMs;

  const HandoffLocalState({
    required this.isPlaying,
    required this.isPaused,
    this.isBuffering = false,
    required this.positionMs,
    required this.durationMs,
    required this.shuffle,
    required this.repeatMode,
    required this.volume,
    this.track,
    this.prevTracks = const [],
    this.nextTracks = const [],
    this.contextType,
    this.contextId,
    this.contextSource,
    this.contextUri,
    this.contextName,
    this.contextIndex = 0,
    required this.timestampMs,
  });

  Map<String, dynamic> toJson() => {
    'isPlaying': isPlaying,
    'isPaused': isPaused,
    'isBuffering': isBuffering,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'shuffle': shuffle,
    'repeatMode': repeatMode,
    'volume': volume.clamp(0.0, 1.0),
    if (track != null) 'track': track!.toJson(),
    'prevTracks': prevTracks.map((t) => t.toJson()).toList(),
    'nextTracks': nextTracks.map((t) => t.toJson()).toList(),
    if (contextType != null) 'contextType': contextType,
    if (contextId != null) 'contextId': contextId,
    if (contextSource != null) 'contextSource': contextSource,
    if (contextUri != null) 'contextUri': contextUri,
    if (contextName != null && contextName!.isNotEmpty)
      'contextName': contextName,
    'contextIndex': contextIndex,
    'timestampMs': timestampMs,
  };
}

/// Outcome returned by handoff cartridge control methods.
class HandoffResult {
  final bool ok;
  final int? status;
  final String? error;
  final Map<String, dynamic>? data;

  const HandoffResult({
    required this.ok,
    this.status,
    this.error,
    this.data,
  });

  factory HandoffResult.fromJs(dynamic raw) {
    if (raw is bool) {
      return HandoffResult(ok: raw);
    }
    if (raw is Map) {
      final map = raw.cast<String, dynamic>();
      return HandoffResult(
        ok: map['ok'] == true,
        status: (map['status'] as num?)?.toInt(),
        error: map['error']?.toString(),
        data: map,
      );
    }
    return const HandoffResult(ok: true);
  }
}

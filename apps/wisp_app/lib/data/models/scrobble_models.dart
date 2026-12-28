// Copyright © 2026 wizeshi

/// Normalized models for scrobbling cartridges (Spotify, ListenBrainz, Last.fm, etc.).
library;

/// Discrete capabilities declared by a `"scrobbling"` cartridge in `manifest.json`.
enum ScrobbleCapability {
  scrobble('scrobble'),
  nowPlaying('now_playing'),
  presence('presence'),
  playHistory('play_history');

  final String value;
  const ScrobbleCapability(this.value);

  static ScrobbleCapability? tryParse(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final cap in ScrobbleCapability.values) {
      if (cap.value == normalized || cap.name.toLowerCase() == normalized) {
        return cap;
      }
    }
    return null;
  }

  static Set<ScrobbleCapability> parseList(dynamic raw) {
    if (raw is! List) return const {ScrobbleCapability.scrobble};
    final out = <ScrobbleCapability>{};
    for (final item in raw) {
      final cap = tryParse(item?.toString() ?? '');
      if (cap != null) out.add(cap);
    }
    return out.isEmpty ? const {ScrobbleCapability.scrobble} : out;
  }
}

/// Reason a scrobble event was emitted by the host tracker.
enum ScrobbleReason {
  trackDone('track_done'),
  skipped('skipped'),
  stopped('stopped'),
  shutdown('shutdown');

  final String value;
  const ScrobbleReason(this.value);

  String toJson() => value;

  static ScrobbleReason fromJson(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final reason in ScrobbleReason.values) {
      if (reason.value == normalized ||
          reason.name.toLowerCase() == normalized) {
        return reason;
      }
    }
    return ScrobbleReason.trackDone;
  }
}

/// Normalized track playback metadata sent to `updateNowPlaying(payload)`.
class NowPlayingPayload {
  final String trackId;
  final String source;
  final String? uri;
  final String title;
  final List<Map<String, String>> artists;
  final Map<String, String>? album;
  final int durationMs;
  final int startedAtMs;
  final String? contextType;
  final String? contextId;
  final String? contextSource;
  final String? contextUri;
  final int? contextIndex;
  final bool shuffle;

  const NowPlayingPayload({
    required this.trackId,
    required this.source,
    this.uri,
    required this.title,
    required this.artists,
    this.album,
    required this.durationMs,
    required this.startedAtMs,
    this.contextType,
    this.contextId,
    this.contextSource,
    this.contextUri,
    this.contextIndex,
    this.shuffle = false,
  });

  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'source': source,
    if (uri != null) 'uri': uri,
    'title': title,
    'artists': artists,
    if (album != null) 'album': album,
    'durationMs': durationMs,
    'startedAtMs': startedAtMs,
    if (contextType != null) 'contextType': contextType,
    if (contextId != null) 'contextId': contextId,
    if (contextSource != null) 'contextSource': contextSource,
    if (contextUri != null) 'contextUri': contextUri,
    if (contextIndex != null) 'contextIndex': contextIndex,
    'shuffle': shuffle,
  };

  factory NowPlayingPayload.fromJson(Map<String, dynamic> json) {
    final rawArtists = json['artists'] as List? ?? const [];
    final artists = rawArtists
        .whereType<Map>()
        .map(
          (a) => {
            'id': (a['id'] ?? '').toString(),
            'name': (a['name'] ?? '').toString(),
          },
        )
        .toList();
    final rawAlbum = json['album'];
    final album = rawAlbum is Map
        ? {
            'id': (rawAlbum['id'] ?? '').toString(),
            'name': (rawAlbum['name'] ?? '').toString(),
          }
        : null;
    return NowPlayingPayload(
      trackId: (json['trackId'] ?? '').toString(),
      source: (json['source'] ?? '').toString().toLowerCase(),
      uri: json['uri']?.toString(),
      title: (json['title'] ?? '').toString(),
      artists: artists,
      album: album,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      startedAtMs: (json['startedAtMs'] as num?)?.toInt() ?? 0,
      contextType: json['contextType']?.toString(),
      contextId: json['contextId']?.toString(),
      contextSource: json['contextSource']?.toString(),
      contextUri: json['contextUri']?.toString(),
      contextIndex: (json['contextIndex'] as num?)?.toInt(),
      shuffle: json['shuffle'] == true,
    );
  }
}

/// Normalized completed-play metadata sent to `scrobble(payload)`.
class ScrobblePayload extends NowPlayingPayload {
  final int listenedMs;
  final int endedAtMs;
  final ScrobbleReason reason;

  const ScrobblePayload({
    required super.trackId,
    required super.source,
    super.uri,
    required super.title,
    required super.artists,
    super.album,
    required super.durationMs,
    required super.startedAtMs,
    super.contextType,
    super.contextId,
    super.contextSource,
    super.contextUri,
    super.contextIndex,
    super.shuffle = false,
    required this.listenedMs,
    required this.endedAtMs,
    required this.reason,
  });

  String get dedupeKey => '$source:$trackId:$startedAtMs';

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'listenedMs': listenedMs,
    'endedAtMs': endedAtMs,
    'reason': reason.toJson(),
  };

  factory ScrobblePayload.fromJson(Map<String, dynamic> json) {
    final base = NowPlayingPayload.fromJson(json);
    return ScrobblePayload(
      trackId: base.trackId,
      source: base.source,
      uri: base.uri,
      title: base.title,
      artists: base.artists,
      album: base.album,
      durationMs: base.durationMs,
      startedAtMs: base.startedAtMs,
      contextType: base.contextType,
      contextId: base.contextId,
      contextSource: base.contextSource,
      contextUri: base.contextUri,
      contextIndex: base.contextIndex,
      shuffle: base.shuffle,
      listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
      endedAtMs: (json['endedAtMs'] as num?)?.toInt() ?? 0,
      reason: ScrobbleReason.fromJson(json['reason']?.toString()),
    );
  }
}

/// Outcome returned by a scrobbling cartridge's `scrobble` or `updateNowPlaying`.
class ScrobbleResult {
  final bool ok;
  final bool retryable;
  final int? status;
  final String? error;

  const ScrobbleResult({
    required this.ok,
    this.retryable = false,
    this.status,
    this.error,
  });

  factory ScrobbleResult.fromJs(dynamic raw) {
    if (raw is bool) {
      return ScrobbleResult(ok: raw);
    }
    if (raw is Map) {
      final map = raw.cast<String, dynamic>();
      final ok = map['ok'] == true;
      return ScrobbleResult(
        ok: ok,
        retryable: !ok && map['retryable'] == true,
        status: (map['status'] as num?)?.toInt(),
        error: map['error']?.toString(),
      );
    }
    return const ScrobbleResult(
      ok: false,
      retryable: false,
      error: 'Invalid response from scrobbling cartridge',
    );
  }

  Map<String, dynamic> toJson() => {
    'ok': ok,
    if (retryable) 'retryable': retryable,
    if (status != null) 'status': status,
    if (error != null) 'error': error,
  };
}

/// Runtime status snapshot for a single scrobbling cartridge.
class ScrobbleCartridgeStatus {
  final String cartridgeId;
  final DateTime? lastSuccessAt;
  final String? lastError;
  final int? lastStatusCode;
  final int scrobbledCount;

  const ScrobbleCartridgeStatus({
    required this.cartridgeId,
    this.lastSuccessAt,
    this.lastError,
    this.lastStatusCode,
    this.scrobbledCount = 0,
  });

  ScrobbleCartridgeStatus copyWith({
    DateTime? lastSuccessAt,
    String? lastError,
    bool clearError = false,
    int? lastStatusCode,
    int? scrobbledCount,
  }) {
    return ScrobbleCartridgeStatus(
      cartridgeId: cartridgeId,
      lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
      lastStatusCode: lastStatusCode ?? this.lastStatusCode,
      scrobbledCount: scrobbledCount ?? this.scrobbledCount,
    );
  }
}

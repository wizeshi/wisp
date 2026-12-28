// Copyright © 2026 wizeshi

library;

import 'package:wisp/data/models/scrobble_models.dart';

/// Abstract contract for modular scrobbling cartridges (Spotify, ListenBrainz, Last.fm, etc.).
abstract class ScrobbleSource {
  String get id;
  String get name;
  String? get description;
  String? get serviceId;
  Set<ScrobbleCapability> get capabilities;

  /// Allowed track sources (lowercase). Empty or containing `'*'` accepts all sources.
  Set<String> get supportedSources;

  int get priority;

  bool supportsSource(String source) {
    if (supportedSources.isEmpty || supportedSources.contains('*')) {
      return true;
    }
    return supportedSources.contains(source.trim().toLowerCase());
  }

  bool get supportsNowPlaying =>
      capabilities.contains(ScrobbleCapability.nowPlaying) ||
      capabilities.contains(ScrobbleCapability.presence);

  Future<void> initialize();

  Future<bool> isConfigured();

  Future<ScrobbleResult> scrobble(ScrobblePayload payload);

  Future<ScrobbleResult> updateNowPlaying(NowPlayingPayload payload);

  void dispose();
}

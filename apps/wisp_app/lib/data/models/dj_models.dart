// Copyright © 2026 wizeshi

library;

import 'package:wisp/data/models/metadata_models.dart';

/// Reason passed to a metadata cartridge's `nextDJSegment` method.
enum DJSegmentReason {
  continueSession('continue'),
  switchVibe('switch_vibe'),
  prompt('prompt');

  final String id;
  const DJSegmentReason(this.id);

  String toJson() => id;

  static DJSegmentReason fromString(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase().replaceAll('-', '_');
    for (final value in DJSegmentReason.values) {
      if (value.id == normalized || value.name.toLowerCase() == normalized) {
        return value;
      }
    }
    return DJSegmentReason.continueSession;
  }
}

/// Capabilities and availability reported by a DJ-capable metadata cartridge.
class DJCapabilities {
  final bool available;
  final String providerId;
  final String displayName;
  final bool supportsPrompts;
  final bool supportsVibeSwitch;
  final bool supportsCommentary;
  final List<String> suggestions;
  final bool transientError;
  final String? unavailableReason;

  const DJCapabilities({
    required this.available,
    required this.providerId,
    required this.displayName,
    this.supportsPrompts = true,
    this.supportsVibeSwitch = true,
    this.supportsCommentary = false,
    this.suggestions = const <String>[],
    this.transientError = false,
    this.unavailableReason,
  });

  DJCapabilities copyWith({
    bool? available,
    String? providerId,
    String? displayName,
    bool? supportsPrompts,
    bool? supportsVibeSwitch,
    bool? supportsCommentary,
    List<String>? suggestions,
    bool? transientError,
    String? unavailableReason,
  }) {
    return DJCapabilities(
      available: available ?? this.available,
      providerId: providerId ?? this.providerId,
      displayName: displayName ?? this.displayName,
      supportsPrompts: supportsPrompts ?? this.supportsPrompts,
      supportsVibeSwitch: supportsVibeSwitch ?? this.supportsVibeSwitch,
      supportsCommentary: supportsCommentary ?? this.supportsCommentary,
      suggestions: suggestions ?? this.suggestions,
      transientError: transientError ?? this.transientError,
      unavailableReason: unavailableReason ?? this.unavailableReason,
    );
  }

  Map<String, dynamic> toJson() => {
    'available': available,
    'providerId': providerId,
    'displayName': displayName,
    'supportsPrompts': supportsPrompts,
    'supportsVibeSwitch': supportsVibeSwitch,
    'supportsCommentary': supportsCommentary,
    'suggestions': suggestions,
    'transientError': transientError,
    if (unavailableReason != null) 'unavailableReason': unavailableReason,
  };

  factory DJCapabilities.fromJson(
    Map<String, dynamic> json, {
    String fallbackProviderId = '',
    String fallbackDisplayName = '',
  }) {
    final rawSuggestions = json['suggestions'];
    final suggestions = rawSuggestions is List
        ? rawSuggestions
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList(growable: false)
        : const <String>[];
    final providerId = (json['providerId'] ?? json['provider_id'] ?? '')
        .toString()
        .trim();
    final displayName = (json['displayName'] ?? json['display_name'] ?? '')
        .toString()
        .trim();
    final reason = (json['unavailableReason'] ?? json['unavailable_reason'])
        ?.toString()
        .trim();

    return DJCapabilities(
      available: json['available'] == true,
      providerId: providerId.isNotEmpty ? providerId : fallbackProviderId,
      displayName: displayName.isNotEmpty ? displayName : fallbackDisplayName,
      supportsPrompts:
          (json['supportsPrompts'] ?? json['supports_prompts']) != false,
      supportsVibeSwitch:
          (json['supportsVibeSwitch'] ?? json['supports_vibe_switch']) != false,
      supportsCommentary:
          (json['supportsCommentary'] ?? json['supports_commentary']) == true,
      suggestions: suggestions,
      transientError:
          (json['transientError'] ?? json['transient_error']) == true,
      unavailableReason: (reason != null && reason.isNotEmpty) ? reason : null,
    );
  }
}

/// A single page of tracks (and optional narration clips) returned by a DJ cartridge.
class DJSessionPage {
  final String sessionId;
  final String providerId;
  final List<GenericSong> tracks;
  final Map<String, dynamic>? nextCursor;
  final String? message;
  final bool missedVoice;
  final bool hasMore;
  final String? contextId;
  final String? contextName;

  const DJSessionPage({
    required this.sessionId,
    required this.providerId,
    required this.tracks,
    this.nextCursor,
    this.message,
    this.missedVoice = false,
    bool? hasMore,
    this.contextId,
    this.contextName,
  }) : hasMore = hasMore ?? (nextCursor != null && nextCursor.length > 0);

  Map<String, dynamic> toJson() => {
    'sessionId': sessionId,
    'providerId': providerId,
    'tracks': tracks.map((t) => t.toJson()).toList(growable: false),
    if (nextCursor != null) 'nextCursor': nextCursor,
    if (message != null) 'message': message,
    'missedVoice': missedVoice,
    'hasMore': hasMore,
    if (contextId != null) 'contextId': contextId,
    if (contextName != null) 'contextName': contextName,
  };

  factory DJSessionPage.fromJson(
    Map<String, dynamic> json, {
    String fallbackProviderId = '',
  }) {
    final rawTracks = json['tracks'];
    final tracks = rawTracks is List
        ? rawTracks
              .whereType<Map>()
              .map((m) => GenericSong.fromJson(m.cast<String, dynamic>()))
              .toList(growable: false)
        : const <GenericSong>[];

    final rawCursor = json['nextCursor'] ?? json['next_cursor'] ?? json['cursor'];
    final nextCursor = rawCursor is Map
        ? rawCursor.cast<String, dynamic>()
        : null;

    final providerId = (json['providerId'] ?? json['provider_id'] ?? '')
        .toString()
        .trim();
    final sessionId = (json['sessionId'] ?? json['session_id'] ?? '')
        .toString()
        .trim();
    final message = json['message']?.toString().trim();
    final explicitHasMore = json['hasMore'] ?? json['has_more'];
    final contextId = (json['contextId'] ?? json['context_id'])
        ?.toString()
        .trim();
    final contextName = (json['contextName'] ?? json['context_name'])
        ?.toString()
        .trim();

    return DJSessionPage(
      sessionId: sessionId,
      providerId: providerId.isNotEmpty ? providerId : fallbackProviderId,
      tracks: tracks,
      nextCursor: (nextCursor != null && nextCursor.isNotEmpty)
          ? nextCursor
          : null,
      message: (message != null && message.isNotEmpty) ? message : null,
      missedVoice: (json['missedVoice'] ?? json['missed_voice']) == true,
      hasMore: explicitHasMore is bool
          ? explicitHasMore
          : (nextCursor != null && nextCursor.isNotEmpty),
      contextId: (contextId != null && contextId.isNotEmpty) ? contextId : null,
      contextName: (contextName != null && contextName.isNotEmpty)
          ? contextName
          : null,
    );
  }
}

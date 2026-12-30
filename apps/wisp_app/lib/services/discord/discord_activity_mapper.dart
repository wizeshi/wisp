// Copyright © 2026 wizeshi

library;

import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/js_metadata_source.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

typedef DiscordShareUrlResolver =
    Future<String?> Function({
      required String source,
      required String type,
      required String id,
    });

typedef DiscordSourceDisplayNameResolver = String? Function(String source);

/// Maps wisp's [GenericSong] playback state into a [DiscordActivity].
class DiscordActivityMapper {
  DiscordActivityMapper({
    DiscordShareUrlResolver? shareUrlResolver,
    DiscordSourceDisplayNameResolver? displayNameResolver,
  }) : _shareUrlResolver = shareUrlResolver ?? _defaultShareUrlResolver,
       _displayNameResolver =
           displayNameResolver ?? _defaultDisplayNameResolver;

  static const String fallbackCoverUrl =
      'https://raw.githubusercontent.com/${WispInfo.author}/wisp/refs/heads/main/packages/wisp_assets/assets/wisp.png';

  static const String _playIconKey = 'play_arrow';
  static const String _pauseIconKey = 'pause';

  final DiscordShareUrlResolver _shareUrlResolver;
  final DiscordSourceDisplayNameResolver _displayNameResolver;

  /// Builds a `wisp://play/...` deep link URL for an entity.
  static String buildWispUrlForElement(
    String type,
    Map<String, dynamic> element,
  ) {
    final rawSource = element['source'];
    final rawId = element['id'];
    if (rawSource == null || rawId == null) {
      throw ArgumentError('Element must have source and id properties');
    }
    final parsedSource = normalizeSource(rawSource).toLowerCase();
    final parsedId = rawId.toString();
    final cleanId = parsedId.contains(':')
        ? parsedId.split(':').last
        : parsedId;
    return 'wisp://play/${Uri.encodeComponent(type)}/${Uri.encodeComponent(cleanId)}?source=${Uri.encodeComponent(parsedSource)}';
  }

  /// Maps [track] and current playback state into a [DiscordActivity].
  ///
  /// When [includeWispSchemeButton] is `true`, includes `"Listen on wisp"`
  /// (`wisp://...`) alongside cartridge HTTPS links. If the Social SDK rejects
  /// non-HTTP(S) button URLs, callers can re-map with `false` for HTTPS-only
  /// cartridge links.
  Future<DiscordActivity> mapTrack({
    required GenericSong track,
    required bool isPlaying,
    required Duration position,
    required Duration duration,
    String? contextId,
    bool includeWispSchemeButton = true,
  }) async {
    final normalizedSource = normalizeSource(track.source).toLowerCase();
    final isEpisode = track.isEpisode;
    final artistNames = isEpisode && (track.showName?.trim().isNotEmpty ?? false)
        ? track.showName!.trim()
        : track.artists
            .map((a) => a.name.trim())
            .where((name) => name.isNotEmpty)
            .join(', ');
    final albumName = isEpisode
        ? (track.showName?.trim() ?? '')
        : (track.album?.title.trim() ?? '');
    final coverUrl = track.thumbnailUrl.isNotEmpty
        ? track.thumbnailUrl
        : fallbackCoverUrl;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final positionMs = position.inMilliseconds.clamp(0, 1 << 60);
    final durationMs = duration.inMilliseconds;
    final startMs = nowMs - positionMs;
    final endMs = durationMs > 0 ? startMs + durationMs : null;

    final l10n = AppLocaleService.instance.l10n;
    final assets = DiscordActivityAssets(
      largeImage: coverUrl,
      largeText: albumName.isNotEmpty
          ? l10n.discordFromAlbum(albumName)
          : track.title,
      smallImage: isPlaying ? _playIconKey : _pauseIconKey,
      smallText: isPlaying ? l10n.discordPlaying : l10n.discordPaused,
    );

    final buttons = await _buildButtons(
      track: track,
      normalizedSource: normalizedSource,
      contextId: contextId,
      includeWispSchemeButton: includeWispSchemeButton,
    );

    return DiscordActivity(
      type: DiscordActivityType.listening,
      statusDisplayType: DiscordStatusDisplayType.state,
      details: track.title,
      state: artistNames.isNotEmpty ? artistNames : null,
      assets: assets,
      buttons: buttons,
      supportedPlatforms: DiscordActivityPlatforms.allWisp,
      timestamps: isPlaying
          ? DiscordActivityTimestamps(startEpochMs: startMs, endEpochMs: endMs)
          : null,
    );
  }

  static String _truncateButtonLabel(String label) {
    if (label.length <= 32) return label;
    return '${label.substring(0, 31)}…';
  }

  Future<List<DiscordActivityButton>> _buildButtons({
    required GenericSong track,
    required String normalizedSource,
    required String? contextId,
    required bool includeWispSchemeButton,
  }) async {
    final buttons = <DiscordActivityButton>[];

    final l10n = AppLocaleService.instance.l10n;
    final sourceDisplayName = _resolveSourceDisplayName(normalizedSource);
    final listenOnSourceLabel = _truncateButtonLabel(
      l10n.discordListenOnSourceButton(sourceDisplayName),
    );
    final needsTrackShareUrl =
        !includeWispSchemeButton || contextId == null || contextId.trim().isEmpty;
    final mediaType = track.isEpisode ? 'episode' : 'track';
    final trackShareUrl = needsTrackShareUrl
        ? await _resolveShareUrl(
            source: normalizedSource,
            type: mediaType,
            id: track.id,
          )
        : null;

    if (includeWispSchemeButton) {
      final wispTrackUrl = buildWispUrlForElement(mediaType, track.toJson());
      buttons.add(
        DiscordActivityButton(
          label: _truncateButtonLabel(l10n.discordListenOnWispButton),
          url: wispTrackUrl,
        ),
      );
    } else if (trackShareUrl != null) {
      buttons.add(
        DiscordActivityButton(
          label: listenOnSourceLabel,
          url: trackShareUrl,
        ),
      );
    }

    if (contextId != null && contextId.trim().isNotEmpty) {
      final isEpisode = track.isEpisode;
      final normalizedAlbumId = track.album?.id.split(':').last;
      final normalizedContextId = contextId.split(':').last;
      final isAlbumContext =
          !isEpisode &&
          track.album != null &&
          normalizedAlbumId != null &&
          normalizedAlbumId.isNotEmpty &&
          normalizedAlbumId == normalizedContextId;
      final contextType = isEpisode
          ? 'show'
          : (isAlbumContext ? 'album' : 'playlist');
      final contextLabel = _truncateButtonLabel(
        isEpisode
            ? l10n.discordViewShowButton
            : (isAlbumContext
                  ? l10n.discordViewAlbumButton
                  : l10n.discordViewPlaylistButton),
      );
      if (includeWispSchemeButton) {
        final contextUrl = isAlbumContext
            ? buildWispUrlForElement('album', track.album!.toJson())
            : buildWispUrlForElement(contextType, {
                'source': normalizedSource,
                'id': contextId,
              });
        buttons.add(
          DiscordActivityButton(label: contextLabel, url: contextUrl),
        );
      } else {
        final contextShareUrl = await _resolveShareUrl(
          source: normalizedSource,
          type: contextType,
          id: contextId,
        );
        if (contextShareUrl != null) {
          buttons.add(
            DiscordActivityButton(
              label: contextLabel,
              url: contextShareUrl,
            ),
          );
        }
      }
    } else if (includeWispSchemeButton && trackShareUrl != null) {
      buttons.add(
        DiscordActivityButton(
          label: listenOnSourceLabel,
          url: trackShareUrl,
        ),
      );
    }

    return buttons.take(2).toList(growable: false);
  }

  String _resolveSourceDisplayName(String normalizedSource) {
    final cartridgeName = _displayNameResolver(normalizedSource)?.trim();
    if (cartridgeName != null && cartridgeName.isNotEmpty) {
      return cartridgeName;
    }
    switch (normalizedSource) {
      case 'youtube':
        return 'YouTube Music';
      default:
        if (normalizedSource.isEmpty) {
          return AppLocaleService.instance.l10n.discordSourceFallback;
        }
        return normalizedSource[0].toUpperCase() +
            normalizedSource.substring(1);
    }
  }

  Future<String?> _resolveShareUrl({
    required String source,
    required String type,
    required String id,
  }) async {
    final resolved = await _shareUrlResolver(
      source: source,
      type: type,
      id: id,
    );
    if (_isValidHttpUrl(resolved)) {
      return resolved;
    }
    return _fallbackShareUrl(source: source, type: type, id: id);
  }

  static bool _isValidHttpUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final uri = Uri.tryParse(url.trim());
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
  }

  static String? _fallbackShareUrl({
    required String source,
    required String type,
    required String id,
  }) {
    final cleanId = id.contains(':') ? id.split(':').last : id;
    if (cleanId.isEmpty) return null;

    switch (source) {
      case 'youtube':
        if (type == 'track') {
          return 'https://www.youtube.com/watch?v=$cleanId';
        }
        if (type == 'playlist' || type == 'album') {
          return 'https://music.youtube.com/playlist?list=$cleanId';
        }
        return null;
      default:
        return null;
    }
  }

  static JsMetadataSource? _findCartridge(String source) {
    final normalized = normalizeSource(source).toLowerCase();
    final sources = MetadataSourceManager.instance.sources;
    if (sources.containsKey(normalized)) {
      return sources[normalized];
    }
    for (final entry in sources.values) {
      if (entry.cartridgeId.toLowerCase() == normalized ||
          entry.serviceId.toLowerCase() == normalized) {
        return entry;
      }
    }
    return null;
  }

  static String? _defaultDisplayNameResolver(String source) {
    return _findCartridge(source)?.displayName;
  }

  static Future<String?> _defaultShareUrlResolver({
    required String source,
    required String type,
    required String id,
  }) async {
    final cartridge = _findCartridge(source);
    if (cartridge == null) return null;
    try {
      return await cartridge.getShareUrl(type: type, id: id);
    } catch (_) {
      return null;
    }
  }
}

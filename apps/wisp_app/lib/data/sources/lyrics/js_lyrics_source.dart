// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source.dart';
import 'package:wisp/data/sources/lyrics/ttml_parser.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';

/// A modular lyrics source powered by the shared sandboxed JavaScript runtime.
class JsLyricsSource extends LyricsSource {
  @override
  final String id;

  @override
  final String name;

  @override
  final String? description;

  @override
  final bool isBuiltIn;

  @override
  final Set<LyricsSyncMode> supportedSyncModes;

  @override
  final int priority;

  final String? serviceId;
  final Set<String> allowedServices;
  final Set<String> permissions;
  String? script;
  final String? scriptPath;
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  JsLyricsSource({
    required this.id,
    required this.name,
    this.description,
    this.isBuiltIn = false,
    this.supportedSyncModes = const {
      LyricsSyncMode.line,
      LyricsSyncMode.unsynced,
    },
    this.priority = 0,
    this.serviceId,
    this.allowedServices = const {},
    this.permissions = const {},
    required this.script,
    this.scriptPath,
  });

  @override
  Future<void> initialize() async {
    // Eager runtime creation is replaced with lazy evaluation in SharedJsRuntime.
    _isInitialized = true;
  }

  Future<void> _ensureLoaded() async {
    final code = script;
    if (code == null) return;
    await SharedJsRuntime.instance.loadCartridge(
      id: id,
      name: name,
      script: code,
      serviceId: serviceId,
      type: 'lyrics',
      allowedServices: allowedServices,
      permissions: permissions,
    );
    script = null;
  }


  @override
  Future<LyricsResult?> getLyrics(GenericSong song, LyricsSyncMode mode) async {
    try {
      await _ensureLoaded();

      final query = {
        'id': song.id,
        'source': song.source,
        'title': song.title,
        'artist': song.artists.map((a) => a.name).join(', '),
        'album': song.album?.title ?? '',
        'durationSecs': song.durationSecs,
        'mode': mode.name,
      };

      logger.i('[JsLyricsSource/$id] Fetching lyrics for "${song.title}" by "${song.artists.map((a) => a.name).join(", ")}" (mode: ${mode.name})');

      final raw = await SharedJsRuntime.instance.getLyrics(id, query);
      if (raw == null) {
        logger.i('[JsLyricsSource/$id] Cartridge returned null or empty data for "${song.title}"');
        return null;
      }
      return await _parseJsResultAsync(raw, mode);
    } catch (e, stack) {
      logger.e('[JsLyricsSource/$id] Failed to get lyrics: $e', error: e, stackTrace: stack);
      return null;
    }
  }

  @visibleForTesting
  LyricsResult? parseJsResultForTesting(
    Map<String, dynamic> data,
    LyricsSyncMode requestedMode,
  ) =>
      _parseJsResult(data, requestedMode);

  Future<LyricsResult?> _parseJsResultAsync(
    Map<String, dynamic> data,
    LyricsSyncMode requestedMode,
  ) async {
    try {
      final rawTtml = data['ttml']?.toString();
      final isTtmlPayload =
          rawTtml != null &&
          rawTtml.trim().isNotEmpty &&
          (data['format']?.toString().toLowerCase() == 'ttml' ||
              !(data['lines'] is List && (data['lines'] as List).isNotEmpty));

      if (!isTtmlPayload) {
        return _parseJsResult(data, requestedMode);
      }

      final cartridgeKey =
          (data['cartridge'] as String? ?? id).trim().toLowerCase();
      final cartridgeName = data['cartridgeName'] as String? ?? name;
      final parsed = await TtmlParser.parseAsync(
        rawTtml,
        defaultCartridgeName: cartridgeName,
      );
      final matchedType = LyricsCartridgeType.values
          .where((e) => e.name.toLowerCase() == cartridgeKey)
          .firstOrNull;
      final result = LyricsResult(
        cartridge: matchedType ?? LyricsCartridgeType.custom,
        customCartridgeName:
            matchedType == null ? cartridgeName : parsed.customCartridgeName,
        syncMode: parsed.syncMode,
        attribution: data['attribution'] as String? ?? parsed.attribution,
        lines: parsed.lines,
      );

      if (result.lines.isEmpty) {
        logger.w('[JsLyricsSource/$id] Lyrics result contained 0 valid lyric lines');
        return null;
      }

      logger.i(
        '[JsLyricsSource/$id] Parsed ${result.lines.length} lines from ${result.cartridgeLabel} (mode: ${result.syncMode.name})',
      );

      return result;
    } catch (e, stack) {
      logger.e('[JsLyricsSource/$id] Error parsing lyrics result: $e', error: e, stackTrace: stack);
      return null;
    }
  }

  LyricsResult? _parseJsResult(
    Map<String, dynamic> data,
    LyricsSyncMode requestedMode,
  ) {
    try {
      final rawTtml = data['ttml']?.toString();
      final isTtmlPayload =
          rawTtml != null &&
          rawTtml.trim().isNotEmpty &&
          (data['format']?.toString().toLowerCase() == 'ttml' ||
              !(data['lines'] is List && (data['lines'] as List).isNotEmpty));

      final LyricsResult result;
      if (isTtmlPayload) {
        final cartridgeKey =
            (data['cartridge'] as String? ?? id).trim().toLowerCase();
        final cartridgeName = data['cartridgeName'] as String? ?? name;
        final parsed = TtmlParser.parse(
          rawTtml,
          defaultCartridgeName: cartridgeName,
        );
        final matchedType = LyricsCartridgeType.values
            .where((e) => e.name.toLowerCase() == cartridgeKey)
            .firstOrNull;
        result = LyricsResult(
          cartridge: matchedType ?? LyricsCartridgeType.custom,
          customCartridgeName:
              matchedType == null ? cartridgeName : parsed.customCartridgeName,
          syncMode: parsed.syncMode,
          attribution: data['attribution'] as String? ?? parsed.attribution,
          lines: parsed.lines,
        );
      } else {
        result = LyricsResult.fromWlfJson(
          data,
          fallbackCartridge: id,
          fallbackName: name,
        );
      }

      if (result.lines.isEmpty) {
        logger.w('[JsLyricsSource/$id] Lyrics result contained 0 valid lyric lines');
        return null;
      }

      logger.i(
        '[JsLyricsSource/$id] Parsed ${result.lines.length} lines from ${result.cartridgeLabel} (mode: ${result.syncMode.name})',
      );

      return result;
    } catch (e, stack) {
      logger.e('[JsLyricsSource/$id] Error parsing lyrics result: $e', error: e, stackTrace: stack);
      return null;
    }
  }

  @override
  void dispose() {
    SharedJsRuntime.instance.unloadCartridge(id, type: 'lyrics');
    _isInitialized = false;
  }
}


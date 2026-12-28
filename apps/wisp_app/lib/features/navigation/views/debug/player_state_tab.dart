// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';

import 'debug_components.dart';

class PlayerStateTab extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const PlayerStateTab({super.key, required this.padding});

  String _timestampFromMs(Object? raw) {
    final ms = int.tryParse(raw?.toString() ?? '') ?? 0;
    if (ms <= 0) return 'Never';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}:'
        '${dt.second.toString().padLeft(2, '0')}.'
        '${dt.millisecond.toString().padLeft(3, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<WispAudioHandler>();
    final info = player.dumpInfo();
    final playerState = PlaybackState.fromJson(info['state']);
    final playbackContext = info['playbackContext'] as Map?;
    final outputDevices =
        (info['outputDevices'] as List?)?.whereType<Map>().toList() ??
        const <Map>[];
    final activeOutputDevice = info['activeOutputDevice'] as Map?;
    final engine = info['engine'] as Map? ?? const <String, dynamic>{};
    final subs = info['subscriptions'] as Map? ?? const <String, dynamic>{};
    final streamCache =
        info['streamUrlCache'] as Map? ?? const <String, dynamic>{};

    return WispSingleChildScrollView(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DebugSectionCard(
            title: 'Player State Details',
            children: [
              DebugMetricGrid(
                minTileWidth: 160,
                maxColumns: 4,
                children: [
                  DebugMetricTile(
                    label: 'State',
                    value: formatDebugBool(playerState.toJson()),
                  ),
                  DebugMetricTile(
                    label: 'Is Playing',
                    value: formatDebugBool(info['isPlaying']),
                  ),
                  DebugMetricTile(
                    label: 'Is Loading',
                    value: formatDebugBool(info['isLoading']),
                  ),
                  DebugMetricTile(
                    label: 'Is Buffering',
                    value: formatDebugBool(info['isBuffering']),
                  ),
                  DebugMetricTile(
                    label: 'Is Online',
                    value: formatDebugBool(info['isOnline']),
                  ),
                  DebugMetricTile(
                    label: 'Shuffle',
                    value: formatDebugBool(info['shuffleEnabled']),
                  ),
                  DebugMetricTile(
                    label: 'Repeat',
                    value: formatDebugBool(info['repeatMode']),
                  ),
                  DebugMetricTile(
                    label: 'Playback Speed',
                    value: '${player.playbackSpeed.toStringAsFixed(2)}x',
                  ),
                  DebugMetricTile(
                    label: 'Gapless',
                    value: formatDebugBool(info['gaplessPlaybackEnabled']),
                  ),
                  DebugMetricTile(
                    label: 'Crossfade',
                    value:
                        '${formatDebugBool(info['crossfadeEnabled'])} (${info['crossfadeDurationSeconds']}s)',
                  ),
                  DebugMetricTile(
                    label: 'Equalizer',
                    value: player.equalizerEnabled ? 'Enabled' : 'Disabled',
                  ),
                  DebugMetricTile(
                    label: 'Loudness Norm',
                    value: player.loudnessNormalizationEnabled
                        ? 'Enabled'
                        : 'Disabled',
                  ),
                  DebugMetricTile(
                    label: 'Current Index',
                    value: info['currentIndex'].toString(),
                  ),
                  DebugMetricTile(
                    label: 'Track Change Token',
                    value: info['trackChangeToken'].toString(),
                  ),
                  DebugMetricTile(
                    label: 'Last Volume',
                    value: info['lastVolume'].toString(),
                  ),
                  DebugMetricTile(
                    label: 'Saved Volume',
                    value: info['savedVolume'].toString(),
                  ),
                ],
              ),
              if (info['errorMessage'] != null &&
                  info['errorMessage'].toString().isNotEmpty)
                DebugKeyValueRow(
                  label: 'Error Message',
                  value: info['errorMessage'].toString(),
                  valueColor: debugErrorColor(context),
                  copyable: true,
                ),
              DebugKeyValueRow(
                label: 'Current Track',
                valueWidget: info['currentTrack'] != null
                    ? DebugTrackRow(
                        track: GenericSong.fromJson(
                          info['currentTrack'] as Map<String, dynamic>,
                        ),
                      )
                    : const Text('None'),
              ),
              DebugKeyValueRow(
                label: 'Preloaded Next Track',
                valueWidget: info['preloadedNextTrack'] != null
                    ? DebugTrackRow(
                        track: GenericSong.fromJson(
                          info['preloadedNextTrack'] as Map<String, dynamic>,
                        ),
                      )
                    : const Text('None'),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => showDebugTrackListDialog(
                      context,
                      'Queue',
                      player.queueTracks,
                    ),
                    icon: const Icon(Icons.queue_music_rounded, size: 16),
                    label: Text('Queue (${player.queueTracks.length})'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final rawOriginal =
                          info['originalQueue'] as List? ?? const [];
                      final tracks = rawOriginal
                          .whereType<Map<String, dynamic>>()
                          .map(GenericSong.fromJson)
                          .toList();
                      showDebugTrackListDialog(
                        context,
                        'Original Queue',
                        tracks,
                      );
                    },
                    icon: const Icon(Icons.format_list_numbered, size: 16),
                    label: const Text('Original Queue'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        showDebugStreamCacheDialog(context, streamCache),
                    icon: const Icon(Icons.storage_rounded, size: 16),
                    label: Text('Stream Cache (${streamCache.length})'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          DebugSectionCard(
            title: 'Timing & Playback Context',
            children: [
              DebugMetricGrid(
                minTileWidth: 170,
                maxColumns: 3,
                children: [
                  DebugMetricTile(
                    label: 'Last Raw Position',
                    value: formatDebugDuration(
                      int.tryParse(info['lastRawPositionMs'].toString()) ?? 0,
                      milliseconds: true,
                    ),
                  ),
                  DebugMetricTile(
                    label: 'Last Notified Position',
                    value: formatDebugDuration(
                      int.tryParse(info['lastNotifiedPositionMs'].toString()) ??
                          0,
                      milliseconds: true,
                    ),
                  ),
                  DebugMetricTile(
                    label: 'Last Media Position',
                    value: formatDebugDuration(
                      int.tryParse(info['lastMediaPositionMs'].toString()) ?? 0,
                      milliseconds: true,
                    ),
                  ),
                  DebugMetricTile(
                    label: 'Last Known Duration',
                    value: formatDebugDuration(
                      int.tryParse(info['lastKnownDurationMs'].toString()) ?? 0,
                      milliseconds: true,
                    ),
                  ),
                  DebugMetricTile(
                    label: 'Last Position Notify',
                    value: _timestampFromMs(info['lastPositionNotifyMs']),
                  ),
                  DebugMetricTile(
                    label: 'Last Position Update',
                    value: _timestampFromMs(info['lastPositionUpdateMs']),
                  ),
                  DebugMetricTile(
                    label: 'Last Media Update',
                    value: _timestampFromMs(info['lastMediaUpdateMs']),
                  ),
                  DebugMetricTile(
                    label: 'RPC Last Second',
                    value: formatDebugDuration(
                      int.tryParse(info['rpcLastSecond'].toString()) ?? 0,
                    ),
                  ),
                  DebugMetricTile(
                    label: 'Handoff Host',
                    value: formatDebugBool(info['isHandoffHost']),
                  ),
                  DebugMetricTile(
                    label: 'Playlist Playback',
                    value: formatDebugBool(info['playlistPlaybackEnabled']),
                  ),
                  DebugMetricTile(
                    label: 'Context Type',
                    value: formatDebugBool(playbackContext?['type'] ?? 'None'),
                  ),
                  DebugMetricTile(
                    label: 'Context Name',
                    value: playbackContext?['name']?.toString() ?? 'None',
                    monospace: false,
                  ),
                  DebugMetricTile(
                    label: 'Context ID',
                    value: playbackContext?['id']?.toString() ?? 'None',
                    copyable: true,
                  ),
                  DebugMetricTile(
                    label: 'Context Source',
                    value: playbackContext?['source']?.toString() ?? 'None',
                  ),
                  DebugMetricTile(
                    label: 'Preload In Progress',
                    value: formatDebugBool(info['isPreloadInProgress']),
                  ),
                  DebugMetricTile(
                    label: 'Preload Generation',
                    value: info['preloadGeneration'].toString(),
                  ),
                  DebugMetricTile(
                    label: 'Prefetch Window',
                    value: info['prefetchWindowSize'].toString(),
                  ),
                  DebugMetricTile(
                    label: 'Prefetch Tasks',
                    value: info['prefetchSourceTasks'].toString(),
                  ),
                ],
              ),
              DebugKeyValueRow(
                label: 'Active Output Device',
                value: activeOutputDevice?['name']?.toString() ?? 'Unknown',
                monospace: false,
              ),
              DebugKeyValueRow(
                label: 'Output Devices',
                value: outputDevices.isEmpty
                    ? 'None'
                    : outputDevices
                          .map((d) => d['name'] ?? 'Unknown')
                          .join(', '),
                monospace: false,
                copyable: outputDevices.isNotEmpty,
              ),
              DebugKeyValueRow(
                label: 'Stream URL Tasks',
                value: info['streamUrlTasks'].toString(),
                copyable: true,
              ),
              DebugKeyValueRow(
                label: 'Video ID Tasks',
                value: info['videoIdTasks'].toString(),
                copyable: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          DebugSectionCard(
            title: 'Engine Info',
            children: [
              DebugMetricGrid(
                minTileWidth: 165,
                maxColumns: 4,
                children: [
                  DebugMetricTile(
                    label: 'Is Playing',
                    value: formatDebugBool(engine['isPlaying']),
                  ),
                  DebugMetricTile(
                    label: 'Is Buffering',
                    value: formatDebugBool(engine['isBuffering']),
                  ),
                  DebugMetricTile(
                    label: 'Is Transitioning',
                    value: formatDebugBool(engine['isTransitioning']),
                  ),
                  DebugMetricTile(
                    label: 'Volume',
                    value: engine['volume'].toString(),
                  ),
                  DebugMetricTile(
                    label: 'Position',
                    value: formatDebugDuration(
                      int.tryParse(engine['positionMs'].toString()) ?? 0,
                      milliseconds: true,
                    ),
                  ),
                  DebugMetricTile(
                    label: 'Duration',
                    value: formatDebugDuration(
                      int.tryParse(engine['durationMs'].toString()) ?? 0,
                      milliseconds: true,
                    ),
                  ),
                ],
              ),
              DebugKeyValueRow(
                label: 'Engine Error',
                value: engine['error']?.toString() ?? 'None',
                valueColor: engine['error'] != null
                    ? debugErrorColor(context)
                    : null,
                copyable: engine['error'] != null,
              ),
              DebugKeyValueRow(
                label: 'Source URI',
                value: engine['sourceUri']?.toString() ?? 'None',
                copyable: engine['sourceUri'] != null,
              ),
              DebugKeyValueRow(
                label: 'Preloaded Source URI',
                value: engine['preloadedSourceUri']?.toString() ?? 'None',
                copyable: engine['preloadedSourceUri'] != null,
              ),
            ],
          ),
          const SizedBox(height: 16),
          DebugSectionCard(
            title: 'Subscriptions',
            children: [
              DebugMetricGrid(
                minTileWidth: 175,
                maxColumns: 3,
                children: [
                  DebugMetricTile(
                    label: 'Engine State',
                    value: formatDebugBool(subs['engineState']),
                  ),
                  DebugMetricTile(
                    label: 'Engine Completed',
                    value: formatDebugBool(subs['engineCompleted']),
                  ),
                  DebugMetricTile(
                    label: 'Output Devices',
                    value: formatDebugBool(subs['outputDevices']),
                  ),
                  DebugMetricTile(
                    label: 'Active Output Device',
                    value: formatDebugBool(subs['activeOutputDevice']),
                  ),
                  DebugMetricTile(
                    label: 'Connectivity',
                    value: formatDebugBool(subs['connectivity']),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

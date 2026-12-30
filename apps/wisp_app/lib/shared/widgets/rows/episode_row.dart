// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';

String formatEpisodeDuration(
  int totalSeconds, {
  AppLocalizations? l10n,
}) {
  return formatLocalizedHumanDuration(
    totalSeconds,
    l10n ?? AppLocaleService.instance.l10n,
  );
}

String formatEpisodeReleaseDate(
  String? iso, {
  String? localeTag,
}) {
  return formatLocalizedShortDate(iso, localeTag: localeTag);
}

class EpisodeRow extends StatelessWidget {
  final GenericEpisode episode;
  final List<GenericEpisode>? queueEpisodes;
  final int? queueIndex;
  final bool showShowName;
  final EdgeInsetsGeometry padding;

  const EpisodeRow({
    super.key,
    required this.episode,
    this.queueEpisodes,
    this.queueIndex,
    this.showShowName = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  });

  Future<void> _onPlayPressed(BuildContext context) async {
    if (episode.isVideoOnly) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.episodeVideoOnlyUnsupported),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    final coordinator = context.read<PlaybackCoordinator>();
    final handler = context.read<WispAudioHandler>();
    final isCurrent = handler.currentTrack?.id == episode.id;
    if (isCurrent) {
      unawaited(handler.isPlaying ? coordinator.pause() : coordinator.play());
      return;
    }
    final songs = queueEpisodes != null && queueEpisodes!.isNotEmpty
        ? queueEpisodes!.where((e) => !e.isVideoOnly).map((e) => e.toSong()).toList()
        : [episode.toSong()];
    var startIndex = 0;
    if (queueEpisodes != null && queueEpisodes!.isNotEmpty) {
      final found = songs.indexWhere((s) => s.id == episode.id);
      if (found >= 0) startIndex = found;
    }
    await coordinator.setQueue(
      songs,
      startIndex: startIndex,
      play: true,
      playbackContext: PlaybackContext(
        type: PlaybackContextType.show,
        id: episode.showId,
        name: episode.showName,
        source: episode.source,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final accent = Theme.of(context).colorScheme.primary;
    final dateText = formatEpisodeReleaseDate(
      episode.releaseDate,
      localeTag: Localizations.maybeLocaleOf(context)?.toLanguageTag(),
    );
    final durationText = formatEpisodeDuration(
      episode.durationSecs,
      l10n: l10n,
    );

    return ListenableBuilder(
      listenable: EpisodeProgressStore.instance,
      builder: (context, _) {
        final store = EpisodeProgressStore.instance;
        final entry = store.getEntry(episode.id);
        final durationMs =
            episode.durationMs > 0 ? episode.durationMs : episode.durationSecs * 1000;
        final done = entry?.done ?? episode.finished;
        final playedMs = entry?.ms ?? episode.playedMs;
        final fraction = store.progressFraction(
          episode.id,
          durationMs: durationMs,
          fallbackPlayedMs: episode.playedMs,
          fallbackFinished: episode.finished,
        );
        final remainingSecs = durationMs > 0 && playedMs > 0 && !done
            ? ((durationMs - playedMs).clamp(0, durationMs) ~/ 1000)
            : 0;
        final metaParts = <String>[
          if (showShowName && episode.showName.isNotEmpty) episode.showName,
          if (dateText.isNotEmpty) dateText,
          if (done)
            l10n.episodePlayed
          else if (remainingSecs > 0)
            formatLocalizedRemainingDuration(remainingSecs, l10n)
          else if (durationText.isNotEmpty)
            durationText,
        ];

        final isActive = context.select<WispAudioHandler, bool>(
          (h) => h.currentTrack?.id == episode.id,
        );
        final isPlaying = context.select<WispAudioHandler, bool>(
          (h) => h.currentTrack?.id == episode.id && h.isPlaying,
        );

        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => AppNavigation.instance.openEpisode(
              context,
              episodeId: episode.id,
              source: episode.source,
            ),
            onLongPress: () => EntityContextMenus.showEpisodeMenu(
              context,
              episode: episode,
            ),
            onSecondaryTapDown: (details) => EntityContextMenus.showEpisodeMenu(
              context,
              episode: episode,
              globalPosition: details.globalPosition,
            ),
            child: Padding(
              padding: padding,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 64,
                      height: 64,
                      child: ArtworkThumbnail(
                        source: ArtworkSource.fromUrl(episode.thumbnailUrl),
                        size: ArtworkSize.medium,
                        sizeOverride: 64,
                        fit: BoxFit.cover,
                        placeholder: ColoredBox(
                          color: colors.surfaceSubtle,
                          child: Icon(
                            Icons.podcasts_rounded,
                            color: colors.textMuted,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                episode.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: isActive ? accent : colors.textPrimary,
                                ),
                              ),
                            ),
                            if (done) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.check_circle_rounded,
                                size: 15,
                                color: accent,
                              ),
                            ],
                          ],
                        ),
                        if (episode.description.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            TextParser.decodeHtmlEntities(
                              episode.description,
                            ).replaceAll('\n', ' ').trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (episode.explicit) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: colors.textMuted.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Text(
                                  'E',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                            if (episode.isVideoOnly) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: colors.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: colors.borderSubtle),
                                ),
                                child: Text(
                                  l10n.episodeVideoOnly,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                            Expanded(
                              child: Text(
                                metaParts.join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (fraction > 0 && !done) ...[
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: fraction,
                              minHeight: 3,
                              backgroundColor: colors.borderSubtle,
                              valueColor: AlwaysStoppedAnimation<Color>(accent),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: episode.isVideoOnly
                        ? l10n.episodeVideoOnlyTooltip
                        : (isPlaying
                              ? l10n.commonPause
                              : (playedMs > 0 && !done
                                    ? l10n.commonResume
                                    : l10n.commonPlay)),
                    child: IconButton(
                      onPressed: episode.isVideoOnly ? null : () => _onPlayPressed(context),
                      icon: Icon(
                        episode.isVideoOnly
                            ? Icons.videocam_off_outlined
                            : (isPlaying
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded),
                        size: 32,
                        color: episode.isVideoOnly
                            ? colors.textMuted.withValues(alpha: 0.45)
                            : accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

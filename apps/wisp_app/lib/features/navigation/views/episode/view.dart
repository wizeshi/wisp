// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/rows/episode_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class EpisodeView extends StatefulWidget {
  final String id;
  final String? source;

  const EpisodeView({
    super.key,
    required this.id,
    this.source,
  });

  @override
  State<EpisodeView> createState() => _EpisodeViewState();
}

class _EpisodeViewState extends State<EpisodeView> {
  final ScrollController _scrollController = ScrollController();
  bool _showStickyBar = false;

  GenericEpisode? _episode;
  EpisodeTranscript? _transcript;
  bool _isLoading = true;
  bool _isLoadingTranscript = false;
  bool _isSaved = false;
  EpisodePermissions? _permissions;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    unawaited(_loadEpisode());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final shouldShow = _scrollController.offset > 220;
    if (shouldShow != _showStickyBar) {
      setState(() => _showStickyBar = shouldShow);
    }
  }

  @override
  void didUpdateWidget(covariant EpisodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.source != widget.source) {
      _transcript = null;
      unawaited(_loadEpisode());
    }
  }

  Future<void> _loadEpisode() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final metadata = context.read<MetadataManager>();
      final ep = await metadata.getEpisodeInfo(
        widget.id,
        source: widget.source,
        policy: MetadataFetchPolicy.refreshIfExpired,
      );
      if (ep.playedMs > 0 || ep.finished) {
        EpisodeProgressStore.instance.learnFromServer(
          ep.id,
          ms: ep.playedMs,
          done: ep.finished,
        );
      }
      if (!mounted) return;
      setState(() {
        _episode = ep;
        _isLoading = false;
      });
      unawaited(_refreshSavedState(ep));
      final transcriptUrl = ep.transcriptUrl;
      if (transcriptUrl != null && transcriptUrl.isNotEmpty) {
        unawaited(_loadTranscript(ep.source, transcriptUrl));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _refreshSavedState(GenericEpisode ep) async {
    try {
      final metadata = context.read<MetadataManager>();
      final entry = EpisodeProgressStore.instance.getEntry(ep.id);
      final perms = await metadata.episodePermissions(
        ep.id,
        source: ep.source,
        context: ep,
        isFinished: entry?.done ?? ep.finished,
        forceRefresh: true,
      );
      if (mounted) {
        setState(() {
          _permissions = perms;
          _isSaved = perms.inLibrary;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadTranscript(String source, String url) async {
    setState(() => _isLoadingTranscript = true);
    try {
      final metadata = context.read<MetadataManager>();
      final transcript = await metadata.getEpisodeTranscript(
        url,
        source: source,
      );
      if (!mounted) return;
      setState(() {
        _transcript = transcript;
        _isLoadingTranscript = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingTranscript = false);
    }
  }

  Future<void> _toggleSaved() async {
    final ep = _episode;
    if (ep == null) return;
    final nextSaved = !_isSaved;
    final coordinator = context.read<LibraryWriteCoordinator>();
    final result = await coordinator.execute(
      SaveEpisodeMutation(episode: ep, saved: nextSaved),
    );
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _isSaved = nextSaved;
        _permissions = _permissions?.copyWith(
          inLibrary: nextSaved,
          canSaveToLibrary: !nextSaved,
          canRemoveFromLibrary: nextSaved,
        );
      });
      context.showSuccessAlert(result.message);
    } else if (result.blocked) {
      context.showWarningAlert(result.message);
    } else {
      context.showErrorAlert(result.message);
    }
  }

  Future<void> _playOrToggle({int? seekToMs}) async {
    final ep = _episode;
    if (ep == null) return;
    if (ep.isVideoOnly) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.episodeVideoOnlyUnsupported),
        ),
      );
      return;
    }
    final coordinator = context.read<PlaybackCoordinator>();
    final handler = context.read<WispAudioHandler>();
    final isCurrent = handler.currentTrack?.id == ep.id;

    if (seekToMs != null) {
      if (isCurrent) {
        await handler.seek(Duration(milliseconds: seekToMs));
        if (!handler.isPlaying) {
          await coordinator.play();
        }
        return;
      }
      await EpisodeProgressStore.instance.markDone(
        ep.id,
        false,
        durationMs: ep.durationMs > 0 ? ep.durationMs : ep.durationSecs * 1000,
      );
      if (seekToMs >= EpisodeProgressStore.kEpisodeBegunMs) {
        EpisodeProgressStore.instance.recordProgress(
          ep.id,
          seekToMs,
          ep.durationMs > 0 ? ep.durationMs : ep.durationSecs * 1000,
        );
      }
      await coordinator.setQueue(
        [ep.toSong()],
        startIndex: 0,
        play: true,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.show,
          id: ep.showId,
          name: ep.showName,
          source: ep.source,
        ),
      );
      return;
    }

    if (isCurrent) {
      await (handler.isPlaying ? coordinator.pause() : coordinator.play());
      return;
    }

    await coordinator.setQueue(
      [ep.toSong()],
      startIndex: 0,
      play: true,
      playbackContext: PlaybackContext(
        type: PlaybackContextType.show,
        id: ep.showId,
        name: ep.showName,
        source: ep.source,
      ),
    );
  }

  Future<void> _shareEpisode() async {
    final ep = _episode;
    if (ep == null) return;
    final metadata = context.read<MetadataManager>();
    final url = await metadata.getShareUrl(
      type: 'episode',
      id: ep.id,
      source: ep.source,
    );
    if (url != null && url.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        context.showSuccessAlert(context.l10n.episodeLinkCopied);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = Theme.of(context).colorScheme.primary;
    final isMobile = isMobilePlatform || MediaQuery.sizeOf(context).width < 640;

    if (_isLoading && _episode == null) {
      final body = const Center(child: CircularProgressIndicator());
      if (!isMobile) return body;
      return Scaffold(
        backgroundColor: colors.canvas,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: GenericIconButton(
            icon: Icon(Icons.arrow_back, color: colors.textPrimary),
            onPressed: () => NavigationHistory.instance.goBack(),
          ),
        ),
        body: SafeArea(child: body),
      );
    }
    if (_error != null && _episode == null) {
      final body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.podcasts_rounded, size: 42, color: colors.textMuted),
              const SizedBox(height: 12),
              Text(
                context.l10n.episodeFailedToLoad,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _loadEpisode,
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
      if (!isMobile) return body;
      return Scaffold(
        backgroundColor: colors.canvas,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: GenericIconButton(
            icon: Icon(Icons.arrow_back, color: colors.textPrimary),
            onPressed: () => NavigationHistory.instance.goBack(),
          ),
        ),
        body: SafeArea(child: body),
      );
    }

    final ep = _episode!;
    final dateText = formatEpisodeReleaseDate(ep.releaseDate);
    final durationMs = ep.durationMs > 0 ? ep.durationMs : ep.durationSecs * 1000;
    final durationText = formatEpisodeDuration(ep.durationSecs);
    final decodedDescription = TextParser.decodeHtmlEntities(
      ep.description.trim(),
    );
    final topPadding = isMobile
        ? MediaQuery.paddingOf(context).top + kToolbarHeight + 8
        : 24.0;
    final bottomPadding = isMobile
        ? mobileBottomBarPadding(context, extra: 24)
        : 48.0;
    final hPad = isMobile ? 16.0 : 24.0;

    final metaWrap = Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: isMobile ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (ep.explicit)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 5,
              vertical: 1,
            ),
            decoration: BoxDecoration(
              color: colors.textMuted.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              'E',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: colors.textSecondary,
              ),
            ),
          ),
        if (ep.isVideoOnly)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: colors.borderSubtle),
            ),
            child: Text(
              context.l10n.episodeVideoOnly,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            ),
          ),
        Text(
          [
            if (dateText.isNotEmpty) dateText,
            if (durationText.isNotEmpty) durationText,
          ].join(' • '),
          style: TextStyle(
            fontSize: 13,
            color: colors.textSecondary,
          ),
        ),
      ],
    );

    final listView = ListView(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(hPad, topPadding, hPad, bottomPadding),
      children: [
        if (isMobile)
          Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ArtworkThumbnail(
                    source: ArtworkSource.fromUrl(ep.thumbnailUrl),
                    size: ArtworkSize.full,
                    sizeOverride: 200,
                    fit: BoxFit.cover,
                    placeholder: ColoredBox(
                      color: colors.surfaceSubtle,
                      child: Icon(
                        Icons.podcasts_rounded,
                        size: 64,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (ep.showName.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: ep.showId.isNotEmpty
                      ? () => AppNavigation.instance.openShow(
                            context,
                            showId: ep.showId,
                            source: ep.source,
                          )
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      ep.showName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                ep.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 8),
              metaWrap,
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 160,
                  height: 160,
                  child: ArtworkThumbnail(
                    source: ArtworkSource.fromUrl(ep.thumbnailUrl),
                    size: ArtworkSize.large,
                    sizeOverride: 160,
                    fit: BoxFit.cover,
                    placeholder: ColoredBox(
                      color: colors.surfaceSubtle,
                      child: Icon(
                        Icons.podcasts_rounded,
                        size: 52,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ep.showName.isNotEmpty)
                      InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: ep.showId.isNotEmpty
                            ? () => AppNavigation.instance.openShow(
                                  context,
                                  showId: ep.showId,
                                  source: ep.source,
                                )
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            ep.showName,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      ep.title,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    metaWrap,
                  ],
                ),
              ),
            ],
          ),
        const SizedBox(height: 20),
        ListenableBuilder(
          listenable: EpisodeProgressStore.instance,
          builder: (context, _) {
            final store = EpisodeProgressStore.instance;
            final entry = store.getEntry(ep.id);
            final done = entry?.done ?? ep.finished;
            final playedMs = entry?.ms ?? ep.playedMs;
            final fraction = store.progressFraction(
              ep.id,
              durationMs: durationMs,
              fallbackPlayedMs: ep.playedMs,
              fallbackFinished: ep.finished,
            );
            final remainingSecs = durationMs > 0 && playedMs > 0 && !done
                ? ((durationMs - playedMs).clamp(0, durationMs) ~/ 1000)
                : 0;
            final isPlaying = context.select<WispAudioHandler, bool>(
              (h) => h.currentTrack?.id == ep.id && h.isPlaying,
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: ep.isVideoOnly ? null : () => _playOrToggle(),
                      icon: Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      label: Text(
                        ep.isVideoOnly
                            ? context.l10n.episodeVideoOnly
                            : (isPlaying
                                ? context.l10n.episodePause
                                : (playedMs >= EpisodeProgressStore.kEpisodeBegunMs &&
                                        !done
                                    ? context.l10n.episodeResume
                                    : context.l10n.episodePlay)),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => store.markDone(
                        ep.id,
                        !done,
                        durationMs: durationMs,
                      ),
                      icon: Icon(
                        done
                            ? Icons.check_circle_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 18,
                      ),
                      label: Text(
                        done
                            ? context.l10n.episodePlayed
                            : context.l10n.episodeMarkPlayed,
                      ),
                    ),
                    if (_permissions == null ||
                        (_isSaved
                            ? _permissions!.canRemoveFromLibrary
                            : _permissions!.canSaveToLibrary))
                      IconButton(
                        tooltip: _isSaved
                            ? context.l10n.episodeRemoveFromLibrary
                            : context.l10n.episodeSave,
                        onPressed: _toggleSaved,
                        icon: Icon(
                          _isSaved
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: _isSaved ? accent : colors.textSecondary,
                        ),
                      ),
                    Selector<WispAudioHandler, double>(
                      selector: (_, h) => h.playbackSpeed,
                      builder: (speedCtx, speed, _) => PopupMenuButton<double>(
                        tooltip: context.l10n.modalPlaybackSpeed,
                        color: colors.surfaceElevated,
                        initialValue: speed,
                        onSelected: (value) => unawaited(
                          speedCtx
                              .read<PlaybackCoordinator>()
                              .setPlaybackSpeed(value),
                        ),
                        itemBuilder: (_) => [
                          for (final s in const [
                            0.5,
                            0.75,
                            1.0,
                            1.25,
                            1.5,
                            1.75,
                            2.0,
                            2.5,
                            3.0,
                          ])
                            PopupMenuItem<double>(
                              value: s,
                              child: Text(
                                '${s == s.roundToDouble() ? s.toInt() : s}x',
                                style: TextStyle(
                                  color: (speed - s).abs() < 0.01
                                      ? accent
                                      : colors.textPrimary,
                                  fontWeight: (speed - s).abs() < 0.01
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: colors.borderSubtle),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${speed == speed.roundToDouble() ? speed.toInt() : speed}x',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context.l10n.episodeShareTooltip,
                      onPressed: _shareEpisode,
                      icon: Icon(
                        Icons.share_outlined,
                        color: colors.textSecondary,
                      ),
                    ),
                    Builder(
                      builder: (btnCtx) => IconButton(
                        tooltip: context.l10n.menuMoreOptions,
                        onPressed: () => EntityContextMenus.showEpisodeMenu(
                          btnCtx,
                          episode: ep,
                        ),
                        icon: Icon(
                          Icons.more_horiz,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (fraction > 0 && !done) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: fraction,
                            minHeight: 4,
                            backgroundColor: colors.borderSubtle,
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                      ),
                      if (remainingSecs > 0) ...[
                        const SizedBox(width: 10),
                        Text(
                          context.l10n.episodeTimeLeft(
                            formatEpisodeDuration(remainingSecs),
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            );
          },
        ),
        if (decodedDescription.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            context.l10n.episodeDescriptionHeading,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          for (final paragraph in decodedDescription.split('\n\n'))
            if (paragraph.trim().isNotEmpty) ...[
              Text(
                paragraph.trim(),
                style: TextStyle(
                  fontSize: 14,
                  color: colors.textSecondary,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
        if (_isLoadingTranscript) ...[
          const SizedBox(height: 24),
          const Center(child: CircularProgressIndicator()),
        ] else if (_transcript != null && _transcript!.segments.isNotEmpty) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              Text(
                context.l10n.episodeTranscriptHeading,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              if (_transcript!.byAuthor)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Text(
                    context.l10n.episodeCreatorProvided,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _TranscriptPanel(
            episodeId: ep.id,
            transcript: _transcript!,
            onSeek: (startMs) => _playOrToggle(seekToMs: startMs),
          ),
        ],
      ],
    );

    if (!isMobile) return listView;

    return Scaffold(
      backgroundColor: colors.canvas,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: _showStickyBar ? colors.chrome : Colors.transparent,
        elevation: _showStickyBar ? 2 : 0,
        leading: GenericIconButton(
          icon: Icon(Icons.arrow_back, color: colors.textPrimary),
          onPressed: () => NavigationHistory.instance.goBack(),
        ),
        title: AnimatedOpacity(
          opacity: _showStickyBar ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 200),
          child: Text(
            ep.title,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      body: listView,
    );
  }
}

class _TranscriptPanel extends StatelessWidget {
  final String episodeId;
  final EpisodeTranscript transcript;
  final ValueChanged<int> onSeek;

  const _TranscriptPanel({
    required this.episodeId,
    required this.transcript,
    required this.onSeek,
  });

  int _activeIndex(int positionMs) {
    final segments = transcript.segments;
    var active = -1;
    for (var i = 0; i < segments.length; i++) {
      if (segments[i].isSpeaker) continue;
      if (segments[i].startMs <= positionMs) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  static String _formatTimestamp(int ms) {
    final totalSecs = (ms ~/ 1000).clamp(0, 86400 * 10);
    final hours = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    final secs = totalSecs % 60;
    final mm = mins.toString().padLeft(hours > 0 ? 2 : 1, '0');
    final ss = secs.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final handler = context.read<WispAudioHandler>();
    final isCurrentEpisode = context.select<WispAudioHandler, bool>(
      (h) => h.currentTrack?.id == episodeId,
    );

    return ValueListenableBuilder<Duration>(
      valueListenable: handler.positionListenable,
      builder: (context, pos, _) {
        final activeIdx = isCurrentEpisode ? _activeIndex(pos.inMilliseconds) : -1;

        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.borderSubtle),
          ),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < transcript.segments.length; i++)
                _buildSegment(
                  context,
                  transcript.segments[i],
                  isActive: i == activeIdx,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSegment(
    BuildContext context,
    TranscriptSegment segment, {
    required bool isActive,
  }) {
    final colors = context.colors;
    final accent = Theme.of(context).colorScheme.primary;
    if (segment.isSpeaker) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
          TextParser.decodeHtmlEntities(segment.text),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: accent,
            letterSpacing: 0.3,
          ),
        ),
      );
    }

    return InkWell(
      onTap: () => onSeek(segment.startMs),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: isActive ? accent.withValues(alpha: 0.14) : Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              child: Text(
                _formatTimestamp(segment.startMs),
                style: TextStyle(
                  fontSize: 11,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: isActive ? accent : colors.textMuted,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                TextParser.decodeHtmlEntities(segment.text),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: isActive ? colors.textPrimary : colors.textSecondary,
                  fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

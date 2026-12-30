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
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/rows/episode_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class ShowView extends StatefulWidget {
  final String id;
  final String? source;

  const ShowView({
    super.key,
    required this.id,
    this.source,
  });

  @override
  State<ShowView> createState() => _ShowViewState();
}

class _ShowViewState extends State<ShowView> {
  static const int _pageSize = 20;

  final ScrollController _scrollController = ScrollController();
  bool _showStickyBar = false;

  GenericShow? _show;
  List<GenericEpisode> _episodes = [];
  int _totalEpisodes = 0;
  int? _nextOffset;
  String _sort = 'newest';
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isSaved = false;
  ShowPermissions? _permissions;
  bool _descriptionExpanded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    unawaited(_loadShow(reset: true));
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
  void didUpdateWidget(covariant ShowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.source != widget.source) {
      _sort = 'newest';
      _descriptionExpanded = false;
      unawaited(_loadShow(reset: true));
    }
  }

  Future<void> _loadShow({required bool reset}) async {
    if (reset) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    } else {
      if (_isLoadingMore || _nextOffset == null) return;
      setState(() => _isLoadingMore = true);
    }

    try {
      final metadata = context.read<MetadataManager>();
      final offset = reset ? 0 : (_nextOffset ?? _episodes.length);
      final page = await metadata.getShowInfo(
        widget.id,
        source: widget.source,
        offset: offset,
        limit: _pageSize,
        sort: _sort,
        policy: MetadataFetchPolicy.refreshIfExpired,
      );

      for (final ep in page.episodes) {
        if (ep.playedMs > 0 || ep.finished) {
          EpisodeProgressStore.instance.learnFromServer(
            ep.id,
            ms: ep.playedMs,
            done: ep.finished,
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _show = page.show;
        _episodes = reset ? page.episodes : [..._episodes, ...page.episodes];
        _totalEpisodes = page.totalEpisodes;
        _nextOffset = page.nextOffset;
        _isLoading = false;
        _isLoadingMore = false;
      });

      if (reset) {
        unawaited(_refreshSavedState(page.show));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  Future<void> _refreshSavedState(GenericShow show) async {
    try {
      final library = context.read<LibraryState>();
      final localMatch = library.isShowSaved(show.id);
      if (mounted) {
        setState(() => _isSaved = localMatch);
      }
      final metadata = context.read<MetadataManager>();
      final perms = await metadata.showPermissions(
        show.id,
        source: show.source,
        context: show,
        inLibrary: localMatch,
        isPinned: show.isPinned,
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

  Future<void> _toggleSaved() async {
    final show = _show;
    if (show == null) return;
    final nextSaved = !_isSaved;
    final coordinator = context.read<LibraryWriteCoordinator>();
    final result = await coordinator.execute(
      SaveShowMutation(show: show, saved: nextSaved),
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

  Future<void> _playTrailer() async {
    final show = _show;
    final trailer = show?.trailer;
    if (show == null || trailer == null) return;
    final coordinator = context.read<PlaybackCoordinator>();
    await coordinator.setQueue(
      [trailer.toSong()],
      startIndex: 0,
      play: true,
      playbackContext: PlaybackContext(
        type: PlaybackContextType.show,
        id: show.id,
        name: show.title,
        source: show.source,
      ),
    );
  }

  Future<void> _shareShow() async {
    final show = _show;
    if (show == null) return;
    final metadata = context.read<MetadataManager>();
    final url = await metadata.getShareUrl(
      type: 'show',
      id: show.id,
      source: show.source,
    );
    if (url != null && url.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        context.showSuccessAlert(context.l10n.showLinkCopied);
      }
    }
  }

  void _setSort(String nextSort) {
    if (_sort == nextSort) return;
    setState(() => _sort = nextSort);
    unawaited(_loadShow(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = Theme.of(context).colorScheme.primary;
    final isMobile = isMobilePlatform || MediaQuery.sizeOf(context).width < 640;

    if (_isLoading && _show == null) {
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

    if (_error != null && _show == null) {
      final body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.podcasts_rounded, size: 42, color: colors.textMuted),
              const SizedBox(height: 12),
              Text(
                context.l10n.showFailedToLoad,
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
                onPressed: () => _loadShow(reset: true),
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

    final show = _show!;
    final description = TextParser.decodeHtmlEntities(show.description.trim());
    final kindLabel = show.isAudiobook
        ? context.l10n.showKindAudiobook
        : context.l10n.showKindPodcast;
    final topPadding = isMobile
        ? MediaQuery.paddingOf(context).top + kToolbarHeight + 8
        : 24.0;
    final hPad = isMobile ? 16.0 : 24.0;

    final canToggleFollow = _permissions == null ||
        (_isSaved
            ? _permissions!.canRemoveFromLibrary
            : _permissions!.canSaveToLibrary);
    final followButton = canToggleFollow
        ? FilledButton.icon(
            onPressed: _toggleSaved,
            icon: Icon(
              _isSaved ? Icons.check_rounded : Icons.add_rounded,
              size: 18,
            ),
            label: Text(
              _isSaved ? context.l10n.showFollowing : context.l10n.showFollow,
            ),
          )
        : const SizedBox.shrink();
    final trailerButton = show.trailer != null
        ? OutlinedButton.icon(
            onPressed: _playTrailer,
            icon: const Icon(
              Icons.play_arrow_rounded,
              size: 18,
            ),
            label: Text(context.l10n.showTrailer),
          )
        : null;
    final shareButton = IconButton(
      tooltip: context.l10n.showShareTooltip,
      onPressed: _shareShow,
      icon: Icon(
        Icons.share_outlined,
        color: colors.textSecondary,
      ),
    );
    final moreButton = Builder(
      builder: (btnCtx) => IconButton(
        tooltip: context.l10n.menuMoreOptions,
        onPressed: () => EntityContextMenus.showShowMenu(btnCtx, show: show),
        icon: Icon(
          Icons.more_horiz,
          color: colors.textSecondary,
        ),
      ),
    );

    final Widget actionButtons;
    if (isMobile) {
      if (trailerButton == null) {
        actionButtons = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(width: 48, child: Center(child: moreButton)),
            const SizedBox(width: 6),
            followButton,
            const SizedBox(width: 6),
            SizedBox(width: 48, child: Center(child: shareButton)),
          ],
        );
      } else {
        actionButtons = Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            followButton,
            trailerButton,
            shareButton,
            moreButton,
          ],
        );
      }
    } else {
      actionButtons = Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          followButton,
          ?trailerButton,
          shareButton,
          moreButton,
          if (show.ratingAverage != null)
            _RatingPill(
              average: show.ratingAverage!,
              count: show.ratingCount,
            ),
        ],
      );
    }

    final scrollView = CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(hPad, topPadding, hPad, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                            source: ArtworkSource.fromUrl(show.thumbnailUrl),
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
                      Text(
                        kindLabel.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        show.title,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                          height: 1.2,
                        ),
                      ),
                      if (show.publisher.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          show.publisher,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(width: double.infinity, child: actionButtons),
                    ],
                  )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 168,
                          height: 168,
                          child: ArtworkThumbnail(
                            source: ArtworkSource.fromUrl(show.thumbnailUrl),
                            size: ArtworkSize.large,
                            sizeOverride: 168,
                            fit: BoxFit.cover,
                            placeholder: ColoredBox(
                              color: colors.surfaceSubtle,
                              child: Icon(
                                Icons.podcasts_rounded,
                                size: 56,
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
                            Text(
                              kindLabel.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: accent,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              show.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                color: colors.textPrimary,
                                height: 1.15,
                              ),
                            ),
                            if (show.publisher.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                show.publisher,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            actionButtons,
                          ],
                        ),
                      ),
                    ],
                  ),
                if (show.topics.isNotEmpty ||
                    (isMobile && show.ratingAverage != null)) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (isMobile && show.ratingAverage != null)
                        _RatingPill(
                          average: show.ratingAverage!,
                          count: show.ratingCount,
                        ),
                      for (final topic in show.topics)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: colors.borderSubtle),
                          ),
                          child: Text(
                            topic.title,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () => setState(
                      () => _descriptionExpanded = !_descriptionExpanded,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          description,
                          maxLines: _descriptionExpanded ? null : 3,
                          overflow: _descriptionExpanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: colors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                        if (description.length > 180) ...[
                          const SizedBox(height: 4),
                          Text(
                            _descriptionExpanded
                                ? context.l10n.searchShowLess
                                : context.l10n.showShowMore,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      show.isAudiobook
                          ? context.l10n.showChaptersCount(_totalEpisodes)
                          : context.l10n.showAllEpisodesCount(_totalEpisodes),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (!show.isAudiobook)
                      SegmentedButton<String>(
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: [
                          ButtonSegment(
                            value: 'newest',
                            label: Text(context.l10n.showSortNewest),
                          ),
                          ButtonSegment(
                            value: 'oldest',
                            label: Text(context.l10n.showSortOldest),
                          ),
                        ],
                        selected: {_sort},
                        onSelectionChanged: (sel) {
                          if (sel.isNotEmpty) _setSort(sel.first);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: colors.borderSubtle),
              ],
            ),
          ),
        ),
        if (_isLoading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: isMobile ? 4 : 12),
            sliver: SliverList.separated(
              itemCount: _episodes.length,
              separatorBuilder: (context, index) => Divider(
                height: 1,
                indent: isMobile ? 84 : 88,
                endIndent: 12,
                color: colors.borderSubtle,
              ),
              itemBuilder: (context, index) => EpisodeRow(
                episode: _episodes[index],
                queueEpisodes: _episodes,
                queueIndex: index,
              ),
            ),
          ),
        if (_nextOffset != null && !_isLoading)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: OutlinedButton(
                  onPressed: _isLoadingMore
                      ? null
                      : () => _loadShow(reset: false),
                  child: _isLoadingMore
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(context.l10n.showLoadMoreEpisodes),
                ),
              ),
            ),
          ),
        if (isMobile)
          const MobileBottomPaddingSliver(extra: 24)
        else
          const SliverToBoxAdapter(child: SizedBox(height: 36)),
      ],
    );

    if (!isMobile) return scrollView;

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
            show.title,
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
      body: scrollView,
    );
  }
}

class _RatingPill extends StatelessWidget {
  final double average;
  final int? count;

  const _RatingPill({required this.average, this.count});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = Theme.of(context).colorScheme.primary;
    final formattedCount = count != null ? ' (${_compactCount(count!)})' : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 15, color: accent),
          const SizedBox(width: 4),
          Text(
            '${average.toStringAsFixed(1)}$formattedCount',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  static String _compactCount(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '$n';
  }
}

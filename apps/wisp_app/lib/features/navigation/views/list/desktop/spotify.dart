// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/display/hover_underline.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'desktop_list_layout_metrics.dart';
import '../widgets/album_footer_info.dart';
import '../view.dart'
    show
        SharedListType,
        ListSortMethod,
        formatListTrackCount,
        formatListTotalDuration;

class DesktopSpotifyListView extends StatefulWidget {
  final String id;
  final SharedListType type;
  final String title;
  final String? subtitle;
  final List<GenericSimpleArtist>? subtitleArtists;
  final GenericSimpleUser? subtitleUser;
  final String imageUrl;
  final String? subtitleImageUrl;
  final String? description;
  final DateTime? releaseDate;
  final String? releaseDatePrecision;
  final String? label;
  final List<String> copyrights;
  final int totalTracks;
  final int totalDurationSecs;
  final bool isLiked;
  final bool? showLikeButton;
  final bool isLoading;
  final PlaybackContext viewContext;
  final PlaybackContext? recommendationsViewContext;

  final List<GenericSong> songs;
  final List<DateTime?>? datesAdded;
  final List<int> sortedIndices;

  final ListSortMethod sortMethod;
  final bool sortAscending;
  final bool pendingShuffle;
  final RepeatMode pendingRepeatMode;

  final bool showRecommendations;
  final List<GenericSong> recommendedSongs;
  final bool isLoadingRecommendations;
  final Set<String> addingRecommendationTrackIDs;
  final Set<String> addedRecommendationTrackIDs;
  final Set<int> selectedTrackIndices;
  final ValueChanged<int>? onTrackTap;
  final void Function(BuildContext context, GenericSong song, int sortedIndex, Offset? position)? onTrackRowContextMenu;

  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;
  final VoidCallback onToggleLoop;
  final VoidCallback onDownloadAll;
  final VoidCallback onToggleLike;
  final void Function(BuildContext context, Offset? position) onContextMenu;
  final void Function(int sortedIndex) onPlayTrack;
  final void Function(GenericSong song) onTrackToggleLike;
  final void Function(BuildContext context, GenericSong song, Offset? position)
  onTrackContextMenu;
  final void Function(ListSortMethod method) onSort;
  final ValueChanged<String> onSearchQueryChanged;
  final void Function(GenericSimpleAlbum? album)? onOpenAlbum;
  final void Function(GenericSimpleArtist artist)? onOpenArtist;
  final void Function(GenericSong song) onAddRecommendedTrack;
  final void Function(GenericSong song)? onPlayRecommendedTrack;
  final VoidCallback onRefreshRecommendations;
  final void Function(GenericSimpleUser user)? onOpenUser;
  final ScrollController scrollController;

  const DesktopSpotifyListView({
    super.key,
    required this.id,
    required this.type,
    required this.title,
    this.subtitle,
    this.subtitleUser,
    this.subtitleArtists,
    required this.imageUrl,
    this.subtitleImageUrl,
    this.description,
    this.releaseDate,
    this.releaseDatePrecision,
    this.label,
    this.copyrights = const [],
    required this.totalTracks,
    required this.totalDurationSecs,
    required this.isLiked,
    this.showLikeButton,
    required this.isLoading,
    required this.viewContext,
    this.recommendationsViewContext,
    required this.songs,
    this.datesAdded,
    required this.sortedIndices,
    required this.sortMethod,
    required this.sortAscending,
    this.pendingShuffle = false,
    this.pendingRepeatMode = RepeatMode.off,
    required this.showRecommendations,
    required this.recommendedSongs,
    required this.isLoadingRecommendations,
    required this.addingRecommendationTrackIDs,
    required this.addedRecommendationTrackIDs,
    required this.onPlayAll,
    required this.onShuffle,
    required this.onToggleLoop,
    required this.onDownloadAll,
    required this.onToggleLike,
    required this.onContextMenu,
    required this.onPlayTrack,
    required this.onTrackToggleLike,
    required this.onTrackContextMenu,
    this.selectedTrackIndices = const {},
    this.onTrackTap,
    this.onTrackRowContextMenu,
    required this.onSort,
    required this.onSearchQueryChanged,
    this.onOpenAlbum,
    this.onOpenArtist,
    required this.onAddRecommendedTrack,
    this.onPlayRecommendedTrack,
    required this.onRefreshRecommendations,
    this.onOpenUser,
    required this.scrollController,
  });

  @override
  State<DesktopSpotifyListView> createState() => _DesktopSpotifyListViewState();
}

class _DesktopSpotifyListViewState extends State<DesktopSpotifyListView> {
  final ValueNotifier<bool> _showStickyBarNotifier = ValueNotifier<bool>(false);
  Color? _stickyBarColor;
  bool _searchExpanded = false;
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<ColorScheme?> _paletteNotifier =
      ValueNotifier<ColorScheme?>(null);
  Brightness? _lastBrightness;
  int _paletteRequestId = 0;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
  }

  void _refreshPalette(Brightness brightness) {
    final provider = context.read<CoverArtPaletteProvider>();
    final cached = provider.cachedPaletteForImageUrl(
      widget.imageUrl,
      brightness: brightness,
    );
    _paletteNotifier.value = cached;
    if (cached != null || widget.imageUrl.isEmpty) {
      _paletteRequestId++;
      return;
    }
    final requestId = ++_paletteRequestId;
    provider
        .paletteForImageUrl(widget.imageUrl, brightness: brightness)
        .then((scheme) {
      if (!mounted || requestId != _paletteRequestId) return;
      _paletteNotifier.value = scheme;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (_lastBrightness != brightness) {
      _lastBrightness = brightness;
      _refreshPalette(brightness);
    }
  }

  @override
  void didUpdateWidget(covariant DesktopSpotifyListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
    }
    if (oldWidget.imageUrl != widget.imageUrl) {
      final brightness = _lastBrightness ?? Theme.of(context).brightness;
      _refreshPalette(brightness);
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    _showStickyBarNotifier.dispose();
    _paletteNotifier.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.scrollController.hasClients) return;
    final shouldShow = widget.scrollController.offset > 240;
    if (shouldShow != _showStickyBarNotifier.value) {
      _showStickyBarNotifier.value = shouldShow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final contentSurfaceColor = colors.canvas;
    final isLikedPlaylist =
        widget.type == SharedListType.playlist &&
        isLikedSongsPlaylistId(widget.id);

    return ValueListenableBuilder<ColorScheme?>(
      valueListenable: _paletteNotifier,
      builder: (context, palette, _) {
        final extractedPrimary = palette?.primary;
        final headerColor = extractedPrimary != null
            ? colors.tintedHeader(extractedPrimary)
            : (colors.isDark ? const Color(0xFF2A2A2A) : colors.surfaceElevated);
        _stickyBarColor = headerColor;

        final actionsRowColor = extractedPrimary != null
            ? colors.tintedSubtle(extractedPrimary)
            : (colors.isDark ? const Color(0xFF1A1A1A) : colors.surface);
        final headerInk = colors.onColor(headerColor);

        return Stack(
          children: [
            SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final metrics = DesktopListLayoutMetrics.fromPane(
                    paneWidth: constraints.maxWidth,
                    title: widget.title,
                    isPlaylist: widget.type == SharedListType.playlist,
                    hasDatesAdded: widget.datesAdded != null,
                    minArtworkSize: 128,
                    maxArtworkSize: 224,
                    minPadding: 14,
                    maxPadding: 24,
                    baseMaxTitleSize: 56,
                    minTitleSize: 24,
                    titleWeight: FontWeight.w700,
                    titleLineHeight: 0.96,
                  );
                  final hPad = metrics.horizontalPadding;
                  final availableWidth = metrics.availableWidth;

                  return WispSmoothScroll(
                    controller: widget.scrollController,
                    builder: (context, controller, physics) => CustomScrollView(
                      key: PageStorageKey(
                        'spotify_desktop_${widget.type}_${widget.id}',
                      ),
                      controller: controller,
                      physics: physics,
                      slivers: [
                        SliverToBoxAdapter(
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(color: headerColor),
                            child: Column(
                              children: [
                                _buildHeader(
                                  context,
                                  isLikedPlaylist,
                                  headerInk,
                                  metrics,
                                ),
                                _buildActionsRow(
                                  context,
                                  actionsRowColor,
                                  contentSurfaceColor,
                                  metrics,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: ColoredBox(
                            color: contentSurfaceColor,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 0),
                              child: Column(
                                children: [
                                  _buildTableHeader(
                                    context,
                                    availableWidth,
                                    metrics,
                                  ),
                                  const SizedBox(height: 2),
                                  const Divider(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        DecoratedSliver(
                          decoration: BoxDecoration(color: contentSurfaceColor),
                          sliver: SliverPadding(
                            padding: EdgeInsets.symmetric(horizontal: hPad),
                            sliver: _buildSongList(availableWidth, metrics),
                          ),
                        ),
                        if (widget.type == SharedListType.album)
                          SliverToBoxAdapter(
                            child: ColoredBox(
                              color: contentSurfaceColor,
                              child: AlbumFooterInfo(
                                releaseDate: widget.releaseDate,
                                releaseDatePrecision:
                                    widget.releaseDatePrecision,
                                label: widget.label,
                                copyrights: widget.copyrights,
                                padding: EdgeInsets.fromLTRB(
                                  hPad,
                                  24,
                                  hPad,
                                  32,
                                ),
                              ),
                            ),
                          ),
                        if (widget.showRecommendations)
                          SliverToBoxAdapter(
                            child: ColoredBox(
                              color: contentSurfaceColor,
                              child: Padding(
                                padding: EdgeInsets.all(hPad),
                                child: _buildRecommendations(context, metrics),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(bottom: false, child: _buildStickyBar(context)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool isLikedPlaylist,
    Color headerInk,
    DesktopListLayoutMetrics metrics,
  ) {
    final colors = context.colors;
    final headerSubtleInk = headerInk.withValues(alpha: 0.72);
    final descriptionText = widget.description?.trim();
    final hasDescription =
        descriptionText != null && descriptionText.isNotEmpty;
    final hPad = metrics.horizontalPadding;
    final artSize = metrics.artworkSize;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: artSize,
              height: artSize,
              child: isLikedPlaylist
                  ? const LikedSongsArt()
                  : ArtworkThumbnail(
                      source: ArtworkSource.fromUrl(widget.imageUrl),
                      size: ArtworkSize.large,
                      sizeOverride: artSize,
                      borderRadius: BorderRadius.circular(12),
                      fallbackIcon: widget.type == SharedListType.playlist
                          ? Icons.playlist_play
                          : Icons.album,
                      placeholderColor: colors.artworkPlaceholder,
                    ),
            ),
          ),
          SizedBox(width: metrics.isCompactHeader ? 16 : 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.type == SharedListType.playlist
                      ? context.l10n.commonPlaylist.toUpperCase()
                      : context.l10n.commonAlbum.toUpperCase(),
                  style: TextStyle(
                    color: headerSubtleInk,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.title,
                  style: TextStyle(
                    color: headerInk,
                    fontSize: metrics.titleFontSize,
                    height: 0.96,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (hasDescription) const SizedBox(height: 6),
                if (hasDescription)
                  buildParsedText(
                    context,
                    descriptionText,
                    style: TextStyle(color: headerSubtleInk, fontSize: 13),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 8),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    if (widget.subtitleUser != null) ...[
                      ArtworkThumbnail(
                        source: ArtworkSource.network(
                          widget.subtitleImageUrl ?? '',
                        ),
                        size: ArtworkSize.tiny,
                        sizeOverride: 20.0,
                        semanticLabel:
                            'Profile Picture of ${widget.subtitleUser?.displayName ?? widget.subtitle ?? ''}',
                        shape: ArtworkShape.circle,
                      ),
                      const SizedBox(width: 6),
                      HoverUnderline(
                        onTap: () =>
                            widget.onOpenUser?.call(widget.subtitleUser!),
                        builder: (hovering) => Text(
                          widget.subtitleUser!.displayName,
                          style: TextStyle(
                            color: headerInk,
                            fontWeight: FontWeight.w600,
                            decoration: hovering
                                ? TextDecoration.underline
                                : TextDecoration.none,
                          ),
                        ),
                      ),
                    ] else if (widget.subtitleArtists != null &&
                        widget.subtitleArtists!.isNotEmpty) ...[
                      for (int i = 0; i < widget.subtitleArtists!.length; i++) ...[
                        HoverUnderline(
                          cursor: SystemMouseCursors.click,
                          onTap: () => widget.onOpenArtist?.call(
                            widget.subtitleArtists![i],
                          ),
                          builder: (hovering) => Text(
                            widget.subtitleArtists![i].name,
                            style: TextStyle(
                              color: headerInk,
                              fontWeight: FontWeight.w600,
                              decoration: hovering
                                  ? TextDecoration.underline
                                  : TextDecoration.none,
                            ),
                          ),
                        ),
                        if (i < widget.subtitleArtists!.length - 1)
                          Text(', ', style: TextStyle(color: headerInk)),
                      ],
                    ] else if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty)
                      Text(
                        widget.subtitle!,
                        style: TextStyle(
                          color: headerInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (widget.totalTracks > 0) ...[
                      Text(' • ', style: TextStyle(color: headerSubtleInk)),
                      Text(
                        formatListTrackCount(widget.totalTracks, context.l10n),
                        style: TextStyle(color: headerSubtleInk),
                      ),
                    ],
                    if (widget.totalDurationSecs > 0) ...[
                      Text(', ', style: TextStyle(color: headerSubtleInk)),
                      Text(
                        formatListTotalDuration(widget.totalDurationSecs, context.l10n),
                        style: TextStyle(color: headerSubtleInk),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionsRow(
    BuildContext context,
    Color actionsRowColor,
    Color contentSurfaceColor,
    DesktopListLayoutMetrics metrics,
  ) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;
    final hPad = metrics.horizontalPadding;
    final expandedSearchWidth = (metrics.availableWidth * 0.45)
        .clamp(130.0, 220.0)
        .toDouble();

    final primaryControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
          Selector<WispAudioHandler, bool>(
            selector: (context, player) =>
                player.isPlaying &&
                player.currentTrack != null &&
                player.playbackContext?.matches(widget.viewContext) == true,
            builder: (context, isPlayingList, _) {
              return SizedBox(
                width: 54,
                height: 54,
                child: GenericFilledButton(
                  onPressed: widget.isLoading ? null : widget.onPlayAll,
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                  child: Icon(
                    isPlayingList ? Icons.pause : Icons.play_arrow,
                    size: 30,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 16),
          Selector<WispAudioHandler, bool>(
            selector: (context, player) {
              final isActive =
                  player.currentTrack != null &&
                  player.playbackContext?.matches(widget.viewContext) == true;
              return isActive ? player.shuffleEnabled : widget.pendingShuffle;
            },
            builder: (context, shuffleActive, _) {
              return GenericIconButton(
                onPressed: widget.onShuffle,
                icon: Icon(
                  Icons.shuffle,
                  color: shuffleActive
                      ? colorScheme.primary
                      : colors.textSecondary,
                  size: 24,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          Selector<WispAudioHandler, RepeatMode>(
            selector: (context, player) {
              final isActive =
                  player.currentTrack != null &&
                  player.playbackContext?.matches(widget.viewContext) == true;
              return isActive ? player.repeatMode : widget.pendingRepeatMode;
            },
            builder: (context, repeatMode, _) {
              return GenericIconButton(
                onPressed: widget.onToggleLoop,
                icon: Icon(
                  repeatMode == RepeatMode.one
                      ? Icons.repeat_one
                      : Icons.repeat,
                  color: repeatMode != RepeatMode.off
                      ? colorScheme.primary
                      : colors.textSecondary,
                  size: 24,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          GenericIconButton(
            onPressed: widget.onDownloadAll,
            icon: Icon(
              Icons.download_for_offline_outlined,
              color: colors.textSecondary,
              size: 26,
            ),
          ),
          const SizedBox(width: 8),
          if (widget.showLikeButton ?? (widget.type == SharedListType.album)) ...[
            GenericIconButton(
              onPressed: widget.onToggleLike,
              icon: Icon(
                widget.isLiked ? Icons.favorite : Icons.favorite_border,
                color: widget.isLiked
                    ? colorScheme.primary
                    : colors.textSecondary,
                size: 26,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Builder(
            builder: (buttonContext) {
              return GenericIconButton(
                onPressed: () => widget.onContextMenu(buttonContext, null),
                icon: Icon(
                  Icons.more_horiz,
                  color: colors.textSecondary,
                  size: 26,
                ),
              );
            },
          ),
      ],
    );

    final filterControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          width: _searchExpanded ? expandedSearchWidth : 36,
          height: 36,
            decoration: _searchExpanded
                ? BoxDecoration(
                    color: colors.hoverOverlay,
                    borderRadius: BorderRadius.circular(4),
                  )
                : null,
            child: _searchExpanded
                ? Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.search,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          autofocus: true,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            hintText: context.l10n.listSearchInList,
                            hintStyle: TextStyle(
                              color: colors.textMuted,
                              fontSize: 13,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: widget.onSearchQueryChanged,
                        ),
                      ),
                      GenericIconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          Icons.close,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          widget.onSearchQueryChanged('');
                          setState(() => _searchExpanded = false);
                        },
                      ),
                    ],
                  )
                : GenericIconButton(
                    onPressed: () => setState(() => _searchExpanded = true),
                    icon: Icon(
                      Icons.search,
                      color: colors.textSecondary,
                      size: 22,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          PopupMenuButton<ListSortMethod>(
            tooltip: context.l10n.listSortBy,
            color: colors.surfaceElevated,
            onSelected: widget.onSort,
            itemBuilder: (context) => [
              _buildSortMenuItem(context.l10n.listSortIndex, ListSortMethod.position),
              _buildSortMenuItem(context.l10n.listSortTitle, ListSortMethod.title),
              _buildSortMenuItem(context.l10n.listSortArtist, ListSortMethod.author),
              if (widget.type == SharedListType.playlist)
                _buildSortMenuItem(context.l10n.listSortAlbum, ListSortMethod.album),
              if (widget.type == SharedListType.playlist)
                _buildSortMenuItem(context.l10n.listSortDateAdded, ListSortMethod.addedAt),
              _buildSortMenuItem(context.l10n.listSortDuration, ListSortMethod.duration),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _sortMethodLabel(widget.sortMethod),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_drop_down, color: colors.textSecondary),
              ],
            ),
          ),
      ],
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 1],
          colors: [actionsRowColor, contentSurfaceColor],
        ),
      ),
      child: metrics.wrapActions
          ? Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [primaryControls, filterControls],
            )
          : Row(
              children: [
                primaryControls,
                const Spacer(),
                filterControls,
              ],
            ),
    );
  }

  String _sortMethodLabel(ListSortMethod method) {
    final l10n = context.l10n;
    switch (method) {
      case ListSortMethod.position:
        return l10n.listSortIndex;
      case ListSortMethod.title:
        return l10n.listSortTitle;
      case ListSortMethod.author:
        return l10n.listSortArtist;
      case ListSortMethod.album:
        return l10n.listSortAlbum;
      case ListSortMethod.addedAt:
        return l10n.listSortDateAdded;
      case ListSortMethod.duration:
        return l10n.listSortDuration;
      case ListSortMethod.source:
        return l10n.listSortSource;
    }
  }

  PopupMenuItem<ListSortMethod> _buildSortMenuItem(
    String label,
    ListSortMethod method,
  ) {
    final isSelected = widget.sortMethod == method;
    return PopupMenuItem<ListSortMethod>(
      value: method,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? Theme.of(context).colorScheme.primary
                    : context.colors.textPrimary,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          if (isSelected)
            Icon(
              widget.sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 16,
              color: Theme.of(context).colorScheme.primary,
            ),
        ],
      ),
    );
  }

  Widget _buildTableHeader(
    BuildContext context,
    double availableWidth,
    DesktopListLayoutMetrics metrics,
  ) {
    final colors = context.colors;
    final isPlaylist = widget.type == SharedListType.playlist;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              '#',
              style: TextStyle(color: colors.textMuted, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(width: 60),
          Expanded(
            flex: 3,
            child: _buildSortableColumn(
              context,
              context.l10n.listSortTitle,
              ListSortMethod.title,
            ),
          ),
          if (isPlaylist && metrics.showAlbumColumn)
            Expanded(
              flex: 2,
              child: _buildSortableColumn(
                context,
                context.l10n.listSortAlbum,
                ListSortMethod.album,
              ),
            ),
          if (metrics.showDateAddedColumn)
            SizedBox(
              width: 120,
              child: _buildSortableColumn(
                context,
                context.l10n.listSortDateAdded,
                ListSortMethod.addedAt,
              ),
            ),
          const SizedBox(width: 36),
          SizedBox(
            width: 88,
            child: Align(
              alignment: Alignment.centerRight,
              child: _buildSortableColumn(
                context,
                '',
                ListSortMethod.duration,
                icon: Icon(
                  Icons.access_time,
                  size: 16,
                  color: colors.textMuted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildSortableColumn(
    BuildContext context,
    String label,
    ListSortMethod method, {
    Widget? icon,
  }) {
    final colors = context.colors;
    final isSelected = widget.sortMethod == method;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => widget.onSort(method),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?icon,
            if (label.isNotEmpty)
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected
                        ? colors.textPrimary
                        : colors.textSecondary,
                    fontSize: 13,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ),
            if (isSelected) ...[
              const SizedBox(width: 4),
              Icon(
                widget.sortAscending
                    ? Icons.arrow_drop_up
                    : Icons.arrow_drop_down,
                color: colors.textPrimary,
                size: 16,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSongList(
    double availableWidth,
    DesktopListLayoutMetrics metrics,
  ) {
    final isPlaylist = widget.type == SharedListType.playlist;
    final showDate = metrics.showDateAddedColumn;

    return SliverFixedExtentList(
      itemExtent: 60.0,
      delegate: SliverChildBuilderDelegate((context, rowIndex) {
        if (rowIndex >= widget.sortedIndices.length) return null;
        final originalIndex = widget.sortedIndices[rowIndex];
        if (originalIndex >= widget.songs.length) return null;
        final song = widget.songs[originalIndex];
        final dateAdded =
            (showDate &&
                widget.datesAdded != null &&
                originalIndex < widget.datesAdded!.length)
            ? widget.datesAdded![originalIndex]
            : null;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: TrackRow(
            track: song,
            style: AppStyle.Spotify,
            viewContext: widget.viewContext,
            index: rowIndex,
            playIconLocation: PlayIconLocation.number,
            isSelected: widget.selectedTrackIndices.contains(originalIndex),
            showAlbumName: isPlaylist && metrics.showAlbumColumn,
            showDateAdded: showDate,
            dateAdded: dateAdded,
            showDuration: true,
            trailing: SizedBox(
              width: 36,
              child: Center(
                child: LikeButton(
                  track: song,
                  hoverOnlyWhenUnliked: true,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            onTap: () => (widget.onTrackTap ?? widget.onPlayTrack)(rowIndex),
            onPlayPause: () => widget.onPlayTrack(rowIndex),
            onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
            onArtistTap: (artist) => widget.onOpenArtist?.call(artist),
            onMoreTap: (buttonContext) {
              if (widget.onTrackRowContextMenu != null) {
                widget.onTrackRowContextMenu!(buttonContext, song, rowIndex, null);
              } else {
                widget.onTrackContextMenu(buttonContext, song, null);
              }
            },
            onSecondaryTapDown: (details) {
              if (widget.onTrackRowContextMenu != null) {
                widget.onTrackRowContextMenu!(
                  context,
                  song,
                  rowIndex,
                  details.globalPosition,
                );
              } else {
                widget.onTrackContextMenu(
                  context,
                  song,
                  details.globalPosition,
                );
              }
            },
          ),
        );
      }, childCount: widget.sortedIndices.length, addAutomaticKeepAlives: false),
    );
  }

  Widget _buildRecommendations(
    BuildContext context,
    DesktopListLayoutMetrics metrics,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.listRecommended,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    Text(
                      context.l10n.listRecommendedSubtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GenericFilledButton.icon(
                onPressed: widget.isLoadingRecommendations
                    ? null
                    : widget.onRefreshRecommendations,
                icon: widget.isLoadingRecommendations
                    ? const WispSpinner(size: 14, strokeWidth: 2)
                    : const Icon(Icons.refresh, size: 16),
                label: Text(context.l10n.listRefresh),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < widget.recommendedSongs.length; i++) ...[
          () {
            final song = widget.recommendedSongs[i];
            final isAdding = widget.addingRecommendationTrackIDs.contains(
              song.id,
            );
            final isAdded = widget.addedRecommendationTrackIDs.contains(
              song.id,
            );

            return RepaintBoundary(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: TrackRow(
                  track: song,
                  style: AppStyle.Spotify,
                  viewContext: widget.recommendationsViewContext ?? widget.viewContext,
                  index: null,
                  playIconLocation: PlayIconLocation.art,
                  showAlbumName: metrics.showAlbumColumn,
                  showDuration: false,
                  onTap: widget.onPlayRecommendedTrack != null
                      ? () => widget.onPlayRecommendedTrack!(song)
                      : null,
                  onPlayPause: widget.onPlayRecommendedTrack != null
                      ? () => widget.onPlayRecommendedTrack!(song)
                      : null,
                  onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
                  onArtistTap: (artist) => widget.onOpenArtist?.call(artist),
                  trailing: GenericFilledButton(
                    onPressed: (isAdding || isAdded)
                        ? null
                        : () => widget.onAddRecommendedTrack(song),
                    child: isAdding
                        ? const WispSpinner(size: 14, strokeWidth: 2)
                        : Text(isAdded ? context.l10n.listAdded : context.l10n.listAdd),
                  ),
                ),
              ),
            );
          }(),
        ],
      ],
    );
  }

  Widget _buildStickyBar(BuildContext context) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;
    final stickyBg = _stickyBarColor ?? colors.chrome;
    final stickyInk = colors.onColor(stickyBg);

    return RepaintBoundary(
      child: ValueListenableBuilder<bool>(
        valueListenable: _showStickyBarNotifier,
        builder: (context, showStickyBar, child) {
          return IgnorePointer(
            ignoring: !showStickyBar,
            child: AnimatedSlide(
              offset: showStickyBar ? Offset.zero : const Offset(0, -1),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: showStickyBar ? 1 : 0,
                duration: const Duration(milliseconds: 140),
                alwaysIncludeSemantics: true,
                child: child,
              ),
            ),
          );
        },
        child: Container(
          height: 58,
          decoration: BoxDecoration(
            color: stickyBg.withValues(alpha: 0.96),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Selector<WispAudioHandler, bool>(
                selector: (context, player) =>
                    player.isPlaying &&
                    player.currentTrack != null &&
                    player.playbackContext?.matches(widget.viewContext) == true,
                builder: (context, isPlayingList, _) {
                  return SizedBox(
                    width: 38,
                    height: 38,
                    child: GenericFilledButton(
                      onPressed: widget.isLoading ? null : widget.onPlayAll,
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      shape: const CircleBorder(),
                      padding: EdgeInsets.zero,
                      child: Icon(
                        isPlayingList ? Icons.pause : Icons.play_arrow,
                        size: 22,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.title,
                  style: TextStyle(
                    color: stickyInk,
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

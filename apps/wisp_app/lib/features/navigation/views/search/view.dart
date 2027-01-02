// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/shared/widgets/cards/album_card.dart';
import 'package:wisp/shared/widgets/cards/artist_card.dart';
import 'package:wisp/shared/widgets/cards/best_match_card.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/cards/show_card.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';
import 'package:wisp/shared/widgets/rows/album_row.dart';
import 'package:wisp/shared/widgets/rows/artist_row.dart';
import 'package:wisp/shared/widgets/rows/episode_row.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/rows/playlist_row.dart';
import 'package:wisp/shared/widgets/rows/show_row.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/search/state/search_state.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/services/playlist_playback_helper.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';

enum SearchTab { tracks, artists, albums, playlists, podcasts, episodes }

class SearchPageView extends StatelessWidget {
  final String? query;
  final String? source;

  const SearchPageView({
    super.key,
    this.query,
    this.source,
  });

  @override
  Widget build(BuildContext context) {
    return SearchView(
      initialQuery: query,
      initialSource: source,
    );
  }
}

class SearchView extends StatefulWidget {
  final String? initialQuery;
  final String? initialSource;

  const SearchView({
    super.key,
    this.initialQuery,
    this.initialSource,
  });

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  late final TextEditingController _searchController;
  final ScrollController _scrollController = ScrollController();
  Timer? _debounceTimer;
  late final SearchState _searchState;
  int _lastSubmitSignal = 0;

  bool _isLoading = false;
  String? _error;
  String _lastQuery = '';

  List<GenericSong> _tracks = [];
  List<GenericSimpleArtist> _artists = [];
  List<GenericAlbum> _albums = [];
  List<GenericPlaylist> _playlists = [];
  List<GenericShow> _shows = [];
  List<GenericEpisode> _episodes = [];
  SearchBestMatch? _bestMatch;

  int _searchRequestSeq = 0;
  bool _showAllDesktopSongs = false;
  SearchTab _selectedTab = SearchTab.tracks;

  static const int _desktopTopSongsCount = 4;

  double _desktopTopPanelHeight(AppStyle style) {
    const rowHeight = 48.0;
    const rowVerticalPadding = 8.0;
    const rowTotalHeight = rowHeight + (rowVerticalPadding * 2);
    final originalFrameOverhead = style == AppStyle.Original ? 14.0 : 0.0;
    return (rowTotalHeight * _desktopTopSongsCount) + originalFrameOverhead;
  }

  @override
  void initState() {
    super.initState();
    _searchState = context.read<SearchState>();
    _searchController = _searchState.controller;
    _lastSubmitSignal = _searchState.submitSignal;
    _searchController.addListener(_onSearchChanged);
    _searchState.addListener(_onSearchSubmitted);

    final hasRouteParams =
        (widget.initialQuery?.trim().isNotEmpty ?? false) ||
        (widget.initialSource?.trim().isNotEmpty ?? false);
    if (hasRouteParams) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _applyRouteParams(
          query: widget.initialQuery,
          source: widget.initialSource,
          fallbackToController: true,
        );
      });
    } else {
      final controllerQuery = _searchController.text.trim();
      if (controllerQuery.isNotEmpty) {
        _performSearch(controllerQuery);
      }
    }
  }

  @override
  void didUpdateWidget(covariant SearchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery ||
        widget.initialSource != oldWidget.initialSource) {
      _applyRouteParams(
        query: widget.initialQuery,
        source: widget.initialSource,
      );
    }
  }

  void _applyRouteParams({
    String? query,
    String? source,
    bool fallbackToController = false,
  }) {
    final trimmedSource = source?.trim();
    if (trimmedSource != null && trimmedSource.isNotEmpty) {
      _searchState.setSelectedSource(trimmedSource);
    }

    final trimmedQuery = query?.trim();
    if (trimmedQuery != null && trimmedQuery.isNotEmpty) {
      _debounceTimer?.cancel();
      if (_searchController.text != trimmedQuery) {
        _searchController.text = trimmedQuery;
        _searchController.selection = TextSelection.collapsed(
          offset: _searchController.text.length,
        );
      }
      _performSearch(trimmedQuery);
      return;
    }

    if (fallbackToController) {
      final controllerQuery = _searchController.text.trim();
      if (controllerQuery.isNotEmpty) {
        _performSearch(controllerQuery);
      }
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchState.removeListener(_onSearchSubmitted);
    _scrollController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounceTimer?.cancel();
    final immediateQuery = _searchController.text.trim();
    if (immediateQuery.isEmpty) {
      if (_lastQuery.isNotEmpty || _isLoading) {
        _clearResults();
      }
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 700), () {
      final query = _searchController.text.trim();
      if (query.isNotEmpty && query != _lastQuery) {
        _performSearch(query);
      }
    });
  }

  void _onSearchSubmitted() {
    if (_lastSubmitSignal == _searchState.submitSignal) return;
    _lastSubmitSignal = _searchState.submitSignal;
    _debounceTimer?.cancel();

    final query = _searchController.text.trim();
    if (query.isNotEmpty) {
      _performSearch(query);
    } else {
      _clearResults();
    }
  }

  List<String> _availableSources(MetadataManager metadataManager) {
    return metadataManager
        .getCartridgesWithCapability(MetadataCapability.search)
        .map((p) => p.cartridgeId.toLowerCase())
        .toList();
  }

  Future<void> _performSearch(String query) async {
    if (!mounted) return;
    final requestSeq = ++_searchRequestSeq;

    final metadataManager = context.read<MetadataManager>();
    final availableSources = _availableSources(metadataManager);
    if (availableSources.isEmpty) {
      setState(() {
        _isLoading = false;
        _tracks = [];
        _artists = [];
        _albums = [];
        _playlists = [];
        _bestMatch = null;
        _error = context.l10n.searchDisabledError;
      });
      return;
    }

    final selectedSource =
        availableSources.contains(_searchState.selectedSource)
        ? _searchState.selectedSource
        : availableSources.first;

    setState(() {
      _isLoading = true;
      _error = null;
      _lastQuery = query;
      _showAllDesktopSongs = false;
    });

    SearchResults results = SearchResults(
      tracks: const [],
      artists: const [],
      albums: const [],
      playlists: const [],
    );
    String? fetchError;

    try {
      results = await metadataManager.search(
        query,
        cartridgeId: selectedSource,
        limit: 20,
      );
    } catch (e) {
      fetchError = e.toString();
    }

    if (!mounted || requestSeq != _searchRequestSeq) return;

    setState(() {
      _tracks = results.tracks;
      _artists = results.artists;
      _albums = results.albums;
      _playlists = results.playlists;
      _shows = results.shows;
      _episodes = results.episodes;
      _bestMatch = results.bestMatch ??
          (results.tracks.isNotEmpty
              ? SearchBestMatch.track(results.tracks.first)
              : null);
      _error = fetchError != null &&
              _tracks.isEmpty &&
              _shows.isEmpty &&
              _episodes.isEmpty
          ? fetchError
          : null;
      _isLoading = false;
    });

    // Record to history only when we got at least some results and no error
    // blew the whole search away.
    if (_error == null &&
        (_tracks.isNotEmpty ||
            _artists.isNotEmpty ||
            _albums.isNotEmpty ||
            _playlists.isNotEmpty ||
            _shows.isNotEmpty ||
            _episodes.isNotEmpty)) {
      _searchState.addToHistory(query);
    }

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _clearSearch() {
    _searchState.clear();
  }

  void _clearResults() {
    _searchRequestSeq++;
    setState(() {
      _isLoading = false;
      _showAllDesktopSongs = false;
      _lastQuery = '';
      _tracks = [];
      _artists = [];
      _albums = [];
      _playlists = [];
      _shows = [];
      _episodes = [];
      _bestMatch = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    context.select<MetadataManager, String>(
      (m) => _availableSources(m).join(','),
    );
    final metadataManager = context.read<MetadataManager>();
    final availableSources = _availableSources(metadataManager);
    final selectedSource = context.select<SearchState, String>(
      (state) => state.selectedSource,
    );
    if (availableSources.isEmpty) {
      return const CartridgeDisabledState();
    }

    final effectiveSource = availableSources.contains(selectedSource)
        ? selectedSource
        : availableSources.first;

    if (effectiveSource != selectedSource) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_searchState.selectedSource == effectiveSource) return;
        _searchState.setSelectedSource(effectiveSource);
      });
    }

    final isDesktop = isDesktopPlatform;

    // The parent Scaffold has resizeToAvoidBottomInset: false (the player bar
    // and nav bar live outside it in the Column, so enabling it there causes
    // the body to over-shrink). We handle keyboard avoidance here instead.
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          if (isDesktop)
            const SizedBox(height: 8)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                children: [
                  Expanded(child: _buildSearchField()),
                  const SizedBox(width: 10),
                  if (availableSources.length > 1) ...[
                    const SizedBox(width: 8),
                    _buildSourceSelector(availableSources, effectiveSource),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: _SearchKeyboardInsetPadding(
              enabled: !isDesktop,
              child: _buildContent(isDesktop, effectiveSource),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(bool isDesktop, String effectiveSource) {
    if (_lastQuery.isEmpty) {
      // Mobile shows history (or the original placeholder when empty).
      // Desktop keeps the simple centred prompt — history lives in the
      // title bar dropdown instead.
      return isDesktop
          ? _buildPromptState()
          : _buildMobileHistoryOrPrompt();
    }

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return _buildErrorState();
    }

    final hasAny =
        _tracks.isNotEmpty ||
        _artists.isNotEmpty ||
        _albums.isNotEmpty ||
        _playlists.isNotEmpty ||
        _shows.isNotEmpty ||
        _episodes.isNotEmpty;
    if (!hasAny) {
      return _buildEmptyState(context.l10n.searchNoResults);
    }

    if (!isDesktop) {
      return _buildMobileContent(effectiveSource);
    }

    return _buildDesktopContent();
  }

  Widget _buildSearchField() {
    final colors = context.colors;
    final tokens = context.tokens;
    final style = context.appStyle;
    final isApple = style == AppStyle.AppleMusic;
    final isOriginal = style == AppStyle.Original;
    final radius = isOriginal ? 999.0 : (isApple ? 10.0 : 8.0);
    final borderSide = isApple
        ? BorderSide(color: colors.borderSubtle, width: 0.75)
        : BorderSide.none;
    final clearIcon = isApple
        ? CupertinoIcons.clear_circled_solid
        : (isOriginal ? Icons.close_rounded : Icons.clear);

    return TextField(
      controller: _searchController,
      style: TextStyle(color: colors.textPrimary),
      decoration: InputDecoration(
        hintText: context.l10n.searchInputHint,
        hintStyle: TextStyle(color: colors.textMuted),
        prefixIcon: Icon(tokens.searchIcon, color: colors.textSecondary),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _searchController,
          builder: (context, value, _) {
            if (value.text.isEmpty) {
              return const SizedBox.shrink();
            }
            return GenericIconButton(
              icon: Icon(clearIcon, color: colors.textSecondary),
              onPressed: _clearSearch,
            );
          },
        ),
        filled: true,
        fillColor: colors.inputFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: borderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: borderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: isApple
              ? BorderSide(color: Theme.of(context).colorScheme.primary)
              : borderSide,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _searchState.submit(),
    );
  }

  Widget _buildMobileContent(String effectiveSource) {
    final colors = context.colors;
    final isTrackOnly = (_tracks.isNotEmpty &&
        _artists.isEmpty &&
        _albums.isEmpty &&
        _playlists.isEmpty &&
        _shows.isEmpty &&
        _episodes.isEmpty);
    final activeTab = isTrackOnly ? SearchTab.tracks : _selectedTab;
    final itemCount = switch (activeTab) {
      SearchTab.tracks => _tracks.length,
      SearchTab.artists => _artists.length,
      SearchTab.albums => _albums.length,
      SearchTab.playlists => _playlists.length,
      SearchTab.podcasts => _shows.length,
      SearchTab.episodes => _episodes.length,
    };

    return WispCustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.searchBestMatch,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                _buildMobileBestMatchCard(),
                const SizedBox(height: 12),
                _buildMobileTypePills(effectiveSource),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: itemCount == 0
              ? SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        context.l10n.searchNoTabResults(
                          _labelForTab(context, activeTab).toLowerCase(),
                        ),
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    ),
                  ),
                )
              : activeTab == SearchTab.episodes
                  ? SliverList.builder(
                      itemCount: itemCount,
                      itemBuilder: (context, index) => RepaintBoundary(
                        child: EpisodeRow(
                          episode: _episodes[index],
                          showShowName: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                        ),
                      ),
                    )
                  : SliverFixedExtentList(
                      itemExtent: 66,
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final row = switch (activeTab) {
                            SearchTab.tracks =>
                              _buildMobileTrackRow(_tracks[index]),
                            SearchTab.artists =>
                              _buildMobileArtistRow(_artists[index]),
                            SearchTab.albums =>
                              _buildMobileAlbumRow(_albums[index]),
                            SearchTab.playlists =>
                              _buildMobilePlaylistRow(_playlists[index]),
                            SearchTab.podcasts => Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: ShowRow(
                                show: _shows[index],
                                height: 52,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                              ),
                            ),
                            SearchTab.episodes => const SizedBox.shrink(),
                          };
                          return RepaintBoundary(child: row);
                        },
                        childCount: itemCount,
                        addAutomaticKeepAlives: false,
                      ),
                    ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: mobileBottomBarPadding(context, extra: 16)),
        ),
      ],
    );
  }

  Widget _buildMobileBestMatchCard() {
    final best = _resolveBestMatch();
    if (best == null) {
      return _buildEmptyCard(context.l10n.searchNoBestMatch);
    }

    VoidCallback? onPlay;
    VoidCallback? onTap;

    switch (best.kind) {
      case SearchBestMatchKind.track:
        final track = best.track!;
        onTap = () => _playSearchTrack(track);
        onPlay = () => _toggleTrackPlayback(track);
      case SearchBestMatchKind.artist:
        final artist = best.artist!;
        onPlay = () => _toggleContextPlayback(
              contextType: PlaybackContextType.artist,
              contextId: artist.id,
              playAction: () => _playArtist(context, artist.id),
            );
      case SearchBestMatchKind.album:
        final album = best.album!;
        onPlay = () => _toggleContextPlayback(
              contextType: PlaybackContextType.album,
              contextId: album.id,
              playAction: () => _playAlbum(context, album.id),
            );
      case SearchBestMatchKind.playlist:
        final playlist = best.playlist!;
        onPlay = () => _toggleContextPlayback(
              contextType: PlaybackContextType.playlist,
              contextId: playlist.id,
              playAction: () => _playPlaylist(context, playlist),
            );
      case SearchBestMatchKind.show:
        break;
      case SearchBestMatchKind.episode:
        final ep = best.episode!;
        onPlay = ep.isVideoOnly
            ? null
            : () => _toggleTrackPlayback(ep.toSong());
    }

    return BestMatchCard(
      bestMatch: best,
      isMobile: true,
      onTap: onTap,
      onPlay: onPlay,
    );
  }

  Widget _buildMobileTypePills(String effectiveSource) {
    final isTrackOnly = (_tracks.isNotEmpty &&
        _artists.isEmpty &&
        _albums.isEmpty &&
        _playlists.isEmpty &&
        _shows.isEmpty &&
        _episodes.isEmpty);
    final supportsPodcasts = context.read<MetadataManager>().hasCapability(
      MetadataCapability.podcasts,
      cartridgeId: effectiveSource.isNotEmpty ? effectiveSource : null,
    );
    final tabs = isTrackOnly
        ? const [SearchTab.tracks]
        : [
            SearchTab.tracks,
            SearchTab.artists,
            SearchTab.albums,
            SearchTab.playlists,
            if (_shows.isNotEmpty || supportsPodcasts) SearchTab.podcasts,
            if (_episodes.isNotEmpty || supportsPodcasts) SearchTab.episodes,
          ];

    if (!tabs.contains(_selectedTab)) {
      _selectedTab = tabs.first;
    }

    final colors = context.colors;
    final style = context.appStyle;
    final isApple = style == AppStyle.AppleMusic;
    final isOriginal = style == AppStyle.Original;
    final primary = Theme.of(context).colorScheme.primary;
    final chipRadius = isOriginal ? 16.0 : (isApple ? 10.0 : 20.0);

    return WispSingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((tab) {
          final isSelected = _selectedTab == tab;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: Text(
                _labelForTab(context, tab),
                style: TextStyle(
                  color: isSelected
                      ? (isOriginal
                            ? primary
                            : Theme.of(context).colorScheme.onPrimary)
                      : colors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              selected: isSelected,
              showCheckmark: false,
              onSelected: (_) => setState(() => _selectedTab = tab),
              backgroundColor: colors.isDark
                  ? colors.surfaceElevated
                  : colors.surfaceSubtle,
              selectedColor: isOriginal
                  ? primary.withValues(alpha: colors.isDark ? 0.22 : 0.14)
                  : primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(chipRadius),
              ),
              side: isOriginal && isSelected
                  ? BorderSide(color: primary.withValues(alpha: 0.45))
                  : (isApple && !isSelected
                        ? BorderSide(color: colors.borderSubtle, width: 0.75)
                        : const BorderSide(color: Colors.transparent)),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildMobileTrackRow(GenericSong track) {
    final searchContext = PlaybackContext(
      type: PlaybackContextType.searchResults,
      name: _lastQuery,
      id: '',
      source: track.source,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: TrackRow(
        track: track,
        viewContext: searchContext,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        showArtistInline: true,
        showDuration: true,
        onTap: () => _playSearchTrack(track),
        onPlayPause: () => _toggleTrackPlayback(track),
        onSecondaryTapDown: (details) {
          EntityContextMenus.showTrackMenu(
            context,
            track: track,
            globalPosition: details.globalPosition,
          );
        },
        onLongPress: () {
          EntityContextMenus.showTrackMenu(context, track: track);
        },
        onMoreTap: (buttonContext) =>
            _openTrackMenuFromButton(buttonContext, track),
        onArtistTap: (artist) {
          AppNavigation.instance.openArtist(
            context,
            artistId: artist.id,
            initialArtist: artist,
            source: artist.source,
          );
        },
      ),
    );
  }

  Widget _buildMobileArtistRow(GenericSimpleArtist artist) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ArtistRow(
        artist: artist,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        playPosition: GenericRowPlayPosition.cover,
      ),
    );
  }

  Widget _buildMobileAlbumRow(GenericAlbum album) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: AlbumRow(
        album: album,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        playPosition: GenericRowPlayPosition.cover,
      ),
    );
  }

  Widget _buildMobilePlaylistRow(GenericPlaylist playlist) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: PlaylistRow(
        playlist: playlist,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        playPosition: GenericRowPlayPosition.cover,
      ),
    );
  }

  String _labelForTab(BuildContext context, SearchTab tab) {
    final l10n = context.l10n;
    switch (tab) {
      case SearchTab.tracks:
        return l10n.searchTabTracks;
      case SearchTab.artists:
        return l10n.libraryArtists;
      case SearchTab.albums:
        return l10n.libraryAlbums;
      case SearchTab.playlists:
        return l10n.libraryPlaylists;
      case SearchTab.podcasts:
        return l10n.libraryPodcasts;
      case SearchTab.episodes:
        return l10n.searchTabEpisodes;
    }
  }

  Widget _buildDesktopContent() {
    final songs = _buildSuggestedSongs();

    return WispSingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildDesktopTopRow(songs),
            const SizedBox(height: 24),
            if (_artists.isNotEmpty) ...[
              CardRail(
                title: context.l10n.libraryArtists,
                items: _artists,
                itemBuilder: (context, artist) {
                  return ArtistCard(artist: artist);
                },
              ),
            ],
            if (_albums.isNotEmpty) ...[
              CardRail(
                title: context.l10n.libraryAlbums,
                items: _albums,
                itemBuilder: (context, album) {
                  return AlbumCard(album: album);
                },
              ),
            ],
            if (_playlists.isNotEmpty) ...[
              CardRail(
                title: context.l10n.libraryPlaylists,
                items: _playlists,
                itemBuilder: (context, playlist) {
                  return PlaylistCard(playlist: playlist);
                },
              ),
            ],
            if (_shows.isNotEmpty) ...[
              CardRail(
                title: context.l10n.searchPodcastsAndShows,
                items: _shows,
                itemBuilder: (context, show) {
                  return ShowCard(show: show);
                },
              ),
            ],
            if (_episodes.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Text(
                  context.l10n.searchTabEpisodes,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
              for (final ep in _episodes.take(10))
                EpisodeRow(
                  episode: ep,
                  showShowName: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopTopRow(List<GenericSong> songs) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const headerHeight = 36.0;
        final isCompact = constraints.maxWidth < 1060;
        final effectiveHeight = _desktopTopPanelHeight(context.appStyle);
        final hasMoreSongs = songs.length > _desktopTopSongsCount;
        final songsMaxItems =
            _showAllDesktopSongs ? songs.length : _desktopTopSongsCount;

        final bestMatchHeader = SizedBox(
          height: headerHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: _buildSectionTitle(context.l10n.searchBestMatch),
          ),
        );

        final songsHeader = SizedBox(
          height: headerHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildSectionTitle(context.l10n.searchSongs),
              if (hasMoreSongs)
                GenericTextButton(
                  onPressed: () {
                    setState(
                      () => _showAllDesktopSongs = !_showAllDesktopSongs,
                    );
                  },
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 32),
                  visualDensity: VisualDensity.compact,
                  child: Text(
                    _showAllDesktopSongs
                        ? context.l10n.searchShowLess
                        : context.l10n.searchSeeAll,
                  ),
                ),
            ],
          ),
        );

        final songsPanel = _showAllDesktopSongs
            ? _buildSongsPanel(songs, maxItems: songsMaxItems)
            : SizedBox(
                height: effectiveHeight,
                child: _buildSongsPanel(songs, maxItems: songsMaxItems),
              );

        final topResultPanel = SizedBox(
          height: effectiveHeight,
          child: _buildTopResultCard(),
        );

        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bestMatchHeader,
              const SizedBox(height: 16),
              topResultPanel,
              const SizedBox(height: 24),
              songsHeader,
              const SizedBox(height: 16),
              songsPanel,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bestMatchHeader,
                  const SizedBox(height: 16),
                  topResultPanel,
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  songsHeader,
                  const SizedBox(height: 16),
                  songsPanel,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionTitle(String label) {
    final style = context.appStyle;
    final fontSize = switch (style) {
      AppStyle.AppleMusic => 24.0,
      AppStyle.Original => 26.0,
      AppStyle.Spotify => 28.0,
    };
    final letterSpacing = switch (style) {
      AppStyle.AppleMusic => -0.4,
      AppStyle.Original => -0.2,
      AppStyle.Spotify => 0.0,
    };
    return Text(
      label,
      style: TextStyle(
        color: context.colors.textPrimary,
        fontSize: fontSize,
        letterSpacing: letterSpacing,
        fontWeight: FontWeight.w700,
        height: 1,
      ),
    );
  }

  Widget _buildTopResultCard() {
    final best = _resolveBestMatch();
    if (best == null) {
      return _buildEmptyCard(context.l10n.searchNoTopResult);
    }

    VoidCallback? onPlay;
    switch (best.kind) {
      case SearchBestMatchKind.track:
        final track = best.track!;
        onPlay = () => _toggleTrackPlayback(track);
      case SearchBestMatchKind.artist:
        final artist = best.artist!;
        onPlay = () => _toggleContextPlayback(
              contextType: PlaybackContextType.artist,
              contextId: artist.id,
              playAction: () => _playArtist(context, artist.id),
            );
      case SearchBestMatchKind.album:
        final album = best.album!;
        onPlay = () => _toggleContextPlayback(
              contextType: PlaybackContextType.album,
              contextId: album.id,
              playAction: () => _playAlbum(context, album.id),
            );
      case SearchBestMatchKind.playlist:
        final playlist = best.playlist!;
        onPlay = () => _toggleContextPlayback(
              contextType: PlaybackContextType.playlist,
              contextId: playlist.id,
              playAction: () => _playPlaylist(context, playlist),
            );
      case SearchBestMatchKind.show:
        break;
      case SearchBestMatchKind.episode:
        final ep = best.episode!;
        onPlay = ep.isVideoOnly
            ? null
            : () => _toggleTrackPlayback(ep.toSong());
    }

    return BestMatchCard(
      bestMatch: best,
      onPlay: onPlay,
    );
  }

  Widget _buildSongsPanel(List<GenericSong> songs, {int maxItems = 4}) {
    if (songs.isEmpty) {
      return _buildEmptyCard(context.l10n.searchNoSongsFound);
    }

    final visibleSongs = songs.take(maxItems).toList();
    final searchSource = visibleSongs.isNotEmpty
        ? visibleSongs.first.source
        : _searchState.selectedSource;
    final searchContext = PlaybackContext(
      type: PlaybackContextType.searchResults,
      name: _lastQuery,
      id: '',
      source: searchSource,
    );

    final colors = context.colors;
    final tokens = context.tokens;
    final style = context.appStyle;
    final isOriginal = style == AppStyle.Original;

    final list = Column(
      mainAxisSize: MainAxisSize.min,
      children: visibleSongs.map((track) {
        return RepaintBoundary(
          child: TrackRow(
            track: track,
            viewContext: searchContext,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            showArtistInline: true,
            showDuration: true,
            durationColumnWidth: tokens.trackRowDurationWidth,
            onArtistTap: (artist) {
              AppNavigation.instance.openArtist(
                context,
                artistId: artist.id,
                initialArtist: artist,
                source: artist.source,
              );
            },
            onArtistSecondaryTapDown: (artist, details) {
              EntityContextMenus.showArtistMenu(
                context,
                artist: artist,
                globalPosition: details.globalPosition,
              );
            },
            onTap: () => _playSearchTrack(track),
            onPlayPause: () => _toggleTrackPlayback(track),
            onSecondaryTapDown: (details) {
              EntityContextMenus.showTrackMenu(
                context,
                track: track,
                globalPosition: details.globalPosition,
              );
            },
            onMoreTap: (buttonContext) =>
                _openTrackMenuFromButton(buttonContext, track),
            trailing: SizedBox(
              width: 28,
              child: LikeButton(
                track: track,
                showTooltip: false,
                hoverOnlyWhenUnliked: true,
                iconSize: 16,
                padding: const EdgeInsets.all(2),
                constraints: const BoxConstraints(
                  minWidth: 24,
                  minHeight: 24,
                ),
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        );
      }).toList(),
    );

    if (isOriginal) {
      return Container(
        alignment: Alignment.topCenter,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: list,
      );
    }

    return list;
  }

  Widget _buildSourceSelector(
    List<String> availableSources,
    String selectedSource,
  ) {
    final colors = context.colors;
    final style = context.appStyle;
    final selectorRadius = switch (style) {
      AppStyle.Original => 999.0,
      AppStyle.AppleMusic => 10.0,
      AppStyle.Spotify => 8.0,
    };
    final fallbackMusicIcon = switch (style) {
      AppStyle.AppleMusic => CupertinoIcons.music_note,
      AppStyle.Original => Icons.music_note_rounded,
      AppStyle.Spotify => Icons.music_note,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(selectorRadius),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selectedSource,
          dropdownColor: colors.surfaceElevated,
          iconEnabledColor: colors.textSecondary,
          selectedItemBuilder: (_) => availableSources
              .map(
                (source) => CartridgeIcon(
                  cartridgeId: source,
                  type: 'metadata',
                  size: 18,
                  fallbackIcon: fallbackMusicIcon,
                ),
              )
              .toList(),
          items: availableSources
              .map(
                (source) => DropdownMenuItem<String>(
                  value: source,
                  child: CartridgeIcon(
                    cartridgeId: source,
                    type: 'metadata',
                    size: 18,
                    fallbackIcon: fallbackMusicIcon,
                  ),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value == null) return;
            _searchState.setSelectedSource(value);
            final query = _searchController.text.trim();
            if (query.isNotEmpty) {
              _performSearch(query);
            }
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mobile: history or prompt (shown when query is empty)
  // ---------------------------------------------------------------------------

  Widget _buildMobileHistoryOrPrompt() {
    return Selector<SearchState, String>(
      selector: (_, state) => state.history.join('\u0000'),
      builder: (context, _, _) {
        final history = context.read<SearchState>().history;
        if (history.isEmpty) return _buildPromptState();

        return WispCustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.searchRecentSearches,
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    GenericTextButton(
                      onPressed: _searchState.clearHistory,
                      foregroundColor: context.colors.textMuted,
                      textStyle: const TextStyle(fontSize: 12),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(context.l10n.cacheDialogClearAll),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: history.length,
                addAutomaticKeepAlives: false,
                itemBuilder: (context, index) =>
                    _buildMobileHistoryItem(history[index]),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: mobileBottomBarPadding(context, extra: 16),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMobileHistoryItem(String query) {
    final colors = context.colors;
    final tokens = context.tokens;
    final style = context.appStyle;
    final isApple = style == AppStyle.AppleMusic;
    final isOriginal = style == AppStyle.Original;
    final historyIcon = isApple
        ? CupertinoIcons.clock
        : (isOriginal ? Icons.history_rounded : Icons.history);
    final closeIcon = isApple
        ? CupertinoIcons.xmark
        : (isOriginal ? Icons.close_rounded : Icons.close);

    final row = InkWell(
      borderRadius: tokens.cardRadius,
      onTap: () {
        _searchController.text = query;
        _searchController.selection = TextSelection.collapsed(
          offset: query.length,
        );
        _searchState.submit();
      },
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isOriginal ? 12 : 4,
          vertical: 10,
        ),
        child: Row(
          children: [
            Icon(historyIcon, size: 18, color: colors.textMuted),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                query,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _searchState.removeFromHistory(query),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Icon(
                  closeIcon,
                  size: 16,
                  color: colors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (isOriginal) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: colors.surface,
          borderRadius: tokens.cardRadius,
          child: row,
        ),
      );
    }

    if (isApple) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          Divider(height: 1, indent: 36, color: colors.borderSubtle),
        ],
      );
    }

    return row;
  }

  Widget _buildPromptState() {
    final colors = context.colors;
    final tokens = context.tokens;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(tokens.searchIcon, size: 64, color: colors.textMuted),
          const SizedBox(height: 14),
          Text(
            context.l10n.searchPrompt,
            style: TextStyle(color: colors.textMuted, fontSize: 16),
          ),
        ],
      ),
    );
  }


  Widget _buildErrorState() {
    final colors = context.colors;
    final style = context.appStyle;
    final errorIcon = switch (style) {
      AppStyle.AppleMusic => CupertinoIcons.exclamationmark_circle,
      AppStyle.Original => Icons.error_outline_rounded,
      AppStyle.Spotify => Icons.error_outline,
    };
    final retryIcon = switch (style) {
      AppStyle.AppleMusic => CupertinoIcons.refresh,
      AppStyle.Original => Icons.refresh_rounded,
      AppStyle.Spotify => Icons.refresh,
    };
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(errorIcon, size: 64, color: colors.textMuted),
          const SizedBox(height: 16),
          Text(
            context.l10n.searchSomethingWentWrong,
            style: TextStyle(color: colors.textSecondary, fontSize: 18),
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? '',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textMuted),
          ),
          const SizedBox(height: 20),
          GenericFilledButton.icon(
            onPressed: () => _performSearch(_lastQuery),
            icon: Icon(retryIcon),
            label: Text(context.l10n.commonRetry),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String label) {
    return Center(
      child: Text(
        label,
        style: TextStyle(color: context.colors.textMuted, fontSize: 16),
      ),
    );
  }

  Widget _buildEmptyCard(String label) {
    final colors = context.colors;
    final tokens = context.tokens;
    final isApple = context.appStyle == AppStyle.AppleMusic;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: tokens.cardRadius,
        border: isApple
            ? Border.all(color: colors.borderSubtle, width: 0.75)
            : null,
      ),
      child: Text(label, style: TextStyle(color: colors.textSecondary)),
    );
  }

  SearchBestMatch? _resolveBestMatch() {
    if (_bestMatch != null) {
      return _bestMatch;
    }
    if (_tracks.isNotEmpty) {
      return SearchBestMatch.track(_tracks.first);
    }
    if (_artists.isNotEmpty) {
      return SearchBestMatch.artist(_artists.first);
    }
    if (_albums.isNotEmpty) {
      return SearchBestMatch.album(_albums.first);
    }
    if (_playlists.isNotEmpty) {
      return SearchBestMatch.playlist(_playlists.first);
    }
    if (_shows.isNotEmpty) {
      return SearchBestMatch.show(_shows.first);
    }
    if (_episodes.isNotEmpty) {
      return SearchBestMatch.episode(_episodes.first);
    }
    return null;
  }

  List<GenericSong> _buildSuggestedSongs() {
    if (_tracks.isEmpty) return const [];
    final bestTrack = _bestMatch?.kind == SearchBestMatchKind.track
        ? _bestMatch?.track
        : null;
    if (bestTrack == null) {
      return _tracks.take(8).toList();
    }

    return _tracks.where((song) => song.id != bestTrack.id).take(8).toList();
  }

  void _playSearchTrack(GenericSong track) {
    if (_tracks.isEmpty) {
      _playSearchQueueWithTracks([track], 0);
      return;
    }

    final inResultsIndex = _tracks.indexWhere((item) => item.id == track.id);
    if (inResultsIndex >= 0) {
      _playSearchQueueWithTracks(_tracks, inResultsIndex);
      return;
    }

    _playSearchQueueWithTracks([track, ..._tracks], 0);
  }

  void _playSearchQueueWithTracks(List<GenericSong> queue, int index) {
    if (queue.isEmpty || index < 0 || index >= queue.length) return;

    final playback = context.read<PlaybackCoordinator>();

    unawaited(
      playback.setQueue(
        queue,
        startIndex: index,
        play: true,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.searchResults,
          name: _lastQuery,
          id: '',
          source: queue[index].source,
        ),
      ),
    );
  }

  void _toggleTrackPlayback(GenericSong track) {
    final player = context.read<WispAudioHandler>();
    if (player.currentTrack?.id == track.id) {
      final playback = context.read<PlaybackCoordinator>();
      if (player.isPlaying) {
        unawaited(playback.pause());
        return;
      }
      if (player.state == PlaybackState.paused) {
        unawaited(playback.play());
        return;
      }
    }

    _playSearchTrack(track);
  }

  void _toggleContextPlayback({
    required PlaybackContextType contextType,
    required String contextId,
    required Future<void> Function() playAction,
  }) {
    final player = context.read<WispAudioHandler>();
    final playback = context.read<PlaybackCoordinator>();
    final currentContext = player.playbackContext;

    if (currentContext != null &&
        currentContext.type == contextType &&
        currentContext.id == contextId &&
        player.currentTrack != null) {
      if (player.isPlaying) {
        unawaited(playback.pause());
        return;
      }
      if (player.state == PlaybackState.paused) {
        unawaited(playback.play());
        return;
      }
    }

    unawaited(playAction());
  }

  Future<void> _playAlbum(BuildContext context, String albumId) async {
    final metadataManager = context.read<MetadataManager>();
    final playback = context.read<PlaybackCoordinator>();

    try {
      final album = await metadataManager.getAlbumInfo(
        albumId,
        cartridgeId: _searchState.selectedSource,
      );
      final tracks = album.songs ?? [];
      if (tracks.isEmpty) return;

      await playback.setQueue(
        tracks,
        startIndex: 0,
        play: true,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.album,
          name: album.title,
          id: album.id,
          source: album.source,
        ),
      );
    } catch (_) {}
  }

  Future<void> _playPlaylist(
    BuildContext context,
    GenericPlaylist playlist,
  ) async {
    await PlaylistPlaybackHelper.startPlaylistPlayback(context, playlist);
    if (context.mounted) {
      context.read<LibraryFolderState>().markPlaylistPlayed(playlist.id);
    }
  }

  Future<void> _playArtist(BuildContext context, String artistId) async {
    final metadataManager = context.read<MetadataManager>();
    final playback = context.read<PlaybackCoordinator>();

    try {
      final artist = await metadataManager.getArtistInfo(
        artistId,
        cartridgeId: _searchState.selectedSource,
      );
      final tracks = artist.topSongs;
      if (tracks.isEmpty) return;

      await playback.setQueue(
        tracks,
        startIndex: 0,
        play: true,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.artist,
          name: artist.name,
          id: artist.id,
          source: artist.source,
        ),
      );
    } catch (_) {}
  }

  void _openTrackMenuFromButton(BuildContext buttonContext, GenericSong track) {
    final renderBox = buttonContext.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      EntityContextMenus.showTrackMenu(context, track: track);
      return;
    }

    final origin = renderBox.localToGlobal(Offset.zero);
    final anchorRect = Rect.fromLTWH(
      origin.dx,
      origin.dy,
      renderBox.size.width,
      renderBox.size.height,
    );

    EntityContextMenus.showTrackMenu(
      context,
      track: track,
      anchorRect: anchorRect,
    );
  }
}

class _SearchKeyboardInsetPadding extends StatelessWidget {
  final bool enabled;
  final Widget child;

  const _SearchKeyboardInsetPadding({
    required this.enabled,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bottom = enabled ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: child,
    );
  }
}

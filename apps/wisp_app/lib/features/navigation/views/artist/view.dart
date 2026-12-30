// Copyright © 2026 wizeshi

/// Artist detail view
library;

import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/text_parser.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/services/audio/blocked_artists_store.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/data/cache/metadata_diff.dart';
import 'package:wisp/data/cache/metadata_revalidator.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/menus/adaptive_context_menu.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/menus/inspect_dialog.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/cards/album_card.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import '../list/view.dart';

import 'desktop/spotify.dart';
import 'desktop/apple_music.dart';
import 'desktop/original.dart';
import 'mobile/spotify.dart';
import 'mobile/apple_music.dart';
import 'mobile/original.dart';

enum ArtistDiscographyFilter { all, albums, singlesAndEps, compilations }

class ArtistDetailView extends StatefulWidget {
  final String artistId;
  final String? source;
  final GenericSimpleArtist? initialArtist;

  const ArtistDetailView({
    super.key,
    required this.artistId,
    this.source,
    this.initialArtist,
  });

  @override
  State<ArtistDetailView> createState() => ArtistDetailViewState();
}

class ArtistDetailViewState extends State<ArtistDetailView> {
  bool _isLoading = true;
  bool _isRefreshing = false;
  MetadataRevalidatorToken _revalidationToken = MetadataRevalidatorToken();
  GenericArtist? _artist;
  ArtistDiscographyFilter _discographyFilter = ArtistDiscographyFilter.all;
  bool _discographyNewestFirst = true;
  final ScrollController _scrollController = ScrollController();

  GenericArtist? get artist => _artist;
  String get heroImageUrl {
    final header = _artist?.headerImageUrl?.trim() ?? '';
    if (header.isNotEmpty) return header;
    final gallery = _artist?.galleryImages ?? const <String>[];
    if (gallery.isNotEmpty && gallery.first.trim().isNotEmpty) {
      return gallery.first.trim();
    }
    final thumb = _artist?.thumbnailUrl.trim() ?? '';
    if (thumb.isNotEmpty) return thumb;
    return widget.initialArtist?.thumbnailUrl ?? '';
  }

  String get _effectiveSource =>
      _artist?.source ??
      widget.initialArtist?.source ??
      widget.source ??
      context.read<MetadataManager>().activeCartridgeId;
  ScrollController get scrollController => _scrollController;
  String formatNumber(int value) => _formatNumber(value);
  Widget buildDesktopTopSongsSection() => _buildDesktopTopSongsSection();
  Widget buildMobileHeader(
    String name,
    String imageUrl,
    int followers,
    int? monthlyListeners,
  ) =>
      _buildMobileHeader(name, imageUrl, followers, monthlyListeners);
  Widget buildMobileActionsRow({required bool useAppleIcons}) =>
      _buildMobileActionsRow(useAppleIcons: useAppleIcons);
  Widget buildMobileAboutSection() => _buildMobileAboutSection();
  Widget buildMobileAppleTopSongsGrid() => _buildMobileAppleTopSongsGrid();
  Widget buildMobileAppleAlbumsRow() => _buildMobileAppleAlbumsRow();
  Widget buildActionsRow({
    required bool useAppleIcons,
    Gradient? backgroundGradient,
    bool onDarkMedia = false,
    EdgeInsetsGeometry? padding,
  }) =>
      _buildActionsRow(
        useAppleIcons: useAppleIcons,
        backgroundGradient: backgroundGradient,
        onDarkMedia: onDarkMedia,
        padding: padding,
      );
  Widget buildTopTracksSection({
    String title = 'Top Songs',
    bool spotifyStyle = false,
  }) =>
      _buildTopTracksSection(title: title, spotifyStyle: spotifyStyle);
  Widget buildSpotifyAlbumsSection({bool isDesktop = true}) =>
      buildDiscographySection(isDesktop: isDesktop, useGrid: false);
  Widget buildAlbumsGrid(bool isDesktop) =>
      buildDiscographySection(isDesktop: isDesktop, useGrid: true);
  Widget buildDiscographySection({
    required bool isDesktop,
    bool useGrid = false,
  }) =>
      _buildDiscographySection(isDesktop: isDesktop, useGrid: useGrid);
  Widget buildFeaturingSection({required bool isDesktop}) =>
      _buildFeaturingSection(isDesktop: isDesktop);
  Widget buildAppearsOnSection({required bool isDesktop}) =>
      _buildAppearsOnSection(isDesktop: isDesktop);
  Widget buildGalleryStrip({bool isMobile = false}) =>
      _buildGalleryStrip(isMobile: isMobile);
  Widget buildAboutSection({bool isMobile = false}) =>
      _buildAboutSection(isMobile: isMobile);
  Widget buildAboutStat(String label, String value) =>
      _buildAboutStat(label, value);
  bool _restoredScrollOffset = false;
  final PageController _appleTopSongsPageController = PageController(
    viewportFraction: 0.9,
  );
  final ValueNotifier<List<Color>?> _actionsColorsNotifier =
      ValueNotifier<List<Color>?>(null);
  final ValueNotifier<bool> _showMobileAppleTitle = ValueNotifier<bool>(false);
  String? _lastPaletteImageUrl;
  Brightness? _lastPaletteBrightness;
  int _paletteRequestId = 0;

  void _refreshActionsColors(
    String imageUrl,
    Brightness brightness,
    WispColors colors,
  ) {
    if (_lastPaletteImageUrl == imageUrl &&
        _lastPaletteBrightness == brightness) {
      return;
    }
    _lastPaletteImageUrl = imageUrl;
    _lastPaletteBrightness = brightness;
    final paletteProvider = context.read<CoverArtPaletteProvider>();
    final cached = paletteProvider.cachedPaletteForImageUrl(
      imageUrl,
      brightness: brightness,
    );
    if (cached != null || imageUrl.isEmpty) {
      _paletteRequestId++;
      final nextColors = _computeActionsColorsFromPalette(cached, colors);
      if (_actionsColorsNotifier.value != nextColors) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _actionsColorsNotifier.value = nextColors;
        });
      }
      return;
    }
    final reqId = ++_paletteRequestId;
    paletteProvider
        .paletteForImageUrl(imageUrl, brightness: brightness)
        .then((palette) {
      if (!mounted || reqId != _paletteRequestId) return;
      _actionsColorsNotifier.value = _computeActionsColorsFromPalette(
        palette,
        context.colors,
      );
    });
  }

  List<Color> _computeActionsColorsFromPalette(
    ColorScheme? palette,
    WispColors colors,
  ) {
    final rawPrimary = palette?.primary;
    if (rawPrimary == null) {
      final fallback = colors.isDark
          ? const Color(0xFF1E1E1E)
          : colors.surfaceElevated;
      return [fallback, colors.isDark ? fallback : colors.surface];
    }
    if (!colors.isDark) {
      return [
        colors.tintedHeader(rawPrimary),
        colors.tintedSubtle(rawPrimary),
      ];
    }
    final fakeColor = HSLColor.fromColor(rawPrimary);
    final color = fakeColor
        .withLightness(log(fakeColor.lightness + 1) / log(3))
        .toColor();
    final colorHSL = HSLColor.fromColor(color);
    final trueColor = colorHSL
        .withLightness(colorHSL.lightness * 0.5)
        .toColor();

    return [color, trueColor];
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleArtistScroll);
    _loadArtist();
  }

  @override
  void didUpdateWidget(covariant ArtistDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistId != widget.artistId ||
        oldWidget.source != widget.source) {
      if (_scrollController.hasClients) {
        NavigationHistory.instance.saveScrollOffset(
          'artist_${oldWidget.artistId}',
          _scrollController.offset,
        );
        _scrollController.jumpTo(0);
      }
      _revalidationToken.cancel();
      _revalidationToken = MetadataRevalidatorToken();
      _artist = null;
      _discographyFilter = ArtistDiscographyFilter.all;
      _discographyNewestFirst = true;
      _isLoading = true;
      _isRefreshing = false;
      _restoredScrollOffset = false;
      _lastPaletteImageUrl = null;
      _lastPaletteBrightness = null;
      _paletteRequestId++;
      _showMobileAppleTitle.value = false;
      _loadArtist();
    }
  }

  void _handleArtistScroll() {
    if (!_scrollController.hasClients) return;
    final showTitle = _scrollController.offset > 280;
    if (showTitle != _showMobileAppleTitle.value) {
      _showMobileAppleTitle.value = showTitle;
    }
  }

  @override
  void dispose() {
    _revalidationToken.cancel();
    _scrollController.removeListener(_handleArtistScroll);
    if (_scrollController.hasClients) {
      NavigationHistory.instance.saveScrollOffset(
        'artist_${widget.artistId}',
        _scrollController.offset,
      );
    }
    _appleTopSongsPageController.dispose();
    _actionsColorsNotifier.dispose();
    _showMobileAppleTitle.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadArtist() async {
    final metadataManager = context.read<MetadataManager>();
    if (!metadataManager.hasEnabledCartridges) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
      return;
    }

    await MetadataRevalidator.revalidate<GenericArtist>(
      token: _revalidationToken,
      loadCache: () => metadataManager.getCachedArtist(
        widget.artistId,
        source: widget.source,
      ),
      fetchRemote: () =>
          metadataManager.fetchArtist(widget.artistId, source: widget.source),
      hasChanged: (curr, fresh) => MetadataDiff.hasArtistChanged(curr, fresh),
      onData: (artist, {required fromCache}) {
        if (!mounted) return;
        setState(() {
          _artist = artist;

        if (!_restoredScrollOffset) {
          _restoredScrollOffset = true;
          final savedOffset = NavigationHistory.instance.getScrollOffset(
            'artist_${widget.artistId}',
          );
          if (savedOffset != null && savedOffset > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_scrollController.hasClients) return;
              _scrollController.jumpTo(
                savedOffset.clamp(
                  0.0,
                  _scrollController.position.maxScrollExtent,
                ),
              );
            });
          }
        }

          _isLoading = false;
        });
      },
      onRefreshing: (refreshing) {
        if (mounted && _isRefreshing != refreshing) {
          setState(() => _isRefreshing = refreshing);
        }
      },
      onError: (e) {
        if (mounted && _artist == null) {
          context.showErrorAlert(context.l10n.artistFailedLoad('$e'));
        }
      },
    );
  }

  String _formatNumber(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  Future<void> _playTopTracks(int index) async {
    final tracks = _artist?.topSongs ?? [];
    if (tracks.isEmpty) return;
    await context.read<PlaybackCoordinator>().setQueue(
      tracks,
      startIndex: index,
      play: true,
      playbackContext: PlaybackContext(
        type: PlaybackContextType.artist,
        name: _artist?.name ?? '',
        id: _artist?.id ?? '',
        source: _effectiveSource,
      ),
    );
  }

  Future<void> _toggleTopTrackPlayback(int index) async {
    final coordinator = context.read<PlaybackCoordinator>();
    final player = context.read<global_audio_player.WispAudioHandler>();
    final tracks = _artist?.topSongs ?? [];
    if (index >= tracks.length) return;
    final track = tracks[index];
    if (player.currentTrack?.id == track.id &&
        player.playbackContext?.type == PlaybackContextType.artist &&
        player.playbackContext?.id == _artist?.id) {
      if (coordinator.effectiveIsPlaying) {
        await coordinator.pause();
      } else {
        await coordinator.play();
      }
      return;
    }
    await _playTopTracks(index);
  }

  bool _isCurrentArtistPlaying(global_audio_player.WispAudioHandler player) {
    final artistContext = PlaybackContext(
      type: PlaybackContextType.artist,
      id: _artist?.id ?? widget.artistId,
      name: _artist?.name ?? '',
      source: _artist?.source ?? widget.source ?? '',
    );
    return (player.playbackContext?.matches(artistContext) ?? false) &&
        player.currentTrack != null;
  }

  @override
  Widget build(BuildContext context) {
    final hasEnabledCartridges = context.select<MetadataManager, bool>(
      (m) => m.hasEnabledCartridges,
    );
    if (!hasEnabledCartridges) {
      return CartridgeDisabledState(
        message: context.l10n.homeNoMetadataCartridge,
      );
    }
    final appStyle = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );
    final colors = context.colors;
    final brightness = Theme.of(context).brightness;

    final isDesktop = isDesktopPlatform;
    final imageUrl =
        _artist?.thumbnailUrl ?? widget.initialArtist?.thumbnailUrl ?? '';
    final name =
        _artist?.name ?? widget.initialArtist?.name ?? context.l10n.commonArtist;
    final followers = _artist?.followers ?? 0;
    final description = _artist?.description?.trim() ?? '';

    _refreshActionsColors(imageUrl, brightness, colors);

    return ValueListenableBuilder<List<Color>?>(
      valueListenable: _actionsColorsNotifier,
      builder: (context, actionsColors, _) {
        final fallbackHeader = colors.isDark
            ? const Color(0xFF1E1E1E)
            : colors.surfaceElevated;
        final headerColor = actionsColors?[0] ?? fallbackHeader;
        final actionsRowColor =
            actionsColors?[1] ??
            (colors.isDark ? fallbackHeader : colors.surface);

        final showLoadingSpinner = _isLoading && _artist == null;
        Widget content = showLoadingSpinner
            ? const Center(child: CircularProgressIndicator())
            : _buildArtistContent(
                imageUrl,
                name,
                followers,
                description,
                isDesktop,
                appStyle,
                headerColor,
                actionsRowColor,
              );

        final wrappedContent = Stack(
          children: [
            content,
            if (_isRefreshing && !showLoadingSpinner)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: SizedBox(
                      height: 2,
                      child: LinearProgressIndicator(
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );

        if (isDesktop) {
          return wrappedContent;
        }

        if (appStyle == AppStyle.AppleMusic) {
          return Scaffold(
            backgroundColor: colors.canvas,
            extendBodyBehindAppBar: true,
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: ValueListenableBuilder<bool>(
                valueListenable: _showMobileAppleTitle,
                builder: (context, showTitle, _) {
                  return AppBar(
                    backgroundColor: showTitle
                        ? colors.canvas
                        : Colors.transparent,
                    elevation: 0,
                    leading: Padding(
                      padding: const EdgeInsets.all(6),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: showTitle
                              ? Colors.transparent
                              : Colors.black.withValues(alpha: 0.35),
                          shape: BoxShape.circle,
                        ),
                        child: GenericIconButton(
                          icon: Icon(
                            CupertinoIcons.back,
                            color: showTitle ? colors.textPrimary : Colors.white,
                          ),
                          onPressed: () => NavigationHistory.instance.goBack(),
                        ),
                      ),
                    ),
                    centerTitle: true,
                    title: AnimatedOpacity(
                      opacity: showTitle ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            body: wrappedContent,
          );
        }

        if (appStyle == AppStyle.Original) {
          return Scaffold(
            backgroundColor: colors.canvas,
            extendBodyBehindAppBar: true,
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: ValueListenableBuilder<bool>(
                valueListenable: _showMobileAppleTitle,
                builder: (context, showTitle, _) {
                  return AppBar(
                    backgroundColor: showTitle
                        ? colors.chrome
                        : Colors.transparent,
                    elevation: showTitle ? 2 : 0,
                    leading: GenericIconButton(
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.textPrimary,
                      ),
                      onPressed: () => NavigationHistory.instance.goBack(),
                    ),
                    title: AnimatedOpacity(
                      opacity: showTitle ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            body: wrappedContent,
          );
        }

        return Scaffold(
          backgroundColor: colors.canvas,
          appBar: AppBar(
            backgroundColor: colors.canvas,
            elevation: 0,
            leading: GenericIconButton(
              icon: Icon(
                appStyle == AppStyle.Original
                    ? Icons.arrow_back_rounded
                    : Icons.arrow_back,
                color: colors.textPrimary,
              ),
              onPressed: () => NavigationHistory.instance.goBack(),
            ),
            title: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ),
          body: wrappedContent,
        );
      },
    );
  }

  Widget _buildArtistContent(
    String imageUrl,
    String name,
    int followers,
    String description,
    bool isDesktop,
    AppStyle style,
    Color headerColor,
    Color actionsRowColor,
  ) {
    final isMobile = !isDesktop;

    if (isMobile) {
      switch (style) {
        case AppStyle.AppleMusic:
          return buildMobileArtistContentApple(
            imageUrl: imageUrl,
            name: name,
            followers: followers,
          );
        case AppStyle.Original:
          return buildMobileArtistContentOriginal(
            imageUrl: imageUrl,
            name: name,
            followers: followers,
            headerColor: headerColor,
          );
        case AppStyle.Spotify:
          return buildMobileArtistContentSpotify(
            imageUrl: imageUrl,
            name: name,
            followers: followers,
          );
      }
    }

    switch (style) {
      case AppStyle.AppleMusic:
        return buildDesktopArtistContentApple(
          imageUrl: imageUrl,
          name: name,
          followers: followers,
        );
      case AppStyle.Original:
        return buildDesktopArtistContentOriginal(
          imageUrl: imageUrl,
          name: name,
          followers: followers,
          description: description,
          headerColor: headerColor,
          actionsRowColor: actionsRowColor,
        );
      case AppStyle.Spotify:
        return buildDesktopArtistContentSpotify(
          imageUrl: imageUrl,
          name: name,
          followers: followers,
          description: description,
          actionsRowColor: actionsRowColor,
          headerColor: headerColor,
        );
    }
  }

  Widget _buildDesktopTopSongsSection() {
    final tracks = _artist?.topSongs ?? [];
    if (tracks.isEmpty) {
      return const SizedBox.shrink();
    }

    final displayTracks = tracks.take(9).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Top Songs'),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final maxColumnsByWidth = (constraints.maxWidth / 340).floor();
            final columnCount = maxColumnsByWidth.clamp(1, 3).toInt();
            final tracksPerColumn = (displayTracks.length / columnCount).ceil();

            final columns = <List<GenericSong>>[];
            for (var i = 0; i < displayTracks.length; i += tracksPerColumn) {
              columns.add(
                displayTracks
                    .skip(i)
                    .take(tracksPerColumn)
                    .toList(growable: false),
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (
                  var columnIndex = 0;
                  columnIndex < columns.length;
                  columnIndex++
                )
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: columnIndex == columns.length - 1 ? 0 : 18,
                      ),
                      child: Column(
                        children: [
                          for (
                            var trackIndex = 0;
                            trackIndex < columns[columnIndex].length;
                            trackIndex++
                          )
                            _buildDesktopTopSongRow(
                              track: columns[columnIndex][trackIndex],
                              index:
                                  (columnIndex * tracksPerColumn) + trackIndex,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildDesktopTopSongRow({
    required GenericSong track,
    required int index,
  }) {
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: TrackRow(
          track: track,
          index: null,
          viewContext: PlaybackContext(
            type: PlaybackContextType.artist,
            name: _artist?.name ?? '',
            id: _artist?.id ?? '',
            source: _effectiveSource,
          ),
          style: AppStyle.AppleMusic,
          height: 52,
          artworkSize: ArtworkSize.small,
          foldAlbumIntoSubtitle: true,
          showAlbumName: true,
          showDuration: false,
          onTap: () => _playTopTracks(index),
          onPlayPause: () => _toggleTopTrackPlayback(index),
          onSecondaryTapDown: (details) => EntityContextMenus.showTrackMenu(
            context,
            track: track,
            globalPosition: details.globalPosition,
          ),
          onLongPress: () =>
              EntityContextMenus.showTrackMenu(context, track: track),
          onMoreTap: (buttonContext) =>
              EntityContextMenus.showTrackMenu(buttonContext, track: track),
          onArtistTap: (artist) => AppNavigation.instance.openArtist(
            context,
            artistId: artist.id,
            initialArtist: artist,
            fallbackName: artist.name,
          ),
          onArtistSecondaryTapDown: (artist, details) =>
              EntityContextMenus.showArtistMenu(
                context,
                artist: artist,
                globalPosition: details.globalPosition,
              ),
          onAlbumTap: track.album?.id.isNotEmpty == true
              ? () => AppNavigation.instance.openSharedList(
                  context,
                  id: track.album!.id,
                  type: SharedListType.album,
                  initialTitle: track.album!.title,
                  initialThumbnailUrl: track.album!.thumbnailUrl,
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 31,
        fontWeight: FontWeight.w700,
        color: context.colors.textPrimary,
      ),
    );
  }

  Widget _buildMobileHeader(
    String name,
    String imageUrl,
    int followers,
    int? monthlyListeners,
  ) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: SizedBox(
            width: MediaQuery.of(context).size.width * 0.8,
            child: AspectRatio(
              aspectRatio: 1,
              child: ArtworkThumbnail(
                source: ArtworkSource.fromUrl(imageUrl),
                size: ArtworkSize.full,
                width: double.infinity,
                height: double.infinity,
                borderRadius: context.tokens.artworkRadius,
                fallbackIcon: context.tokens.personIcon,
                placeholder: Container(
                  color: colors.artworkPlaceholder,
                  child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                errorWidget: Icon(
                  Icons.person,
                  color: colors.textMuted,
                  size: 64,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        // Artist info
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              (monthlyListeners != null && monthlyListeners > 0)
                  ? Text(
                      '${_formatNumber(monthlyListeners)} monthly listeners',
                      style: TextStyle(color: colors.textMuted, fontSize: 14),
                    )
                  : Text(
                      '${_formatNumber(followers)} followers',
                      style: TextStyle(color: colors.textMuted, fontSize: 14),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileActionsRow({required bool useAppleIcons}) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          Consumer<LibraryState>(
            builder: (context, library, child) {
              final isFollowed = library.isArtistFollowed(widget.artistId);
              return GenericOutlinedButton(
                onPressed: () => _toggleFollowArtist(isFollowed),
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.border),
                borderRadius: BorderRadius.circular(999),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Text(
                isFollowed ? context.l10n.showFollowing : context.l10n.showFollow,
              ),
              );
            },
          ),
          const SizedBox(width: 4),
          Builder(
            builder: (buttonContext) {
              return GenericIconButton(
                icon: Icon(
                  useAppleIcons
                      ? CupertinoIcons.ellipsis_circle
                      : Icons.more_horiz,
                ),
                color: colors.textPrimary,
                onPressed: () => _showArtistOptions(buttonContext),
              );
            },
          ),
          const Spacer(),
          Selector<
            global_audio_player.WispAudioHandler,
            (bool, bool, bool, bool)
          >(
            selector: (context, player) => (
              _isCurrentArtistPlaying(player),
              player.isPlaying,
              player.isLoading,
              player.isBuffering,
            ),
            builder: (context, state, child) {
              final isCurrentPlaying = state.$1;
              final isPlaying = state.$2;
              final isLoading = state.$3;
              final isBuffering = state.$4;

              return Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                child: GenericIconButton(
                  icon: Icon(
                    isCurrentPlaying && isPlaying
                        ? (useAppleIcons
                              ? CupertinoIcons.pause_fill
                              : Icons.pause)
                        : (useAppleIcons
                              ? CupertinoIcons.play_fill
                              : Icons.play_arrow),
                    size: 30,
                  ),
                  color: colorScheme.onPrimary,
                  onPressed: () async {
                    if (_isLoading) return;
                    final coordinator = context.read<PlaybackCoordinator>();
                    if (isCurrentPlaying) {
                      if (isPlaying) {
                        await coordinator.pause();
                      } else if (!isLoading && !isBuffering) {
                        await coordinator.play();
                      }
                    } else {
                      _playTopTracks(0);
                    }
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMobileAboutSection() {
    final colors = context.colors;
    final description = _artist?.description?.trim() ?? '';
    final displayDescription = description.isEmpty
        ? context.l10n.artistNoDescriptionYet
        : removeUselessSingleNewlines(description);
    final listeners = _artist?.monthlyListeners;
    final followers = _artist?.followers ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildParsedText(
            context,
            displayDescription,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 16,
              height: 1.38,
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 24,
            runSpacing: 14,
            children: [
              if (listeners != null && listeners > 0)
                _buildAboutStat('MONTHLY LISTENERS', _formatNumber(listeners)),
              _buildAboutStat('FOLLOWERS', _formatNumber(followers)),
              _buildAboutStat('ALBUMS', '${_artist?.albums.length ?? 0}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMobileAppleTopSongsGrid() {
    final tracks = _artist?.topSongs ?? [];
    if (tracks.isEmpty) {
      return const SizedBox.shrink();
    }

    final displayTracks = tracks.take(9).toList(growable: false);
    const rowsPerColumn = 3;
    final columns = <List<GenericSong>>[];
    for (var i = 0; i < displayTracks.length; i += rowsPerColumn) {
      columns.add(
        displayTracks.skip(i).take(rowsPerColumn).toList(growable: false),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            context.l10n.artistTopSongs,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: context.colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 196,
          child: PageView.builder(
            controller: _appleTopSongsPageController,
            itemCount: columns.length,
            padEnds: true,
            itemBuilder: (context, columnIndex) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  children: [
                    for (
                      var rowIndex = 0;
                      rowIndex < columns[columnIndex].length;
                      rowIndex++
                    )
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: rowIndex == columns[columnIndex].length - 1
                              ? 0
                              : 6,
                        ),
                        child: _buildMobileAppleTopSongRow(
                          track: columns[columnIndex][rowIndex],
                          index: (columnIndex * rowsPerColumn) + rowIndex,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMobileAppleTopSongRow({
    required GenericSong track,
    required int index,
  }) {
    return RepaintBoundary(
      child: TrackRow(
        track: track,
        index: null,
        viewContext: PlaybackContext(
          type: PlaybackContextType.artist,
          name: _artist?.name ?? '',
          id: _artist?.id ?? '',
          source: _effectiveSource,
        ),
        style: AppStyle.AppleMusic,
      height: 54,
      artworkSize: ArtworkSize.small,
      showAlbumName: false,
      showDuration: false,
      onTap: () => _playTopTracks(index),
      onPlayPause: () => _toggleTopTrackPlayback(index),
      onSecondaryTapDown: (details) => EntityContextMenus.showTrackMenu(
        context,
        track: track,
        globalPosition: details.globalPosition,
      ),
      onLongPress: () =>
          EntityContextMenus.showTrackMenu(context, track: track),
      onMoreTap: (buttonContext) =>
          EntityContextMenus.showTrackMenu(buttonContext, track: track),
      onArtistTap: (artist) => AppNavigation.instance.openArtist(
        context,
        artistId: artist.id,
        initialArtist: artist,
        fallbackName: artist.name,
      ),
      onArtistSecondaryTapDown: (artist, details) =>
          EntityContextMenus.showArtistMenu(
            context,
            artist: artist,
            globalPosition: details.globalPosition,
          ),
      ),
    );
  }

  Widget _buildMobileAppleAlbumsRow() {
    return buildDiscographySection(isDesktop: false, useGrid: false);
  }

  Widget _buildActionsRow({
    required bool useAppleIcons,
    Gradient? backgroundGradient,
    bool onDarkMedia = false,
    EdgeInsetsGeometry? padding,
  }) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;
    final disabledColor = onDarkMedia ? Colors.white38 : colors.textMuted;
    final inactiveColor = onDarkMedia ? Colors.white70 : colors.textSecondary;
    return Container(
      alignment: Alignment.bottomLeft,
      decoration: BoxDecoration(gradient: backgroundGradient),
      padding:
          padding ??
          (useAppleIcons ? EdgeInsets.zero : const EdgeInsets.all(24)),
      child: WispSingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Selector<
              global_audio_player.WispAudioHandler,
              (bool, bool, bool, bool)
            >(
              selector: (context, player) => (
                _isCurrentArtistPlaying(player),
                player.isPlaying,
                player.isLoading,
                player.isBuffering,
              ),
              builder: (context, state, child) {
                final isCurrentPlaying = state.$1;
                final isPlaying = state.$2;
                final isLoading = state.$3;
                final isBuffering = state.$4;

                return SizedBox(
                  width: 44,
                  height: 44,
                  child: GenericFilledButton(
                    onPressed: () async {
                      if (!_isLoading) {
                        final coordinator = context.read<PlaybackCoordinator>();
                        if (isCurrentPlaying) {
                          if (isPlaying) {
                            await coordinator.pause();
                          } else if (!isLoading && !isBuffering) {
                            await coordinator.play();
                          }
                        } else {
                          _playTopTracks(0);
                        }
                      }
                    },
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    padding: EdgeInsets.zero,
                    borderRadius: BorderRadius.circular(12),
                    child: Icon(
                      isCurrentPlaying && isPlaying
                          ? context.tokens.pauseIcon
                          : context.tokens.playIcon,
                      size: 24,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 12),
            Selector<global_audio_player.WispAudioHandler, (bool, bool)>(
              selector: (context, player) =>
                  (player.isDJMode, player.shuffleEnabled),
              builder: (context, state, child) {
                final isDJMode = state.$1;
                final shuffleEnabled = state.$2;

                return GenericIconButton(
                  onPressed: isDJMode
                      ? null
                      : () => context
                            .read<PlaybackCoordinator>()
                            .toggleShuffle(),
                  tooltip: isDJMode ? context.l10n.artistUnavailableInDj : null,
                  icon: Icon(
                    useAppleIcons ? CupertinoIcons.shuffle : Icons.shuffle,
                    color: isDJMode
                        ? disabledColor
                        : (shuffleEnabled
                              ? colorScheme.primary
                              : inactiveColor),
                  ),
                );
              },
            ),
            Selector<
              global_audio_player.WispAudioHandler,
              (bool, global_audio_player.RepeatMode)
            >(
              selector: (context, player) =>
                  (player.isDJMode, player.repeatMode),
              builder: (context, state, child) {
                final isDJMode = state.$1;
                final repeatMode = state.$2;

                return GenericIconButton(
                  onPressed: isDJMode
                      ? null
                      : () => context
                            .read<PlaybackCoordinator>()
                            .toggleRepeat(),
                  tooltip: isDJMode ? context.l10n.artistUnavailableInDj : null,
                  icon: Icon(
                    repeatMode == global_audio_player.RepeatMode.one
                        ? (useAppleIcons
                              ? CupertinoIcons.repeat_1
                              : Icons.repeat_one)
                        : (useAppleIcons
                              ? CupertinoIcons.repeat
                              : Icons.repeat),
                    color: isDJMode
                        ? disabledColor
                        : (repeatMode == global_audio_player.RepeatMode.off
                              ? inactiveColor
                              : colorScheme.primary),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
            Selector<LibraryState, bool>(
              selector: (context, library) =>
                  library.isArtistFollowed(widget.artistId),
              builder: (context, isFollowed, _) {
                return GenericOutlinedButton(
                  onPressed: () => _toggleFollowArtist(isFollowed),
                  foregroundColor: onDarkMedia
                      ? Colors.white
                      : colors.textPrimary,
                  side: BorderSide(
                    color: onDarkMedia ? Colors.white38 : colors.border,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                isFollowed ? context.l10n.showFollowing : context.l10n.showFollow,
              ),
                );
              },
            ),
            const SizedBox(width: 4),
            Builder(
              builder: (buttonContext) {
                return GenericIconButton(
                  onPressed: () => _showArtistOptions(buttonContext),
                  icon: Icon(
                    useAppleIcons ? CupertinoIcons.ellipsis : Icons.more_horiz,
                    color: inactiveColor,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showArtistOptions([BuildContext? anchorContext]) async {
    final libraryState = context.read<LibraryState>();
    final isFollowed = libraryState.isArtistFollowed(widget.artistId);

    Rect? anchorRect;
    if (anchorContext != null) {
      final overlay =
          Overlay.of(context, rootOverlay: true).context.findRenderObject()
              as RenderBox;
      final button = anchorContext.findRenderObject() as RenderBox?;
      if (button != null) {
        anchorRect = Rect.fromPoints(
          button.localToGlobal(Offset.zero, ancestor: overlay),
          button.localToGlobal(
            button.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        );
      }
    }

    await showAdaptiveContextMenu(
      context: context,
      anchorRect: anchorRect,
      actions: [
        ContextMenuAction(
          id: 'follow-toggle',
          label: isFollowed
              ? context.l10n.artistUnfollow
              : context.l10n.showFollow,
          icon: isFollowed ? Icons.person_remove : Icons.person_add,
          onSelected: (_) => _toggleFollowArtist(isFollowed),
        ),
        if (context.read<MetadataManager>().hasCapability(
          MetadataCapability.radio,
          source: _effectiveSource,
        ))
          ContextMenuAction(
            id: 'go-radio',
            label: context.l10n.menuGoToArtistRadio,
            icon: Icons.radio_rounded,
            dividerBefore: true,
            onSelected: (_) => EntityContextMenus.openEntityRadio(
              context,
              type: 'artist',
              id: widget.artistId,
              source: _effectiveSource,
            ),
          ),
        ContextMenuAction(
          id: 'block-artist-toggle',
          label: BlockedArtistsStore.instance.isArtistBlocked(widget.artistId)
              ? context.l10n.menuAllowArtist
              : context.l10n.menuDontPlayArtist,
          icon: BlockedArtistsStore.instance.isArtistBlocked(widget.artistId)
              ? Icons.check_circle_outline
              : Icons.do_not_disturb_on_outlined,
          dividerBefore: !context.read<MetadataManager>().hasCapability(
            MetadataCapability.radio,
            source: _effectiveSource,
          ),
          onSelected: (_) async {
            final wasBlocked =
                BlockedArtistsStore.instance.isArtistBlocked(widget.artistId);
            final name =
                _artist?.name ?? widget.initialArtist?.name ?? 'Artist';
            await BlockedArtistsStore.instance.toggleArtistBlocked(
              widget.artistId,
              name: name,
            );
            if (!mounted) return;
            context.showInfoAlert(
              wasBlocked
                  ? context.l10n.menuArtistAllowedAgain(name)
                  : context.l10n.menuWontPlayArtist(name),
            );
          },
        ),
        ContextMenuAction(
          id: 'download-metadata',
          label: context.l10n.artistDownloadMetadata,
          icon: Icons.download_outlined,
          dividerBefore: true,
          onSelected: (_) async {
            await _loadArtist();
            if (!mounted) return;
            context.showSuccessAlert(context.l10n.menuArtistMetadataRefreshed);
          },
        ),
        ContextMenuAction(
          id: 'share',
          label: context.l10n.artistShare,
          icon: Icons.share,
          onSelected: (_) async {
            final source = _effectiveSource;
            await EntityContextMenus.copyShareUrl(
              context,
              source: source,
              type: 'artist',
              id: widget.artistId,
            );
          },
        ),
        if (context.read<PreferencesProvider>().debugModeEnabled)
          ContextMenuAction(
            id: 'inspect-element',
            label: context.l10n.artistInspectElement,
            icon: Icons.code,
            onSelected: (_) {
              final artistData =
                  _artist?.toJson() ??
                  widget.initialArtist?.toJson() ??
                  {'id': widget.artistId};
              InspectDialog.show(
                context,
                data: artistData,
                title: context.l10n.artistInspectTitle,
              );
            },
          ),
      ],
    );
  }

  Future<void> _toggleFollowArtist(bool isFollowed) async {
    final artistId = widget.artistId;
    final artist = _artist;
    final fallback = widget.initialArtist;
    final source = _effectiveSource;
    final simpleArtist = artist != null
        ? GenericSimpleArtist(
            id: artist.id,
            source: artist.source,
            name: artist.name,
            thumbnailUrl: artist.thumbnailUrl,
          )
        : fallback != null
        ? GenericSimpleArtist(
            id: fallback.id,
            source: fallback.source,
            name: fallback.name,
            thumbnailUrl: fallback.thumbnailUrl,
          )
        : GenericSimpleArtist(
            id: artistId,
            source: source,
            name: '',
            thumbnailUrl: '',
          );

    final result = await context.read<LibraryWriteCoordinator>().execute(
      FollowArtistMutation(artist: simpleArtist, following: !isFollowed),
    );
    if (!mounted) return;
    if (result.success) {
      context.showSuccessAlert(
        isFollowed
            ? context.l10n.menuArtistUnfollowed
            : context.l10n.menuArtistFollowed,
      );
    } else if (result.blocked) {
      context.showWarningAlert(result.message);
    } else {
      context.showErrorAlert(result.message);
    }
  }

  Widget _buildTopTracksSection({
    String? title,
    bool spotifyStyle = false,
  }) {
    title ??= context.l10n.artistTopSongs;
    final tracks = _artist?.topSongs ?? [];
    final isDesktop = isDesktopPlatform;

    if (tracks.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 0 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: context.colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else
            WispListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                return TrackRow(
                  track: track,
                  index: null,
                  viewContext: PlaybackContext(
                    type: PlaybackContextType.artist,
                    name: _artist?.name ?? '',
                    id: _artist?.id ?? '',
                    source: _effectiveSource,
                  ),
                  style: spotifyStyle ? AppStyle.Spotify : null,
                  showAlbumName: false,
                  showDuration: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  trailing: isDesktop
                      ? LikeButton(
                          track: track,
                          iconSize: 16,
                          hoverOnlyWhenUnliked: true,
                          padding: const EdgeInsets.all(2),
                          constraints: const BoxConstraints(
                            minWidth: 24,
                            minHeight: 24,
                          ),
                        )
                      : null,
                  onTap: () => _playTopTracks(index),
                  onPlayPause: () => _toggleTopTrackPlayback(index),
                  onSecondaryTapDown: isDesktop
                      ? (details) => EntityContextMenus.showTrackMenu(
                          context,
                          track: track,
                          globalPosition: details.globalPosition,
                        )
                      : null,
                  onLongPress: isDesktop
                      ? null
                      : () => EntityContextMenus.showTrackMenu(
                          context,
                          track: track,
                        ),
                  onMoreTap: (buttonContext) =>
                      EntityContextMenus.showTrackMenu(
                        buttonContext,
                        track: track,
                      ),
                  onArtistTap: (artist) => AppNavigation.instance.openArtist(
                    context,
                    artistId: artist.id,
                    initialArtist: artist,
                    fallbackName: artist.name,
                  ),
                  onArtistSecondaryTapDown: isDesktop
                      ? (artist, details) => EntityContextMenus.showArtistMenu(
                          context,
                          artist: artist,
                          globalPosition: details.globalPosition,
                        )
                      : null,
                  onAlbumTap: track.album?.id.isNotEmpty == true
                      ? () => AppNavigation.instance.openSharedList(
                          context,
                          id: track.album!.id,
                          type: SharedListType.album,
                          initialTitle: track.album!.title,
                          initialThumbnailUrl: track.album!.thumbnailUrl,
                        )
                      : null,
                );
              },
            ),
        ],
      ),
    );
  }

  String _formatAlbumTypeLabel(String? albumType) {
    final l10n = context.l10n;
    switch (albumType?.trim().toLowerCase()) {
      case 'ep':
        return 'EP';
      case 'single':
        return l10n.commonSingle;
      case 'compilation':
        return l10n.commonCompilation;
      case 'album':
        return l10n.commonAlbum;
      default:
        return '';
    }
  }

  String _albumCardSubtitle(GenericSimpleAlbum album) {
    final year = album.releaseDate.year > 1900 ? '${album.releaseDate.year}' : '';
    final typeLabel = _formatAlbumTypeLabel(album.albumType);
    if (year.isNotEmpty && typeLabel.isNotEmpty) {
      return '$year • $typeLabel';
    }
    return year.isNotEmpty ? year : typeLabel;
  }

  String _discographyFilterLabel(ArtistDiscographyFilter filter) {
    final l10n = context.l10n;
    switch (filter) {
      case ArtistDiscographyFilter.all:
        return l10n.libraryAll;
      case ArtistDiscographyFilter.albums:
        return l10n.commonAlbums;
      case ArtistDiscographyFilter.singlesAndEps:
        return l10n.artistSinglesEps;
      case ArtistDiscographyFilter.compilations:
        return l10n.artistCompilations;
    }
  }

  List<GenericSimpleAlbum> _dedupeReleases(List<GenericSimpleAlbum> list) {
    final seen = <String>{};
    final out = <GenericSimpleAlbum>[];
    for (final item in list) {
      final key = '${item.source}:${item.id}';
      if (seen.add(key)) out.add(item);
    }
    return out;
  }

  Widget _buildDiscographySection({
    required bool isDesktop,
    bool useGrid = false,
  }) {
    final albums = _artist?.albums ?? const <GenericSimpleAlbum>[];
    final singles = _artist?.singles ?? const <GenericSimpleAlbum>[];
    final compilations = _artist?.compilations ?? const <GenericSimpleAlbum>[];

    final availableFilters = <ArtistDiscographyFilter>[];
    final populatedCategories =
        (albums.isNotEmpty ? 1 : 0) +
        (singles.isNotEmpty ? 1 : 0) +
        (compilations.isNotEmpty ? 1 : 0);
    if (populatedCategories == 0) {
      return const SizedBox.shrink();
    }
    if (populatedCategories > 1) {
      availableFilters.add(ArtistDiscographyFilter.all);
    }
    if (albums.isNotEmpty) {
      availableFilters.add(ArtistDiscographyFilter.albums);
    }
    if (singles.isNotEmpty) {
      availableFilters.add(ArtistDiscographyFilter.singlesAndEps);
    }
    if (compilations.isNotEmpty) {
      availableFilters.add(ArtistDiscographyFilter.compilations);
    }

    final effectiveFilter = availableFilters.contains(_discographyFilter)
        ? _discographyFilter
        : availableFilters.first;

    List<GenericSimpleAlbum> items;
    switch (effectiveFilter) {
      case ArtistDiscographyFilter.albums:
        items = List<GenericSimpleAlbum>.from(albums);
        break;
      case ArtistDiscographyFilter.singlesAndEps:
        items = List<GenericSimpleAlbum>.from(singles);
        break;
      case ArtistDiscographyFilter.compilations:
        items = List<GenericSimpleAlbum>.from(compilations);
        break;
      case ArtistDiscographyFilter.all:
        items = _dedupeReleases([...albums, ...singles, ...compilations]);
        break;
    }

    items.sort((a, b) => _discographyNewestFirst
        ? b.releaseDate.compareTo(a.releaseDate)
        : a.releaseDate.compareTo(b.releaseDate));

    final colors = context.colors;
    final hPad = (isDesktop || useGrid) ? 0.0 : 20.0;
    final titleText = populatedCategories == 1 && albums.isNotEmpty
        ? context.l10n.commonAlbums
        : populatedCategories == 1 && singles.isNotEmpty
        ? context.l10n.artistSinglesEps
        : populatedCategories == 1 && compilations.isNotEmpty
        ? context.l10n.artistCompilations
        : context.l10n.artistDiscography;

    final header = Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: isDesktop
                    ? _buildSectionTitle(titleText)
                    : Text(
                        titleText,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
              ),
              if (items.length > 1)
                GenericTextButton(
                  onPressed: () {
                    setState(
                      () => _discographyNewestFirst = !_discographyNewestFirst,
                    );
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _discographyNewestFirst
                            ? Icons.arrow_downward_rounded
                            : Icons.arrow_upward_rounded,
                        size: 14,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _discographyNewestFirst
                            ? context.l10n.artistSortNewest
                            : context.l10n.artistSortOldest,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (availableFilters.length > 1) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final filter in availableFilters)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(_discographyFilterLabel(filter)),
                        selected: filter == effectiveFilter,
                        onSelected: (_) {
                          if (_discographyFilter != filter) {
                            setState(() => _discographyFilter = filter);
                          }
                        },
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: filter == effectiveFilter
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: filter == effectiveFilter
                              ? Theme.of(context).colorScheme.onPrimary
                              : colors.textPrimary,
                        ),
                        selectedColor: Theme.of(context).colorScheme.primary,
                        backgroundColor: colors.surface,
                        side: BorderSide(color: colors.borderSubtle),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    if (useGrid) {
      final columns = isDesktop ? 6 : 2;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 14),
          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                const spacing = 16.0;
                final totalSpacing = (columns - 1) * spacing;
                final itemWidth =
                    (constraints.maxWidth - totalSpacing) / columns;
                final itemHeight = itemWidth + 56;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: spacing,
                    mainAxisSpacing: isDesktop ? 20 : 16,
                    childAspectRatio: itemWidth / itemHeight,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final album = items[index];
                    return AlbumCard.fromSimpleAlbum(
                      album: album,
                      subtitle: _albumCardSubtitle(album),
                    );
                  },
                );
              },
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        const SizedBox(height: 12),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: CardRail<GenericSimpleAlbum>(
            title: titleText,
            showTitle: false,
            items: items,
            itemWidth: isDesktop ? 180 : 150,
            itemSpacing: isDesktop ? 16 : 12,
            itemBuilder: (context, album) {
              return AlbumCard.fromSimpleAlbum(
                album: album,
                subtitle: _albumCardSubtitle(album),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFeaturingSection({required bool isDesktop}) {
    final featuring = _artist?.featuring ?? const <GenericSimplePlaylist>[];
    if (featuring.isEmpty) {
      return const SizedBox.shrink();
    }
    final artistName =
        _artist?.name ?? widget.initialArtist?.name ?? context.l10n.commonArtist;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 0 : 20),
      child: CardRail<GenericSimplePlaylist>(
        title: context.l10n.artistFeaturing(artistName),
        items: featuring,
        itemWidth: isDesktop ? 180 : 150,
        itemSpacing: isDesktop ? 16 : 12,
        itemBuilder: (context, playlist) {
          return PlaylistCard.fromSimplePlaylist(playlist: playlist);
        },
      ),
    );
  }

  Widget _buildAppearsOnSection({required bool isDesktop}) {
    final appearsOn = _artist?.appearsOn ?? const <GenericSimpleAlbum>[];
    if (appearsOn.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isDesktop ? 0 : 20),
      child: CardRail<GenericSimpleAlbum>(
        title: context.l10n.artistAppearsOn,
        items: appearsOn,
        itemWidth: isDesktop ? 180 : 150,
        itemSpacing: isDesktop ? 16 : 12,
        itemBuilder: (context, album) {
          return AlbumCard.fromSimpleAlbum(
            album: album,
            subtitle: _albumCardSubtitle(album),
          );
        },
      ),
    );
  }

  Widget _buildGalleryStrip({bool isMobile = false}) {
    final gallery = _artist?.galleryImages ?? const <String>[];
    if (gallery.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ArtistGalleryCarousel(
        images: gallery,
        isMobile: isMobile,
      ),
    );
  }

  Widget _buildAboutSection({bool isMobile = false}) {
    final colors = context.colors;
    final description = _artist?.description?.trim() ?? '';

    final displayDescription = description.isEmpty
        ? context.l10n.artistNoDescriptionYet
        : removeUselessSingleNewlines(description);

    final artistName =
        _artist?.name ?? widget.initialArtist?.name ?? context.l10n.commonArtist;
    final listeners = _artist?.monthlyListeners;
    final followers = _artist?.followers ?? 0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'About $artistName',
            style: TextStyle(
              fontSize: 31,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          if (isMobile)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildGalleryStrip(isMobile: true),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    if (listeners != null && listeners > 0)
                      _buildAboutStat(
                        'MONTHLY LISTENERS',
                        _formatNumber(listeners),
                      ),
                    _buildAboutStat('FOLLOWERS', _formatNumber(followers)),
                    _buildAboutStat('ALBUMS', '${_artist?.albums.length ?? 0}'),
                  ],
                ),
                buildParsedText(
                  context,
                  displayDescription,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 15,
                    height: 1.45,
                  ),
                  softWrap: true,
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: buildParsedText(
                    context,
                    displayDescription,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 15,
                      height: 1.45,
                    ),
                    softWrap: true,
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildGalleryStrip(isMobile: false),
                      if (listeners != null && listeners > 0)
                        _buildAboutStat(
                          'MONTHLY LISTENERS',
                          _formatNumber(listeners),
                        ),
                      _buildAboutStat('FOLLOWERS', _formatNumber(followers)),
                      _buildAboutStat(
                        'ALBUMS',
                        '${_artist?.albums.length ?? 0}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildAboutStat(String label, String value) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 11,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class ArtistGalleryCarousel extends StatefulWidget {
  final List<String> images;
  final bool isMobile;

  const ArtistGalleryCarousel({
    super.key,
    required this.images,
    required this.isMobile,
  });

  @override
  State<ArtistGalleryCarousel> createState() => _ArtistGalleryCarouselState();
}

class _ArtistGalleryCarouselState extends State<ArtistGalleryCarousel> {
  late final PageController _pageController;
  final Map<String, ImageProvider> _providers = {};
  final Map<String, double> _aspectRatios = {};
  final Map<String, (ImageStream, ImageStreamListener)> _activeStreams = {};
  int _currentPage = 0;
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _resolveAroundCurrentPage();
  }

  @override
  void didUpdateWidget(covariant ArtistGalleryCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameImages(oldWidget.images, widget.images)) {
      _clearActiveStreams();
      _providers.removeWhere((url, _) => !widget.images.contains(url));
      _aspectRatios.removeWhere((url, _) => !widget.images.contains(url));
      _currentPage = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
      _resolveAroundCurrentPage();
    }
  }

  ImageProvider? _providerFor(String url) {
    if (url.isEmpty) return null;
    final cached = _providers[url];
    if (cached != null) return cached;
    final provider = ArtworkSource.fromUrl(url).toImageProvider();
    if (provider != null) {
      _providers[url] = provider;
    }
    return provider;
  }

  void _clearActiveStreams() {
    for (final entry in _activeStreams.values) {
      entry.$1.removeListener(entry.$2);
    }
    _activeStreams.clear();
  }

  void _resolveAroundCurrentPage() {
    final images = widget.images;
    if (images.isEmpty) return;
    final len = images.length;
    final current = _currentPage.clamp(0, len - 1);
    _resolveImageAspectRatio(images[current]);
    if (len > 1) {
      _resolveImageAspectRatio(images[(current + 1) % len]);
      _resolveImageAspectRatio(images[(current - 1 + len) % len]);
    }
  }

  void _resolveImageAspectRatio(String url) {
    if (url.isEmpty ||
        _aspectRatios.containsKey(url) ||
        _activeStreams.containsKey(url)) {
      return;
    }
    final provider = _providerFor(url);
    if (provider == null) return;
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        final w = info.image.width;
        final h = info.image.height;
        final removed = _activeStreams.remove(url);
        removed?.$1.removeListener(removed.$2);
        if (w > 0 && h > 0) {
          final ratio = (w / h).clamp(0.4, 3.0);
          _aspectRatios[url] = ratio;
          if (!synchronousCall && mounted) {
            setState(() {});
          }
        }
      },
      onError: (Object _, StackTrace? _) {
        final removed = _activeStreams.remove(url);
        removed?.$1.removeListener(removed.$2);
      },
    );
    _activeStreams[url] = (stream, listener);
    stream.addListener(listener);
  }

  bool _sameImages(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _clearActiveStreams();
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    if (!_pageController.hasClients || widget.images.isEmpty) return;
    final wrapped = (index % widget.images.length + widget.images.length) %
        widget.images.length;
    _pageController.animateToPage(
      wrapped,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    if (images.isEmpty) return const SizedBox.shrink();

    final hasMultiple = images.length > 1;
    final showControls = hasMultiple && (widget.isMobile || _hovering);
    final activeUrl = images[_currentPage.clamp(0, images.length - 1)];
    final targetRatio = _aspectRatios[activeUrl] ?? (4 / 3);

    return MouseRegion(
      onEnter: (_) {
        if (!widget.isMobile && !_hovering) setState(() => _hovering = true);
      },
      onExit: (_) {
        if (!widget.isMobile && _hovering) setState(() => _hovering = false);
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width =
                constraints.maxWidth.isFinite && constraints.maxWidth > 0
                ? constraints.maxWidth
                : 320.0;
            final height = width / targetRatio;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: width,
              height: height,
              color: context.colors.artworkPlaceholder,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: const {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                      },
                    ),
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: images.length,
                      onPageChanged: (index) {
                        _currentPage = index;
                        _resolveAroundCurrentPage();
                        if (mounted) {
                          setState(() {});
                        }
                      },
                      itemBuilder: (context, index) {
                        final provider = _providerFor(images[index]);
                        if (provider == null) {
                          return ColoredBox(
                            color: context.colors.artworkPlaceholder,
                            child: Center(
                              child: Icon(
                                Icons.person_outline_rounded,
                                color: context.colors.textMuted,
                                size: 36,
                              ),
                            ),
                          );
                        }
                        return Image(
                          image: provider,
                          fit: BoxFit.contain,
                          width: double.infinity,
                          height: double.infinity,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (context, _, _) => ColoredBox(
                            color: context.colors.artworkPlaceholder,
                            child: Center(
                              child: Icon(
                                Icons.person_outline_rounded,
                                color: context.colors.textMuted,
                                size: 36,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              if (hasMultiple) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 44,
                  child: const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black54],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_currentPage + 1} / ${images.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: showControls ? 1.0 : 0.0,
                      child: IgnorePointer(
                        ignoring: !showControls,
                        child: _CarouselArrowButton(
                          icon: Icons.chevron_left_rounded,
                          tooltip: context.l10n.artistPrevImage,
                          onPressed: () => _goToPage(_currentPage - 1),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: showControls ? 1.0 : 0.0,
                      child: IgnorePointer(
                        ignoring: !showControls,
                        child: _CarouselArrowButton(
                          icon: Icons.chevron_right_rounded,
                          tooltip: context.l10n.artistNextImage,
                          onPressed: () => _goToPage(_currentPage + 1),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 10,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < images.length; i++)
                        GestureDetector(
                          onTap: () => _goToPage(i),
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 4,
                            ),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: i == _currentPage ? 16 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: i == _currentPage
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.48),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
            );
          },
        ),
      ),
    );
  }
}

class _CarouselArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _CarouselArrowButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.5),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, color: Colors.white, size: 20),
          ),
        ),
      ),
    );
  }
}

class StickyActionBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;

  StickyActionBarDelegate({required this.child});

  @override
  double get minExtent => 72.0;

  @override
  double get maxExtent => 72.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return child;
  }

  @override
  bool shouldRebuild(StickyActionBarDelegate oldDelegate) {
    return child != oldDelegate.child;
  }
}

class ArtistView extends StatelessWidget {
  final String id;
  final String? source;

  const ArtistView({super.key, required this.id, this.source});

  @override
  Widget build(BuildContext context) {
    return ArtistDetailView(artistId: id, source: source);
  }
}

// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/habits/models/habits_analytics.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/views/list/view.dart'
    show SharedListType;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

class HabitsTopListsSection extends StatelessWidget {
  final HabitsAnalytics analytics;

  const HabitsTopListsSection({super.key, required this.analytics});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;

        final l10n = context.l10n;
        final topArtistsCard = _SectionCard(
          title: l10n.habitsTopArtists,
          emptyText: l10n.habitsNoArtistsYet,
          child: analytics.topArtists.isEmpty
              ? null
              : Column(
                  children: [
                    for (var i = 0; i < analytics.topArtists.length; i++)
                      _RankedArtistRow(
                        rank: i + 1,
                        artist: analytics.topArtists[i],
                      ),
                  ],
                ),
        );

        final topTracksCard = _SectionCard(
          title: l10n.habitsTopTracks,
          emptyText: l10n.habitsNoTracksYet,
          child: analytics.topTracks.isEmpty
              ? null
              : Column(
                  children: [
                    for (var i = 0; i < analytics.topTracks.length; i++)
                      _RankedTrackRow(
                        rank: i + 1,
                        track: analytics.topTracks[i],
                      ),
                  ],
                ),
        );

        final topAlbumsCard = _SectionCard(
          title: l10n.habitsTopAlbums,
          emptyText: l10n.habitsNoAlbumsYet,
          child: analytics.topAlbums.isEmpty
              ? null
              : Column(
                  children: [
                    for (var i = 0; i < analytics.topAlbums.length; i++)
                      _RankedAlbumRow(
                        rank: i + 1,
                        album: analytics.topAlbums[i],
                      ),
                  ],
                ),
        );

        final topGenresCard = _SectionCard(
          title: l10n.habitsTopGenres,
          emptyText: l10n.habitsNoGenresYet,
          child: analytics.topGenres.isEmpty
              ? null
              : Column(
                  children: [
                    for (final genre in analytics.topGenres)
                      _GenreBarRow(genre: genre),
                  ],
                ),
        );

        if (wide) {
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: topArtistsCard),
                  const SizedBox(width: 14),
                  Expanded(child: topTracksCard),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: topAlbumsCard),
                  const SizedBox(width: 14),
                  Expanded(child: topGenresCard),
                ],
              ),
            ],
          );
        }

        return Column(
          children: [
            topArtistsCard,
            const SizedBox(height: 14),
            topTracksCard,
            const SizedBox(height: 14),
            topAlbumsCard,
            const SizedBox(height: 14),
            topGenresCard,
          ],
        );
      },
    );
  }
}

class HabitsRecentHistoryCard extends StatelessWidget {
  final List<TrackListeningRecord> recentPlays;

  const HabitsRecentHistoryCard({super.key, required this.recentPlays});

  String _formatRelative(DateTime dt, AppLocalizations l10n, String? localeTag) {
    final local = dt.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inDays < 7) {
      return formatLocalizedRelativeTime(local, l10n);
    }
    return formatLocalizedShortDate(local.toIso8601String(), localeTag: localeTag);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return _SectionCard(
      title: context.l10n.habitsRecentHistory,
      emptyText: context.l10n.habitsNoRecentPlays,
      child: recentPlays.isEmpty
          ? null
          : Column(
              children: [
                for (final rec in recentPlays)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      final song = HabitsAnalytics.songFromRecord(rec);
                      unawaited(
                        context.read<PlaybackCoordinator>().setQueue(
                          [song],
                          startIndex: 0,
                          play: true,
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          ArtworkThumbnail(
                            source: ArtworkSource.fromUrl(rec.thumbnailUrl),
                            size: ArtworkSize.small,
                            sizeOverride: 40,
                            borderRadius: context.tokens.artworkRadius,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rec.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  rec.artistNames.isNotEmpty
                                      ? rec.artistNames.join(', ')
                                      : context.l10n.commonUnknownArtist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _formatRelative(
                              rec.completedAt,
                              context.l10n,
                              Localizations.maybeLocaleOf(context)?.toLanguageTag(),
                            ),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textMuted,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final String emptyText;
  final Widget? child;

  const _SectionCard({
    required this.title,
    required this.emptyText,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.tokens;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: tokens.cardRadius,
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          child ??
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    emptyText,
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _RankedArtistRow extends StatelessWidget {
  final int rank;
  final HabitsRankedArtist artist;

  const _RankedArtistRow({required this.rank, required this.artist});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canOpen = artist.id.isNotEmpty;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: canOpen
          ? () => AppNavigation.instance.openArtist(
              context,
              artistId: artist.id,
              fallbackName: artist.name,
              source: artist.source.isNotEmpty ? artist.source : null,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Row(
          children: [
            _RankNumber(rank: rank),
            RankedArtistAvatar(artist: artist),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (artist.totalDurationSecs > 0)
                    Text(
                      formatListeningDuration(artist.totalDurationSecs),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              '${artist.playCount}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RankedArtistAvatar extends StatefulWidget {
  final HabitsRankedArtist artist;

  const RankedArtistAvatar({super.key, required this.artist});

  static final Map<String, String> _resolvedThumbnails = {};
  static final Map<String, Future<String?>> _inFlightFetches = {};
  static final Set<String> _attemptedFetches = {};

  @visibleForTesting
  static void clearResolvedCacheForTesting() {
    _resolvedThumbnails.clear();
    _inFlightFetches.clear();
    _attemptedFetches.clear();
  }

  static String _cleanArtistId(String id) {
    final trimmed = id.trim();
    return trimmed.contains(':') ? trimmed.split(':').last : trimmed;
  }

  static String _cacheKeyFor(HabitsRankedArtist artist) {
    final cleanId = _cleanArtistId(artist.id);
    if (cleanId.isNotEmpty) {
      return '${artist.source.trim().toLowerCase()}|$cleanId';
    }
    return 'name|${artist.name.trim().toLowerCase()}';
  }

  @override
  State<RankedArtistAvatar> createState() => _RankedArtistAvatarState();
}

class _RankedArtistAvatarState extends State<RankedArtistAvatar> {
  String _currentKey = '';
  String? _resolvedUrl;

  @override
  void initState() {
    super.initState();
    _syncAndResolve();
  }

  @override
  void didUpdateWidget(covariant RankedArtistAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKey = RankedArtistAvatar._cacheKeyFor(widget.artist);
    if (nextKey != _currentKey) {
      _syncAndResolve();
    }
  }

  T? _maybeRead<T>() {
    try {
      return Provider.of<T>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  String? _lookupFollowedArtistThumbnail(
    LibraryState? library,
    HabitsRankedArtist artist,
  ) {
    if (library == null || library.artists.isEmpty) return null;
    final cleanId = RankedArtistAvatar._cleanArtistId(artist.id);
    final lowerName = artist.name.trim().toLowerCase();

    for (final followed in library.artists) {
      final matched = cleanId.isNotEmpty
          ? RankedArtistAvatar._cleanArtistId(followed.id) == cleanId
          : followed.name.trim().toLowerCase() == lowerName;
      if (!matched) continue;
      final thumb = followed.thumbnailUrl.trim();
      if (thumb.isNotEmpty) return thumb;
    }
    return null;
  }

  void _syncAndResolve() {
    final artist = widget.artist;
    final key = RankedArtistAvatar._cacheKeyFor(artist);
    _currentKey = key;

    // 1. Session memory cache (synchronous).
    final memHit = RankedArtistAvatar._resolvedThumbnails[key];
    if (memHit != null && memHit.isNotEmpty) {
      _resolvedUrl = memHit;
      return;
    }

    // 2. Followed artists in LibraryState (synchronous).
    final library = _maybeRead<LibraryState>();
    final followedThumb = _lookupFollowedArtistThumbnail(library, artist);
    if (followedThumb != null) {
      RankedArtistAvatar._resolvedThumbnails[key] = followedThumb;
      _resolvedUrl = followedThumb;
      return;
    }

    _resolvedUrl = null;

    final metadata = _maybeRead<MetadataManager>();
    if (metadata == null || artist.id.trim().isEmpty) return;

    // 3. Disk/L1 cache + 4. lazy background fetch on miss.
    unawaited(_resolveAsync(key, artist, metadata));
  }

  Future<void> _resolveAsync(
    String key,
    HabitsRankedArtist artist,
    MetadataManager metadata,
  ) async {
    final source = artist.source.trim().isNotEmpty ? artist.source : null;

    try {
      final cachedThumb = await metadata.getCachedArtistThumbnail(
        artist.id,
        source: source,
      );
      if (cachedThumb != null && cachedThumb.isNotEmpty) {
        RankedArtistAvatar._resolvedThumbnails[key] = cachedThumb;
        if (mounted && _currentKey == key && _resolvedUrl != cachedThumb) {
          setState(() => _resolvedUrl = cachedThumb);
        }
        return;
      }
    } catch (_) {}

    if (!ConnectivityService.instance.isOnline ||
        !metadata.hasEnabledCartridges) {
      return;
    }

    Future<String?>? fetchFuture = RankedArtistAvatar._inFlightFetches[key];
    if (fetchFuture == null) {
      if (RankedArtistAvatar._attemptedFetches.contains(key)) return;
      RankedArtistAvatar._attemptedFetches.add(key);
      fetchFuture = _fetchArtistThumbnail(metadata, artist, source);
      RankedArtistAvatar._inFlightFetches[key] = fetchFuture;
      unawaited(
        fetchFuture.whenComplete(() {
          RankedArtistAvatar._inFlightFetches.remove(key);
        }),
      );
    }

    final fetchedThumb = await fetchFuture;
    if (fetchedThumb == null || fetchedThumb.isEmpty) return;
    RankedArtistAvatar._resolvedThumbnails[key] = fetchedThumb;
    if (mounted && _currentKey == key && _resolvedUrl != fetchedThumb) {
      setState(() => _resolvedUrl = fetchedThumb);
    }
  }

  Future<String?> _fetchArtistThumbnail(
    MetadataManager metadata,
    HabitsRankedArtist artist,
    String? source,
  ) async {
    try {
      final result = await metadata.getNpvArtistInfo(
        artist.id,
        artist.sampleTrackId ?? '',
        source: source,
        policy: MetadataFetchPolicy.cacheFirst,
      );
      if (result is GenericArtist) {
        final thumb = result.thumbnailUrl.trim();
        if (thumb.isNotEmpty) return thumb;
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveUrl = (_resolvedUrl != null && _resolvedUrl!.isNotEmpty)
        ? _resolvedUrl
        : widget.artist.thumbnailUrl;
    return ArtworkThumbnail(
      source: ArtworkSource.fromUrl(effectiveUrl),
      size: ArtworkSize.small,
      sizeOverride: 38,
      borderRadius: BorderRadius.circular(999),
      fallbackIcon: Icons.person_rounded,
    );
  }
}

class _RankedTrackRow extends StatelessWidget {
  final int rank;
  final HabitsRankedTrack track;

  const _RankedTrackRow({required this.rank, required this.track});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final song = track.song;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => unawaited(
        context.read<PlaybackCoordinator>().setQueue(
          [song],
          startIndex: 0,
          play: true,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Row(
          children: [
            _RankNumber(rank: rank),
            ArtworkThumbnail(
              source: ArtworkSource.fromUrl(song.thumbnailUrl),
              size: ArtworkSize.small,
              sizeOverride: 38,
              borderRadius: context.tokens.artworkRadius,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    song.artists.map((a) => a.name).join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${track.playCount}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankedAlbumRow extends StatelessWidget {
  final int rank;
  final HabitsRankedAlbum album;

  const _RankedAlbumRow({required this.rank, required this.album});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canOpen = album.id.isNotEmpty;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: canOpen
          ? () => AppNavigation.instance.openSharedList(
              context,
              id: album.id,
              type: SharedListType.album,
              initialTitle: album.name,
              initialThumbnailUrl: album.thumbnailUrl,
              source: album.source.isNotEmpty ? album.source : null,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Row(
          children: [
            _RankNumber(rank: rank),
            ArtworkThumbnail(
              source: ArtworkSource.fromUrl(album.thumbnailUrl),
              size: ArtworkSize.small,
              sizeOverride: 38,
              borderRadius: context.tokens.artworkRadius,
              fallbackIcon: Icons.album_rounded,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    album.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${album.playCount}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GenreBarRow extends StatelessWidget {
  final HabitsRankedGenre genre;

  const _GenreBarRow({required this.genre});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  genre.genre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Text(
                '${genre.count}',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: genre.fraction.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: colors.inputFill.withValues(alpha: 0.7),
              valueColor: AlwaysStoppedAnimation<Color>(primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _RankNumber extends StatelessWidget {
  final int rank;

  const _RankNumber({required this.rank});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      child: Text(
        '$rank',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: context.colors.textMuted,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

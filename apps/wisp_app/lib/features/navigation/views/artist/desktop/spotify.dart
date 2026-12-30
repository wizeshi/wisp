// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../view.dart';

extension DesktopSpotifyArtistStyle on ArtistDetailViewState {
  Widget buildDesktopArtistContentSpotify({
    required String imageUrl,
    required String name,
    required int followers,
    required String description,
    required Color headerColor,
    required Color actionsRowColor,
  }) {
    final colors = context.colors;
    final contentSurfaceColor = colors.canvas;
    final headerInk = colors.onColor(headerColor);
    final headerSubtleInk = headerInk.withValues(alpha: 0.82);
    final monthlyListeners = artist?.monthlyListeners;

    final headerImageUrl = artist?.headerImageUrl?.trim() ?? '';
    final hasBanner = headerImageUrl.isNotEmpty;
    final hasDiscography =
        (artist?.albums ?? []).isNotEmpty ||
        (artist?.singles ?? []).isNotEmpty ||
        (artist?.compilations ?? []).isNotEmpty;
    final hasFeaturing = (artist?.featuring ?? []).isNotEmpty;
    final hasAppearsOn = (artist?.appearsOn ?? []).isNotEmpty;
    final subtitleText = monthlyListeners != null && monthlyListeners > 0
        ? '${formatNumber(monthlyListeners)} monthly listeners'
        : '${formatNumber(followers)} followers';

    return Stack(
      children: [
        Positioned.fill(child: Container(color: contentSurfaceColor)),
        SafeArea(
          bottom: false,
          child: WispListView(
            key: PageStorageKey('artist_desktop_spotify_${widget.artistId}'),
            controller: scrollController,
            padding: EdgeInsets.zero,
            children: [
              if (hasBanner)
                SizedBox(
                  height: 300,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ArtworkThumbnail(
                        source: ArtworkSource.fromUrl(headerImageUrl),
                        size: ArtworkSize.full,
                        width: double.infinity,
                        height: 300,
                        borderRadius: BorderRadius.zero,
                        errorWidget: Container(color: headerColor),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              CupertinoColors.black.withValues(alpha: 0.12),
                              CupertinoColors.black.withValues(alpha: 0.55),
                              CupertinoColors.black.withValues(alpha: 0.85),
                            ],
                            stops: const [0, 0.6, 1],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                color: CupertinoColors.white,
                                fontSize: 64,
                                height: 0.95,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              subtitleText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: CupertinoColors.white.withValues(
                                  alpha: 0.86,
                                ),
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(color: headerColor),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        ArtworkThumbnail(
                          source: ArtworkSource.fromUrl(imageUrl),
                          size: ArtworkSize.large,
                          sizeOverride: 180,
                          shape: ArtworkShape.circle,
                          fallbackIcon: CupertinoIcons.person_fill,
                          semanticLabel: context.l10n.artistPhotoLabel(name),
                        ),
                        const SizedBox(width: 28),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                  color: headerInk,
                                  fontSize: 58,
                                  height: 0.95,
                                  fontWeight: FontWeight.w800,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                subtitleText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: headerSubtleInk,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              buildActionsRow(
                useAppleIcons: false,
                backgroundGradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 1],
                  colors: [actionsRowColor, contentSurfaceColor],
                ),
              ),
              Container(
                width: double.infinity,
                color: contentSurfaceColor,
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    buildTopTracksSection(
                      title: context.l10n.artistPopular,
                      spotifyStyle: true,
                    ),
                    const SizedBox(height: 28),
                    if (hasDiscography) ...[
                      buildDiscographySection(isDesktop: true, useGrid: false),
                      const SizedBox(height: 28),
                    ],
                    if (hasFeaturing) ...[
                      buildFeaturingSection(isDesktop: true),
                      const SizedBox(height: 28),
                    ],
                    if (hasAppearsOn) ...[
                      buildAppearsOnSection(isDesktop: true),
                      const SizedBox(height: 28),
                    ],
                    buildAboutSection(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// Copyright © 2026 wizeshi

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/widgets/full_player/components/cover_gradient_container.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp_assets/wisp_assets.dart';

enum LyricsShareBackgroundStyle {
  blurredCover('Blurred Cover'),
  paletteGradient('Palette Gradient');

  final String label;
  const LyricsShareBackgroundStyle(this.label);
}

enum LyricsShareAspect {
  auto('Auto'),
  square('1:1'),
  story('9:16');

  final String label;
  const LyricsShareAspect(this.label);
}

/// WYSIWYG export card rendered inside a [RepaintBoundary] so the captured PNG
/// matches the live preview identically.
class LyricsShareCard extends StatelessWidget {
  final GenericSong track;
  final List<LyricsLine> selectedLines;
  final String? attribution;
  final LyricsShareBackgroundStyle backgroundStyle;
  final LyricsShareAspect aspect;
  final bool includeBackgroundVocals;

  const LyricsShareCard({
    super.key,
    required this.track,
    required this.selectedLines,
    this.attribution,
    this.backgroundStyle = LyricsShareBackgroundStyle.blurredCover,
    this.aspect = LyricsShareAspect.auto,
    this.includeBackgroundVocals = true,
  });

  double _cardWidth() => 360.0;

  double? _fixedHeight() => switch (aspect) {
    LyricsShareAspect.auto => null,
    LyricsShareAspect.square => 360.0,
    LyricsShareAspect.story => 640.0,
  };

  Color _resolveDominantColor(BuildContext context) {
    final paletteProvider = context.read<CoverArtPaletteProvider>();
    final cached = paletteProvider.cachedPaletteForImageUrl(
      track.thumbnailUrl,
      brightness: Brightness.dark,
    );
    if (cached != null) return cached.primary;
    return paletteProvider.primaryColorForBrightness(Brightness.dark) ??
        Theme.of(context).colorScheme.primary;
  }

  Color _resolveSecondaryColor(BuildContext context, Color fallback) {
    final paletteProvider = context.read<CoverArtPaletteProvider>();
    final cached = paletteProvider.cachedPaletteForImageUrl(
      track.thumbnailUrl,
      brightness: Brightness.dark,
    );
    if (cached != null) return cached.secondary;
    return Color.lerp(fallback, Colors.black, 0.45) ?? fallback;
  }

  @override
  Widget build(BuildContext context) {
    final width = _cardWidth();
    final height = _fixedHeight();
    final dominant = _resolveDominantColor(context);
    final secondary = _resolveSecondaryColor(context, dominant);
    final tintedTop = tintedDominantColor(dominant, blend: 0.35);
    final tintedBottom = tintedDominantColor(secondary, blend: 0.72);
    final hasArtwork = track.thumbnailUrl.trim().isNotEmpty;
    final artistsLabel = track.artists.isNotEmpty
        ? track.artists.map((a) => a.name).join(', ')
        : context.l10n.commonUnknownArtist;

    final fontSize = selectedLines.length <= 2
        ? 23.0
        : selectedLines.length <= 4
        ? 20.0
        : 17.0;

    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: tintedBottom,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        fit: height != null ? StackFit.expand : StackFit.passthrough,
        children: [
          // Background layer — avoids BackdropFilter so Impeller/toImage
          // captures cleanly without artifacts.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [tintedTop, tintedBottom],
                ),
              ),
            ),
          ),
          if (backgroundStyle == LyricsShareBackgroundStyle.blurredCover &&
              hasArtwork)
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Transform.scale(
                  scale: 1.25,
                  child: Image(
                    image: ArtworkSource.fromUrl(track.thumbnailUrl)
                        .toImageProvider()!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(
                      alpha: backgroundStyle ==
                              LyricsShareBackgroundStyle.blurredCover
                          ? 0.34
                          : 0.14,
                    ),
                    Colors.black.withValues(
                      alpha: backgroundStyle ==
                              LyricsShareBackgroundStyle.blurredCover
                          ? 0.56
                          : 0.38,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            child: Column(
              mainAxisSize: height != null ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Track info + cover at top
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: ArtworkThumbnail(
                          source: ArtworkSource.fromUrl(track.thumbnailUrl),
                          size: ArtworkSize.medium,
                          sizeOverride: 48,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            artistsLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (height != null)
                  const Spacer()
                else
                  const SizedBox(height: 24),
                // Selected lyric lines
                for (var i = 0; i < selectedLines.length; i++) ...[
                  _ShareLyricLine(
                    line: selectedLines[i],
                    fontSize: fontSize,
                    includeBackgroundVocals: includeBackgroundVocals,
                  ),
                  if (i < selectedLines.length - 1) const SizedBox(height: 10),
                ],
                if (height != null)
                  const Spacer()
                else
                  const SizedBox(height: 26),
                // Subtle wisp branding + attribution footer
                Row(
                  children: [
                    Image.asset(
                      WispIcons.logo,
                      width: 16,
                      height: 16,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'wisp',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    if (attribution != null && attribution!.trim().isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _stripMarkdownLinks(attribution!.trim()),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.55),
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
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

  static String _stripMarkdownLinks(String input) {
    return input.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]+\)'),
      (m) => m.group(1) ?? '',
    );
  }
}

class _ShareLyricLine extends StatelessWidget {
  final LyricsLine line;
  final double fontSize;
  final bool includeBackgroundVocals;

  const _ShareLyricLine({
    required this.line,
    required this.fontSize,
    required this.includeBackgroundVocals,
  });

  @override
  Widget build(BuildContext context) {
    final isRight = line.isRightSpeaker;
    final defaultStyle = DefaultTextStyle.of(context).style;
    final mainStyle = defaultStyle.merge(
      TextStyle(
        color: Colors.white,
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        height: 1.18,
        letterSpacing: -0.6,
      ),
    );
    final bgStyle = defaultStyle.merge(
      TextStyle(
        color: Colors.white.withValues(alpha: 0.72),
        fontSize: (fontSize * 0.74).clamp(12.0, 18.0),
        fontWeight: FontWeight.w600,
        height: 1.18,
        letterSpacing: -0.4,
      ),
    );

    return Column(
      crossAxisAlignment: isRight
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          line.content,
          textAlign: isRight ? TextAlign.right : TextAlign.left,
          style: mainStyle,
        ),
        if (includeBackgroundVocals && line.hasBackground) ...[
          const SizedBox(height: 2),
          for (final bg in line.background)
            Text(
              bg.content.trim().startsWith('(')
                  ? bg.content.trim()
                  : '(${bg.content.trim()})',
              textAlign: isRight ? TextAlign.right : TextAlign.left,
              style: bgStyle,
            ),
        ],
      ],
    );
  }
}

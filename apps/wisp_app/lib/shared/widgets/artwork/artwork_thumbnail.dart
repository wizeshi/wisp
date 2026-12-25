// Copyright © 2026 wizeshi

import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

/// Matches Windows drive-letter paths (e.g. `C:\...` or `D:/...`) and UNC paths (`\\server\share`).
final RegExp _windowsPathRegex = RegExp(r'^[a-zA-Z]:[\\/]|^\\\\');

/// Where an artwork image should be loaded from.
///
/// Centralizes the network-vs-local-file-vs-nothing branching that used to
/// be re-implemented at every call site (see `_isLocalImagePath` /
/// `Image.file` ternaries scattered across the views). Build one of these
/// with [ArtworkSource.fromUrl] in almost all cases — it auto-detects local
/// paths including Unix paths (`/..`), `file://` URIs, and Windows drive/UNC
/// paths (`C:\...`, `D:/...`, `\\...`).
sealed class ArtworkSource {
  const ArtworkSource();

  /// Picks [ArtworkSource.network] or [ArtworkSource.file] based on
  /// [urlOrPath], and falls back to [ArtworkSource.none] for an empty
  /// string.
  factory ArtworkSource.fromUrl(String? urlOrPath) {
    if (urlOrPath == null || urlOrPath.isEmpty) {
      return const ArtworkSource.none();
    }
    if (urlOrPath.startsWith('file://')) {
      final parsed = Uri.tryParse(urlOrPath);
      if (parsed != null && parsed.scheme == 'file') {
        try {
          return ArtworkSource.file(File(parsed.toFilePath()));
        } catch (_) {}
      }
      return ArtworkSource.file(File(urlOrPath.replaceFirst('file://', '')));
    }
    if (urlOrPath.startsWith('/') || _windowsPathRegex.hasMatch(urlOrPath)) {
      return ArtworkSource.file(File(urlOrPath));
    }
    return ArtworkSource.network(urlOrPath);
  }

  const factory ArtworkSource.network(String url) = _NetworkArtwork;

  const factory ArtworkSource.file(File file) = _FileArtwork;

  const factory ArtworkSource.none() = _NoArtwork;

  /// Returns an [ImageProvider] for this artwork source, optionally constrained
  /// to [maxWidth] / [maxHeight] for memory-bounded decoding.
  ImageProvider? toImageProvider({int? maxWidth, int? maxHeight}) {
    return switch (this) {
      _NetworkArtwork(:final url) => CachedNetworkImageProvider(
        url,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      ),
      _FileArtwork(:final file) =>
        (maxWidth != null || maxHeight != null)
            ? ResizeImage(FileImage(file), width: maxWidth, height: maxHeight)
            : FileImage(file),
      _NoArtwork() => null,
    };
  }
}

class _NetworkArtwork extends ArtworkSource {
  final String url;
  const _NetworkArtwork(this.url);
}

class _FileArtwork extends ArtworkSource {
  final File file;
  const _FileArtwork(this.file);
}

class _NoArtwork extends ArtworkSource {
  const _NoArtwork();
}

/// The corner treatment for an [ArtworkThumbnail].
enum ArtworkShape {
  /// Rounded corners — albums, playlists, tracks, folders.
  rounded,

  /// Fully circular — artists.
  circle,
}

/// Standard artwork sizes used across the app.
enum ArtworkSize {
  /// Dense rows — queue list, mini rail items.
  tiny(32),

  /// Standard list rows — search results, library rows, track lists.
  small(48),

  /// Medium list contexts — e.g. the list-detail track rows.
  medium(88),

  /// Grid cards and horizontal rails.
  large(160),

  /// Full player / now-playing surfaces.
  full(300);

  final double logicalSize;

  const ArtworkSize(this.logicalSize);
}

/// A single, consistent way to render artwork anywhere in the app.
class ArtworkThumbnail extends StatelessWidget {
  /// Where to load the image from. Build this with [ArtworkSource.fromUrl]
  /// in almost all cases.
  final ArtworkSource source;

  /// The size token to render at. Used as fallback logical dimensions and icon scale.
  final ArtworkSize size;

  /// Escape hatch for square custom logical dimensions overriding [size].
  final double? sizeOverride;

  /// Optional explicit width (useful for rectangular banners or `double.infinity`).
  final double? width;

  /// Optional explicit height (useful for rectangular banners or `double.infinity`).
  final double? height;

  /// How the image should be inscribed into the box. Defaults to [BoxFit.cover].
  final BoxFit fit;

  /// Image alignment inside the box.
  final Alignment alignment;

  /// Rounded square (default) or circular (artists).
  final ArtworkShape shape;

  /// Explicit corner radius override. Defaults to [WispStyleTokens.artworkRadius]
  /// for [ArtworkShape.rounded], or circular for [ArtworkShape.circle].
  final BorderRadius? borderRadius;

  /// Background color for placeholder/fallback boxes. Defaults to [WispColors.artworkPlaceholder].
  final Color? placeholderColor;

  /// Optional custom placeholder widget while loading.
  final Widget? placeholder;

  /// Optional custom error/empty fallback widget.
  final Widget? errorWidget;

  /// Optional fade-in duration override.
  final Duration? fadeInDuration;

  /// Optional fade-out duration override.
  final Duration? fadeOutDuration;

  /// Keep previous image visible while loading a new URL.
  final bool useOldImageOnUrlChange;

  /// Icon shown when there is no artwork, or the image fails to load.
  final IconData fallbackIcon;

  /// Optional semantic label for accessibility (e.g. "Artwork for {title}").
  final String? semanticLabel;

  const ArtworkThumbnail({
    super.key,
    required this.source,
    required this.size,
    this.sizeOverride,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.shape = ArtworkShape.rounded,
    this.borderRadius,
    this.placeholderColor,
    this.placeholder,
    this.errorWidget,
    this.fadeInDuration,
    this.fadeOutDuration,
    this.useOldImageOnUrlChange = false,
    this.fallbackIcon = Icons.music_note,
    this.semanticLabel,
  });

  static const List<double> _cacheLogicalBuckets = <double>[
    32,
    48,
    56,
    64,
    88,
    128,
    160,
    224,
    300,
    400,
    512,
    640,
    800,
    1024,
  ];

  static double _quantizeCacheLogicalDim(double value) {
    if (!value.isFinite || value <= 0) return ArtworkSize.small.logicalSize;
    for (final bucket in _cacheLogicalBuckets) {
      if (value <= bucket) return bucket;
    }
    return value;
  }

  double get _renderSize => sizeOverride ?? size.logicalSize;

  @override
  Widget build(BuildContext context) {
    final explicitW = width ?? sizeOverride;
    final explicitH = height ?? sizeOverride;
    final cacheLogicalW =
        (explicitW != null && explicitW.isFinite) ? explicitW : size.logicalSize;
    final cacheLogicalH =
        (explicitH != null && explicitH.isFinite) ? explicitH : size.logicalSize;

    if (explicitW != null &&
        explicitH != null &&
        explicitW.isFinite &&
        explicitH.isFinite) {
      return _buildContent(
        context,
        explicitW,
        explicitH,
        cacheLogicalW,
        cacheLogicalH,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasBoundedWidth =
            constraints.hasBoundedWidth &&
            constraints.maxWidth.isFinite &&
            constraints.maxWidth > 0;
        final hasBoundedHeight =
            constraints.hasBoundedHeight &&
            constraints.maxHeight.isFinite &&
            constraints.maxHeight > 0;

        final double resolvedW;
        if (explicitW != null) {
          resolvedW = explicitW.isFinite
              ? explicitW
              : (hasBoundedWidth ? constraints.maxWidth : size.logicalSize);
        } else if (hasBoundedWidth && hasBoundedHeight) {
          resolvedW = constraints.maxWidth < constraints.maxHeight
              ? constraints.maxWidth
              : constraints.maxHeight;
        } else if (hasBoundedWidth) {
          resolvedW = constraints.maxWidth;
        } else if (hasBoundedHeight) {
          resolvedW = constraints.maxHeight;
        } else {
          resolvedW = size.logicalSize;
        }

        final double resolvedH;
        if (explicitH != null) {
          resolvedH = explicitH.isFinite
              ? explicitH
              : (hasBoundedHeight ? constraints.maxHeight : size.logicalSize);
        } else if (width != null) {
          resolvedH = hasBoundedHeight ? constraints.maxHeight : size.logicalSize;
        } else if (hasBoundedWidth && hasBoundedHeight) {
          resolvedH = constraints.maxWidth < constraints.maxHeight
              ? constraints.maxWidth
              : constraints.maxHeight;
        } else if (hasBoundedHeight) {
          resolvedH = constraints.maxHeight;
        } else if (hasBoundedWidth) {
          resolvedH = constraints.maxWidth;
        } else {
          resolvedH = size.logicalSize;
        }

        final isUnconstrainedFullCover =
            size == ArtworkSize.full &&
            sizeOverride == null &&
            (width == null || !width!.isFinite) &&
            (height == null || !height!.isFinite);

        final double resolvedCacheW;
        if (width != null && width!.isFinite) {
          resolvedCacheW = width!;
        } else if (sizeOverride != null && sizeOverride!.isFinite) {
          resolvedCacheW = sizeOverride!;
        } else if (isUnconstrainedFullCover) {
          resolvedCacheW = size.logicalSize;
        } else {
          resolvedCacheW = _quantizeCacheLogicalDim(resolvedW);
        }

        final double resolvedCacheH;
        if (height != null && height!.isFinite) {
          resolvedCacheH = height!;
        } else if (sizeOverride != null && sizeOverride!.isFinite) {
          resolvedCacheH = sizeOverride!;
        } else if (isUnconstrainedFullCover) {
          resolvedCacheH = size.logicalSize;
        } else {
          resolvedCacheH = _quantizeCacheLogicalDim(resolvedH);
        }

        return _buildContent(
          context,
          resolvedW,
          resolvedH,
          resolvedCacheW,
          resolvedCacheH,
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    double renderWidth,
    double renderHeight,
    double cacheLogicalWidth,
    double cacheLogicalHeight,
  ) {
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth =
        (cacheLogicalWidth * devicePixelRatio).round().clamp(1, 4096);
    final cacheHeight =
        (cacheLogicalHeight * devicePixelRatio).round().clamp(1, 4096);
    final diskCacheWidth =
        (cacheWidth <= 256 ? 512 : math.max(cacheWidth, 1024)).clamp(1, 4096);
    final diskCacheHeight =
        (cacheHeight <= 256 ? 512 : math.max(cacheHeight, 1024)).clamp(1, 4096);

    final minDim = renderWidth < renderHeight ? renderWidth : renderHeight;
    final resolvedBorderRadius =
        borderRadius ??
        (shape == ArtworkShape.circle
            ? BorderRadius.circular(minDim / 2)
            : context.tokens.artworkRadius);

    final Widget image = switch (source) {
      _NetworkArtwork(:final url) => CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        alignment: alignment,
        memCacheWidth: cacheWidth,
        memCacheHeight: cacheHeight,
        maxWidthDiskCache: diskCacheWidth,
        maxHeightDiskCache: diskCacheHeight,
        fadeInDuration: fadeInDuration ?? const Duration(milliseconds: 500),
        fadeOutDuration: fadeOutDuration ?? const Duration(milliseconds: 1000),
        useOldImageOnUrlChange: useOldImageOnUrlChange,
        placeholder: (context, url) => _placeholder(context),
        errorWidget: (context, url, error) => _fallback(context, minDim),
      ),
      _FileArtwork(:final file) => Image.file(
        file,
        fit: fit,
        alignment: alignment,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: useOldImageOnUrlChange,
        errorBuilder: (context, error, stackTrace) => _fallback(context, minDim),
      ),
      _NoArtwork() => _fallback(context, minDim),
    };

    Widget sizedChild = SizedBox(
      width: renderWidth,
      height: renderHeight,
      child: image,
    );

    if (resolvedBorderRadius != BorderRadius.zero) {
      sizedChild = ClipRRect(
        borderRadius: resolvedBorderRadius,
        child: sizedChild,
      );
    }

    final result = Semantics(
      image: true,
      label: semanticLabel,
      child: sizedChild,
    );

    if (source is _NetworkArtwork ||
        size == ArtworkSize.large ||
        size == ArtworkSize.full) {
      return RepaintBoundary(child: result);
    }

    return result;
  }

  Widget _placeholder(BuildContext context) {
    return placeholder ??
        Container(color: placeholderColor ?? context.colors.artworkPlaceholder);
  }

  Widget _fallback(BuildContext context, [double? size]) {
    if (errorWidget != null) {
      return errorWidget!;
    }
    final iconScale = size ?? _renderSize;
    final colors = context.colors;
    return Container(
      color: placeholderColor ?? colors.artworkPlaceholder,
      alignment: Alignment.center,
      child: Icon(
        fallbackIcon,
        color: colors.textMuted,
        size: iconScale * 0.4,
      ),
    );
  }
}

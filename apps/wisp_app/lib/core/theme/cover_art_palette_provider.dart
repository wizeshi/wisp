// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:collection' show Queue;
import 'dart:io' show File;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/core/utils/cover_art_kmeans.dart';

class CoverArtPaletteProvider extends ChangeNotifier {
  ColorScheme? _darkPalette;
  ColorScheme? _lightPalette;
  Color? _primaryColor;
  String? _currentTrackId;
  String? _currentImageUrl;
  int _requestToken = 0;

  final Map<String, CoverArtPaletteColors> _colorCache = {};
  final Map<String, Future<CoverArtPaletteColors?>> _colorFutureCache = {};
  final Map<(String, Brightness), ColorScheme> _schemeCache = {};
  static const int _maxCacheSize = 64;
  static const int _maxConcurrentExtractions = 3;
  static final RegExp _windowsDriveRegex = RegExp(r'^[a-zA-Z]:[/\\]');

  int _activeExtractions = 0;
  final Queue<Completer<void>> _extractionWaitQueue = Queue();

  ColorScheme? get palette => _darkPalette;
  ColorScheme? get darkPalette => _darkPalette;
  ColorScheme? get lightPalette => _lightPalette;
  Color? get primaryColor => _primaryColor;
  String? get currentTrackId => _currentTrackId;

  ColorScheme? paletteForBrightness(Brightness brightness) =>
      brightness == Brightness.light ? _lightPalette : _darkPalette;

  Color? primaryColorForBrightness(Brightness brightness) =>
      paletteForBrightness(brightness)?.primary ?? _primaryColor;

  void updateForTrack(GenericSong? track) {
    final nextTrackId = track?.id;
    final nextImageUrl = track?.thumbnailUrl ?? '';
    if (nextTrackId == _currentTrackId && nextImageUrl == _currentImageUrl) {
      return;
    }

    _currentTrackId = nextTrackId;
    _currentImageUrl = nextImageUrl;

    if (nextImageUrl.isEmpty) {
      _applyColors(null);
      return;
    }

    final cached = _getLru(_colorCache, nextImageUrl);
    if (cached != null) {
      _applyColors(cached, imageUrl: nextImageUrl);
      return;
    }

    _extractPalette(nextImageUrl);
  }

  /// Synchronously returns a cached [ColorScheme] for [imageUrl] and [brightness]
  /// if palette colors are already in memory, or `null` otherwise.
  ColorScheme? cachedPaletteForImageUrl(
    String imageUrl, {
    Brightness brightness = Brightness.dark,
  }) {
    if (imageUrl.isEmpty) return null;
    final key = (imageUrl, brightness);
    final cachedScheme = _getLru(_schemeCache, key);
    if (cachedScheme != null) return cachedScheme;
    final cachedColors = _getLru(_colorCache, imageUrl);
    if (cachedColors == null) return null;
    final scheme = CoverArtKMeans.buildColorScheme(
      cachedColors,
      brightness: brightness,
    );
    _putLru(_schemeCache, key, scheme);
    return scheme;
  }

  Future<ColorScheme?> paletteForImageUrl(
    String imageUrl, {
    Brightness brightness = Brightness.dark,
  }) async {
    final cached = cachedPaletteForImageUrl(imageUrl, brightness: brightness);
    if (cached != null) return cached;
    final colors = await colorsForImageUrl(imageUrl);
    if (colors == null) return null;
    final scheme = CoverArtKMeans.buildColorScheme(
      colors,
      brightness: brightness,
    );
    _putLru(_schemeCache, (imageUrl, brightness), scheme);
    return scheme;
  }

  Future<CoverArtPaletteColors?> colorsForImageUrl(String imageUrl) {
    if (imageUrl.isEmpty) {
      return Future.value(null);
    }
    final cached = _getLru(_colorCache, imageUrl);
    if (cached != null) {
      return Future.value(cached);
    }
    final cachedFuture = _colorFutureCache[imageUrl];
    if (cachedFuture != null) {
      return cachedFuture;
    }
    final future = _buildColors(imageUrl);
    _colorFutureCache[imageUrl] = future;
    return future;
  }

  Future<void> _extractPalette(String imageUrl) async {
    final requestToken = ++_requestToken;
    CoverArtPaletteColors? colors;

    try {
      colors = await colorsForImageUrl(imageUrl).catchError((_) => null);
    } catch (_) {
      colors = null;
    }

    if (requestToken != _requestToken) {
      return;
    }

    _applyColors(colors, imageUrl: imageUrl);
  }

  Future<void> _acquireExtractionSlot() {
    if (_activeExtractions < _maxConcurrentExtractions) {
      _activeExtractions++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _extractionWaitQueue.add(completer);
    return completer.future;
  }

  void _releaseExtractionSlot() {
    if (_extractionWaitQueue.isNotEmpty) {
      final next = _extractionWaitQueue.removeFirst();
      next.complete();
      return;
    }
    if (_activeExtractions > 0) {
      _activeExtractions--;
    }
  }

  Future<CoverArtPaletteColors?> _buildColors(String imageUrl) async {
    await _acquireExtractionSlot();
    try {
      final provider = _imageProviderForUrl(imageUrl);
      if (provider == null) {
        return null;
      }
      final colors = await CoverArtKMeans.extractColorsFromImageProvider(
        provider: provider,
      );
      if (colors != null) {
        _putLru(_colorCache, imageUrl, colors);
      }
      return colors;
    } finally {
      _releaseExtractionSlot();
      _colorFutureCache.remove(imageUrl);
    }
  }

  ImageProvider? _imageProviderForUrl(String imageUrl) {
    if (imageUrl.isEmpty) {
      return null;
    }
    if (_isLocalImagePath(imageUrl)) {
      final filePath = imageUrl.startsWith('file://')
          ? Uri.parse(imageUrl).toFilePath()
          : imageUrl;
      return FileImage(File(filePath));
    }
    return CachedNetworkImageProvider(imageUrl);
  }

  bool _isLocalImagePath(String path) {
    if (path.startsWith('/') || path.startsWith('file://')) return true;
    return _windowsDriveRegex.hasMatch(path);
  }

  V? _getLru<K, V>(Map<K, V> cache, K key) {
    final value = cache.remove(key);
    if (value != null) {
      cache[key] = value;
    }
    return value;
  }

  void _putLru<K, V>(Map<K, V> cache, K key, V value) {
    cache.remove(key);
    cache[key] = value;
    while (cache.length > _maxCacheSize) {
      cache.remove(cache.keys.first);
    }
  }

  void _applyColors(CoverArtPaletteColors? colors, {String? imageUrl}) {
    if (colors == null) {
      _darkPalette = null;
      _lightPalette = null;
      _primaryColor = null;
    } else if (imageUrl != null && imageUrl.isNotEmpty) {
      if (!_colorCache.containsKey(imageUrl)) {
        _putLru(_colorCache, imageUrl, colors);
      }
      _darkPalette = cachedPaletteForImageUrl(
        imageUrl,
        brightness: Brightness.dark,
      );
      _lightPalette = cachedPaletteForImageUrl(
        imageUrl,
        brightness: Brightness.light,
      );
      _primaryColor = _darkPalette?.primary;
    } else {
      _darkPalette = CoverArtKMeans.buildColorScheme(
        colors,
        brightness: Brightness.dark,
      );
      _lightPalette = CoverArtKMeans.buildColorScheme(
        colors,
        brightness: Brightness.light,
      );
      _primaryColor = _darkPalette?.primary;
    }
    notifyListeners();
  }
}

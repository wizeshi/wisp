// Copyright © 2026 wizeshi

import 'dart:async' show unawaited;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

class RotatingBlurredCoverBackground extends StatefulWidget {
  final String imageUrl;
  final double blurSigma;

  const RotatingBlurredCoverBackground({
    super.key,
    required this.imageUrl,
    this.blurSigma = 48,
  });

  @override
  State<RotatingBlurredCoverBackground> createState() =>
      _RotatingBlurredCoverBackgroundState();
}

class _RotatingBlurredCoverBackgroundState
    extends State<RotatingBlurredCoverBackground>
    with SingleTickerProviderStateMixin, WindowListener {
  static const int _bakedTextureSize = 160;
  static const int _maxCacheEntries = 12;
  static final Map<(String, int), ui.Image> _bakedCache = {};

  late final AnimationController _rotationController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 50),
  );

  bool _isMinimized = false;
  bool _isPlaying = false;

  // Whether the "freeze/throttle while unfocused" behavior is turned on for this
  // widget, per the user's preference. Kept in sync from build().
  bool _freezeWhenUnfocused = false;
  BackgroundWidgetBehavior _backgroundBehavior = BackgroundWidgetBehavior.pause;
  bool _throttleFocused = false;
  bool _tickerEnabled = true;
  bool _listeningToClock = false;
  int _lastClockUs = 0;

  ui.Image? _bakedImage;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;
  int _loadGeneration = 0;

  bool get _isDesktop => isDesktopPlatform;

  /// Whether the rotation should be running: actively playing, not minimized,
  /// and either the freeze-when-unfocused preference is off or the app/window
  /// currently has focus.
  bool get _shouldAnimate =>
      _tickerEnabled &&
      _isPlaying &&
      !_isMinimized &&
      (!_freezeWhenUnfocused ||
          AppFocusService.instance.isFocused.value ||
          _backgroundBehavior == BackgroundWidgetBehavior.throttle);

  bool get _shouldThrottle {
    if (AppFocusService.instance.isFocused.value) {
      return _throttleFocused;
    }
    return _freezeWhenUnfocused &&
        _backgroundBehavior == BackgroundWidgetBehavior.throttle;
  }

  void _attachClock() {
    if (_listeningToClock) return;
    _listeningToClock = true;
    _lastClockUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
    ThrottledAnimationClock.instance.addListener(_onClockTick);
  }

  void _detachClock() {
    if (!_listeningToClock) return;
    _listeningToClock = false;
    ThrottledAnimationClock.instance.removeListener(_onClockTick);
  }

  void _onClockTick() {
    if (!mounted || !_shouldAnimate || !_shouldThrottle) {
      _detachClock();
      return;
    }
    final nowUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
    final dtUs = (nowUs - _lastClockUs).clamp(0, 250000);
    _lastClockUs = nowUs;
    final periodUs = const Duration(seconds: 50).inMicroseconds;
    _rotationController.value =
        (_rotationController.value + dtUs / periodUs) % 1.0;
  }

  @override
  void initState() {
    super.initState();
    AppFocusService.instance.isFocused.addListener(_syncAnimationState);
    if (_isDesktop) {
      windowManager.addListener(this);
      _syncMinimizedState();
    }
    _resolveBakedImage(fromInitState: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled != _tickerEnabled) {
      _tickerEnabled = tickerEnabled;
      _syncAnimationState();
    }
  }

  @override
  void didUpdateWidget(covariant RotatingBlurredCoverBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        _sigmaBucket(oldWidget.blurSigma) != _sigmaBucket(widget.blurSigma)) {
      _resolveBakedImage(fromInitState: false);
    }
  }

  int _sigmaBucket(double blurSigma) => blurSigma.round();

  ui.Image? _getCachedClone((String, int) key) {
    final existing = _bakedCache.remove(key);
    if (existing == null) return null;
    _bakedCache[key] = existing;
    return existing.clone();
  }

  void _putCache((String, int) key, ui.Image image) {
    _bakedCache.remove(key)?.dispose();
    while (_bakedCache.length >= _maxCacheEntries) {
      final oldestKey = _bakedCache.keys.first;
      _bakedCache.remove(oldestKey)?.dispose();
    }
    _bakedCache[key] = image;
  }

  void _detachImageListener() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _resolveBakedImage({required bool fromInitState}) {
    _loadGeneration++;
    final generation = _loadGeneration;
    _detachImageListener();

    if (widget.imageUrl.isEmpty) {
      _bakedImage?.dispose();
      _bakedImage = null;
      return;
    }

    final key = (widget.imageUrl, _sigmaBucket(widget.blurSigma));
    final cached = _getCachedClone(key);
    if (cached != null) {
      _bakedImage?.dispose();
      _bakedImage = cached;
      if (!fromInitState && mounted) {
        setState(() {});
      }
      return;
    }

    final provider = ArtworkSource.fromUrl(widget.imageUrl).toImageProvider(
      maxWidth: _bakedTextureSize,
      maxHeight: _bakedTextureSize,
    );
    if (provider == null) {
      _bakedImage?.dispose();
      _bakedImage = null;
      return;
    }

    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        _detachImageListener();
        unawaited(_bakeImage(info, key, generation));
      },
      onError: (Object error, StackTrace? stackTrace) {
        _detachImageListener();
        // Keep fallback or previous image cleanly on failure.
      },
    );
    _imageStream = stream;
    _imageStreamListener = listener;
    stream.addListener(listener);
  }

  Future<void> _bakeImage(
    ImageInfo info,
    (String, int) cacheKey,
    int generation,
  ) async {
    try {
      final srcW = info.image.width.toDouble();
      final srcH = info.image.height.toDouble();
      if (srcW <= 0 || srcH <= 0) return;

      final minSide = srcW < srcH ? srcW : srcH;
      final srcRect = Rect.fromLTWH(
        (srcW - minSide) / 2,
        (srcH - minSide) / 2,
        minSide,
        minSide,
      );
      final dstSize = _bakedTextureSize.toDouble();
      final dstRect = Rect.fromLTWH(0, 0, dstSize, dstSize);
      final bakedSigma = (widget.blurSigma * 0.14).clamp(6.0, 14.0);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, dstRect);
      final paint = Paint()
        ..filterQuality = FilterQuality.low
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: bakedSigma,
          sigmaY: bakedSigma,
          tileMode: ui.TileMode.clamp,
        );
      canvas.drawImageRect(info.image, srcRect, dstRect, paint);
      final picture = recorder.endRecording();
      final ui.Image baked;
      try {
        baked = await picture.toImage(_bakedTextureSize, _bakedTextureSize);
      } finally {
        picture.dispose();
      }

      if (!mounted || generation != _loadGeneration) {
        baked.dispose();
        return;
      }

      _putCache(cacheKey, baked.clone());
      _bakedImage?.dispose();
      _bakedImage = baked;
      setState(() {});
    } catch (_) {
      // Ignore transient decoding/rasterization errors cleanly.
    } finally {
      info.dispose();
    }
  }

  Future<void> _syncMinimizedState() async {
    try {
      final minimized = await windowManager.isMinimized();
      if (!mounted) return;
      _isMinimized = minimized;
      _syncAnimationState();
    } catch (_) {}
  }

  void _syncAnimationState() {
    if (!mounted) return;
    if (_shouldAnimate) {
      if (_shouldThrottle) {
        if (_rotationController.isAnimating) {
          _rotationController.stop(canceled: false);
        }
        _attachClock();
      } else {
        _detachClock();
        if (!_rotationController.isAnimating) {
          _rotationController.repeat();
        }
      }
    } else {
      _detachClock();
      _rotationController.stop(canceled: false);
    }
  }

  @override
  void onWindowMinimize() {
    _isMinimized = true;
    _syncAnimationState();
  }

  @override
  void onWindowRestore() {
    _isMinimized = false;
    _syncAnimationState();
  }

  @override
  void dispose() {
    _detachClock();
    _detachImageListener();
    _bakedImage?.dispose();
    _bakedImage = null;
    AppFocusService.instance.isFocused.removeListener(_syncAnimationState);
    if (_isDesktop) {
      windowManager.removeListener(this);
    }
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.effectiveIsPlaying,
    );
    final prefState = context.select<
      PreferencesProvider,
      ({bool checked, BackgroundWidgetBehavior behavior, bool throttleFocused})
    >(
      (prefs) => (
        checked: prefs.pausedBackgroundWidgetsEnabled.contains(
          PausedBackgroundWidget.rotatingAlbumArtFullScreen,
        ),
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
      ),
    );
    if (prefState.checked != _freezeWhenUnfocused ||
        prefState.behavior != _backgroundBehavior ||
        prefState.throttleFocused != _throttleFocused ||
        isPlaying != _isPlaying) {
      _freezeWhenUnfocused = prefState.checked;
      _backgroundBehavior = prefState.behavior;
      _throttleFocused = prefState.throttleFocused;
      _isPlaying = isPlaying;
      _syncAnimationState();
    }

    final bakedImage = _bakedImage;
    if (widget.imageUrl.isEmpty || bakedImage == null) {
      return const ColoredBox(color: Color(0xFF101010));
    }

    return RepaintBoundary(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final maxSide = width > height ? width : height;
            final imageSize = maxSide * 2.4;

            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: width - (imageSize / 2),
                  top: -(imageSize / 2),
                  width: imageSize,
                  height: imageSize,
                  child: RotationTransition(
                    turns: _rotationController,
                    child: RepaintBoundary(
                      child: RawImage(
                        image: bakedImage,
                        width: imageSize,
                        height: imageSize,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

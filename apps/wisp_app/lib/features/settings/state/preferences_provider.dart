// Copyright Â© 2026 wizeshi

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';

enum PausedBackgroundWidget {
  lyricsView,
  lyricsPreview,
  lyricsFullscreen,
  animatedCanvasSidebar,
  animatedCanvasFullscreen,
  rotatingAlbumArtFullScreen,
  animatedWaveform,
  playerProgressBar,
  marqueeText,
}

extension PausedBackgroundWidgetNames on PausedBackgroundWidget {
  String get displayName {
    switch (this) {
      case PausedBackgroundWidget.lyricsView:
        return 'Lyrics View';
      case PausedBackgroundWidget.lyricsPreview:
        return 'Lyrics Preview';
      case PausedBackgroundWidget.lyricsFullscreen:
        return 'Lyrics View - Fullscreen';
      case PausedBackgroundWidget.playerProgressBar:
        return 'Player Progress Bar';
      case PausedBackgroundWidget.animatedWaveform:
        return 'Animated Waveform';
      case PausedBackgroundWidget.animatedCanvasSidebar:
        return 'Animated Canvas - Sidebar';
      case PausedBackgroundWidget.animatedCanvasFullscreen:
        return 'Animated Canvas - Fullscreen';
      case PausedBackgroundWidget.rotatingAlbumArtFullScreen:
        return 'Rotating Album Art - Fullscreen';
      case PausedBackgroundWidget.marqueeText:
        return 'Scrolling Marquee Text';
    }
  }
}

class PreferencesProvider extends ChangeNotifier {
  static const _keyStyle = 'preferred_style';
  static const _keyThemeMode = 'preferred_theme_mode';
  static const _keyAnimatedCanvas = 'animated_canvas_enabled';
  static const _keyAllowWriting = 'allow_writing';
  static const _keyAudioYouTubeEnabled = 'audio_youtube_enabled';
  static const _keyGaplessPlaybackEnabled = 'gapless_playback_enabled';
  static const _keyCrossfadeEnabled = 'crossfade_enabled';
  static const _keyCrossfadeDurationSeconds = 'crossfade_duration_seconds';
  static const _keyLyricsLrclibEnabled = 'lyrics_lrclib_enabled';
  static const _keyLyricsSpotifyEnabled = 'lyrics_spotify_enabled';
  static const _keyDisabledProviderIds = 'disabled_provider_ids';
  static const _keyFirstBootCompleted = 'first_boot_completed';
  static const _keyHandoffSecurityLevel = 'handoff_security_level';
  static const _keyTrustedDevices = 'handoff_trusted_devices';
  static const _keyDebugModeEnabled = 'debug_mode_enabled';
  static const _keyAutoRegisterLocalProviders =
      'auto_register_local_providers';
  static const _keyPausedBackgroundWidgetsEnabled =
      'paused_background_widgets_enabled';
  static const _keyKeepPositionBetweenRestarts =
      'keep_position_between_restarts';
  static const _keyProviderPriorityOrderPrefix =
      'provider_priority_order_';
  static const _keyPreferredAudioQuality = 'preferred_audio_quality';
  static const _keyLanConnectEnabled = 'lan_connect_enabled';
  static const _keyUiScalePercent = 'ui_scale_percent';

  static const bool _defaultAllowWriting = true;
  static const bool _defaultLanConnectEnabled = true;
  static const AudioQuality _defaultPreferredAudioQuality = AudioQuality.auto;
  static const bool _defaultGaplessPlaybackEnabled = true;
  static const bool _defaultCrossfadeEnabled = false;
  static const double _defaultCrossfadeDurationSeconds = 3.0;
  static const bool _defaultKeepPositionBetweenRestarts = false;
  static const HandoffSecurityLevel _defaultHandoffSecurityLevel =
      HandoffSecurityLevel.keyExchange;
  static const List<PausedBackgroundWidget>
  _defaultPausedBackgroundWidgetsEnabled = PausedBackgroundWidget.values;
  static const ThemeMode _defaultThemeMode = ThemeMode.dark;
  static const bool _defaultDebugModeEnabled = false;
  static const bool _defaultAutoRegisterLocalProviders = false;

  AppStyle _style = AppStyle.platformDefault;
  AppStyle get style => _style;

  ThemeMode _themeMode = _defaultThemeMode;
  ThemeMode get themeMode => _themeMode;

  bool _animatedCanvasEnabled = false;
  bool get animatedCanvasEnabled => _animatedCanvasEnabled;

  bool _allowWriting = _defaultAllowWriting;
  bool get allowWriting => _allowWriting;

  bool get audioYouTubeEnabled => isProviderEnabled('youtube', type: 'audio');

  AudioQuality _preferredAudioQuality = _defaultPreferredAudioQuality;
  AudioQuality get preferredAudioQuality => _preferredAudioQuality;

  bool _gaplessPlaybackEnabled = _defaultGaplessPlaybackEnabled;
  bool get gaplessPlaybackEnabled => _gaplessPlaybackEnabled;

  bool _crossfadeEnabled = _defaultCrossfadeEnabled;
  bool get crossfadeEnabled => _crossfadeEnabled;

  double _crossfadeDurationSeconds = _defaultCrossfadeDurationSeconds;
  double get crossfadeDurationSeconds => _crossfadeDurationSeconds;

  bool _keepPositionBetweenRestarts = _defaultKeepPositionBetweenRestarts;
  bool get keepPositionBetweenRestarts => _keepPositionBetweenRestarts;

  bool get lyricsLrclibEnabled => isProviderEnabled('lrclib', type: 'lyrics');

  bool get lyricsSpotifyEnabled => isProviderEnabled('spotify', type: 'lyrics');

  HandoffSecurityLevel _handoffSecurityLevel = _defaultHandoffSecurityLevel;
  HandoffSecurityLevel get handoffSecurityLevel => _handoffSecurityLevel;

  List<TrustedDevice> _trustedDevices = <TrustedDevice>[];
  List<TrustedDevice> get trustedDevices => List.unmodifiable(_trustedDevices);

  List<PausedBackgroundWidget> _pausedBackgroundWidgetsEnabled =
      _defaultPausedBackgroundWidgetsEnabled;
  List<PausedBackgroundWidget> get pausedBackgroundWidgetsEnabled =>
      List.unmodifiable(_pausedBackgroundWidgetsEnabled);

  bool _debugModeEnabled = _defaultDebugModeEnabled;
  bool get debugModeEnabled => _debugModeEnabled;

  bool _autoRegisterLocalProviders = _defaultAutoRegisterLocalProviders;
  bool get autoRegisterLocalProviders => _autoRegisterLocalProviders;

  bool _lanConnectEnabled = _defaultLanConnectEnabled;
  bool get lanConnectEnabled => _lanConnectEnabled;

  int _uiScalePercent = kDefaultUiScalePercent;
  int get uiScalePercent => _uiScalePercent;

  bool _isLoaded = false;
  bool get isLoaded => _isLoaded;

  bool _firstBootCompleted = false;
  bool get isFirstBootCompleted => _firstBootCompleted;

  List<String> _disabledProviderIds = <String>[];
  List<String> get disabledProviderIds => List.unmodifiable(_disabledProviderIds);

  bool isProviderEnabled(String id, {String? type}) {
    final lower = id.toLowerCase();
    if (type != null) {
      final scopedKey = '${type.toLowerCase()}:$lower';
      if (_disabledProviderIds.contains(scopedKey)) return false;
    }
    return !_disabledProviderIds.contains(lower);
  }

  bool get hasMetadataProviderEnabled {
    final ids = <String>{
      ...MetadataSourceManager.instance.sources.keys,
      'youtube',
    };
    return ids.any((id) => isProviderEnabled(id, type: 'metadata'));
  }

  bool get hasLyricsProviderEnabled {
    final ids = LyricsSourceManager.instance.sources.keys;
    return ids.any((id) => isProviderEnabled(id, type: 'lyrics'));
  }

  bool get hasAudioProviderEnabled {
    final ids = <String>{
      ...AudioSourceManager.instance.sources.keys,
      'youtube',
    };
    return ids.any((id) => isProviderEnabled(id, type: 'audio'));
  }

  PreferencesProvider() {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _style = AppStyle.fromStorage(prefs.getString(_keyStyle));
      _themeMode = _parseThemeMode(prefs.getString(_keyThemeMode));
      _animatedCanvasEnabled =
          prefs.getBool(_keyAnimatedCanvas) ?? _animatedCanvasEnabled;
      _allowWriting = prefs.getBool(_keyAllowWriting) ?? _defaultAllowWriting;
      _preferredAudioQuality = AudioQuality.fromString(
        prefs.getString(_keyPreferredAudioQuality),
      );
      _gaplessPlaybackEnabled =
          prefs.getBool(_keyGaplessPlaybackEnabled) ??
          _defaultGaplessPlaybackEnabled;
      _crossfadeEnabled =
          prefs.getBool(_keyCrossfadeEnabled) ?? _defaultCrossfadeEnabled;
      _crossfadeDurationSeconds =
          prefs.getDouble(_keyCrossfadeDurationSeconds) ??
          _defaultCrossfadeDurationSeconds;
      _keepPositionBetweenRestarts =
          prefs.getBool(_keyKeepPositionBetweenRestarts) ??
          _defaultKeepPositionBetweenRestarts;
      _handoffSecurityLevel = HandoffSecurityLevelJson.fromJson(
        prefs.getString(_keyHandoffSecurityLevel),
      );
      _debugModeEnabled =
          prefs.getBool(_keyDebugModeEnabled) ?? _defaultDebugModeEnabled;
      _autoRegisterLocalProviders =
          prefs.getBool(_keyAutoRegisterLocalProviders) ??
          _defaultAutoRegisterLocalProviders;
      _lanConnectEnabled =
          prefs.getBool(_keyLanConnectEnabled) ?? _defaultLanConnectEnabled;
      _uiScalePercent = normalizeUiScalePercent(
        prefs.getInt(_keyUiScalePercent),
      );
      _trustedDevices = _decodeTrustedDevices(
        prefs.getString(_keyTrustedDevices),
      );
      final savedPausedWidgets = prefs.getStringList(
        _keyPausedBackgroundWidgetsEnabled,
      );
      if (savedPausedWidgets == null) {
        _pausedBackgroundWidgetsEnabled =
            _defaultPausedBackgroundWidgetsEnabled;
      } else {
        _pausedBackgroundWidgetsEnabled = savedPausedWidgets
            .expand(
              (name) => PausedBackgroundWidget.values.where(
                (widget) => widget.name == name,
              ),
            )
            .toList(growable: false);
      }
      _firstBootCompleted = prefs.getBool(_keyFirstBootCompleted) ?? false;
      _disabledProviderIds = List<String>.from(
        prefs.getStringList(_keyDisabledProviderIds) ?? <String>[],
      );

      bool needsSave = false;
      const legacyEnableKeys = <String, String>{
        'metadata_spotify_enabled': 'metadata:spotify',
        'metadata_youtube_enabled': 'metadata:youtube',
        _keyAudioYouTubeEnabled: 'audio:youtube',
        _keyLyricsLrclibEnabled: 'lyrics:lrclib',
        _keyLyricsSpotifyEnabled: 'lyrics:spotify',
      };
      for (final entry in legacyEnableKeys.entries) {
        if (prefs.containsKey(entry.key)) {
          if (prefs.getBool(entry.key) == false &&
              !_disabledProviderIds.contains(entry.value)) {
            _disabledProviderIds.add(entry.value);
          }
          await prefs.remove(entry.key);
          needsSave = true;
        }
      }
      if (needsSave) {
        await prefs.setStringList(
          _keyDisabledProviderIds,
          _disabledProviderIds,
        );
      }
      for (final type in ['metadata', 'audio', 'lyrics', 'auth']) {
        final list = prefs.getStringList(
          '$_keyProviderPriorityOrderPrefix$type',
        );
        if (list != null) {
          _providerOrders[type] = List.unmodifiable(list);
        }
      }
      _isLoaded = true;
      notifyListeners();
    } catch (_) {
      // Ignore load errors; keep default
      _isLoaded = true;
      notifyListeners();
    }
  }

  final Map<String, List<String>> _providerOrders = {};

  List<String> getProviderOrder(String type) {
    final list = _providerOrders[type.toLowerCase()];
    if (list != null) return list;
    return const [];
  }

  Future<void> setProviderOrder(String type, List<String> order) async {
    final key = type.toLowerCase();
    _providerOrders[key] = List.unmodifiable(order);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('$_keyProviderPriorityOrderPrefix$key', order);
    } catch (_) {}
  }

  Future<void> resetProviderOrder(String type) async {
    final key = type.toLowerCase();
    _providerOrders.remove(key);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_keyProviderPriorityOrderPrefix$key');
    } catch (_) {}
  }

  static Future<List<String>> getProviderOrderStatic(String type) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(
          '$_keyProviderPriorityOrderPrefix${type.toLowerCase()}',
        ) ??
        const [];
  }

  static Future<bool> isProviderEnabledStatic(String id, {String? type}) async {
    final prefs = await SharedPreferences.getInstance();
    final disabled = prefs.getStringList(_keyDisabledProviderIds) ?? <String>[];
    final lower = id.toLowerCase();
    if (type != null) {
      final scopedKey = '${type.toLowerCase()}:$lower';
      if (disabled.contains(scopedKey)) return false;
    }
    return !disabled.contains(lower);
  }

  static Future<bool> isFirstBootCompletedStatic() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyFirstBootCompleted) ?? false;
  }

  static Future<bool> isWritingAllowed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAllowWriting) ?? _defaultAllowWriting;
  }

  static Future<bool> isAudioYouTubeEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyAudioYouTubeEnabled) &&
        prefs.getBool(_keyAudioYouTubeEnabled) == false) {
      return false;
    }
    return isProviderEnabledStatic('youtube', type: 'audio');
  }

  static Future<bool> isGaplessPlaybackEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyGaplessPlaybackEnabled) ??
        _defaultGaplessPlaybackEnabled;
  }

  static Future<bool> isCrossfadeEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyCrossfadeEnabled) ?? _defaultCrossfadeEnabled;
  }

  static Future<double> isCrossfadeDurationSeconds() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_keyCrossfadeDurationSeconds) ??
        _defaultCrossfadeDurationSeconds;
  }

  static Future<bool> isKeepPositionBetweenRestartsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyKeepPositionBetweenRestarts) ??
        _defaultKeepPositionBetweenRestarts;
  }

  static Future<AudioQuality> getPreferredAudioQualityStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AudioQuality.fromString(prefs.getString(_keyPreferredAudioQuality));
    } catch (_) {
      return _defaultPreferredAudioQuality;
    }
  }

  static Future<bool> isLyricsLrclibEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyLyricsLrclibEnabled) &&
        prefs.getBool(_keyLyricsLrclibEnabled) == false) {
      return false;
    }
    return isProviderEnabledStatic('lrclib', type: 'lyrics');
  }

  static Future<bool> isLyricsSpotifyEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyLyricsSpotifyEnabled) &&
        prefs.getBool(_keyLyricsSpotifyEnabled) == false) {
      return false;
    }
    return isProviderEnabledStatic('spotify', type: 'lyrics');
  }

  static Future<bool> isDebugModeEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyDebugModeEnabled) ?? _defaultDebugModeEnabled;
  }

  static Future<int> getUiScalePercentStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return normalizeUiScalePercent(prefs.getInt(_keyUiScalePercent));
    } catch (_) {
      return kDefaultUiScalePercent;
    }
  }

  Future<bool> setDebugModeEnabled(bool enabled) async {
    if (enabled == _debugModeEnabled) return false;
    _debugModeEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyDebugModeEnabled, enabled);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isAutoRegisterLocalProvidersEnabledStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyAutoRegisterLocalProviders) ??
          _defaultAutoRegisterLocalProviders;
    } catch (_) {
      return _defaultAutoRegisterLocalProviders;
    }
  }

  Future<bool> setAutoRegisterLocalProviders(bool enabled) async {
    if (enabled == _autoRegisterLocalProviders) return false;
    _autoRegisterLocalProviders = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyAutoRegisterLocalProviders, enabled);
      await Future.wait([
        AuthSourceManager.instance.reload(),
        AudioSourceManager.instance.reload(),
        MetadataSourceManager.instance.reload(),
        LyricsSourceManager.instance.reload(),
      ]);
      return true;
    } catch (_) {
      return false;
    }
  }

  static ThemeMode _parseThemeMode(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'system':
        return ThemeMode.system;
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return _defaultThemeMode;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyThemeMode, mode.name);
    } catch (_) {
      // Ignore save errors
    }
  }

  Future<void> setStyle(AppStyle style) async {
    if (style == _style) return;
    _style = style;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyStyle, style.toStorageString());
    } catch (_) {
      // Ignore save errors
    }
  }

  Future<void> setPausedBackgroundWidgetsEnabled(
    List<PausedBackgroundWidget> widgets,
  ) async {
    _pausedBackgroundWidgetsEnabled = List<PausedBackgroundWidget>.from(
      widgets,
    );
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _keyPausedBackgroundWidgetsEnabled,
        widgets.map((widget) => widget.name).toList(),
      );
    } catch (_) {
      // Ignore save errors
    }
  }

  Future<void> setAnimatedCanvasEnabled(bool enabled) async {
    if (enabled == _animatedCanvasEnabled) return;
    _animatedCanvasEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyAnimatedCanvas, enabled);
    } catch (_) {
      // Ignore save errors
    }
  }

  Future<void> setAllowWriting(bool allowed) async {
    if (allowed == _allowWriting) return;
    _allowWriting = allowed;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyAllowWriting, allowed);
    } catch (_) {
      // Ignore save errors
    }
  }


  Future<void> setPreferredAudioQuality(AudioQuality quality) async {
    if (quality == _preferredAudioQuality) return;
    _preferredAudioQuality = quality;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyPreferredAudioQuality, quality.name);
    } catch (_) {}
  }

  Future<void> setAudioYouTubeEnabled(bool enabled) async {
    await setProviderEnabled('youtube', enabled, type: 'audio');
  }

  Future<void> setGaplessPlaybackEnabled(bool enabled) async {
    if (enabled == _gaplessPlaybackEnabled) return;
    _gaplessPlaybackEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyGaplessPlaybackEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setCrossfadeEnabled(bool enabled) async {
    if (enabled == _crossfadeEnabled) return;
    _crossfadeEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyCrossfadeEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setCrossfadeDurationSeconds(double seconds) async {
    final normalized = seconds.clamp(1.0, 6.0).toDouble();
    if (normalized == _crossfadeDurationSeconds) return;
    _crossfadeDurationSeconds = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCrossfadeDurationSeconds, normalized);
    } catch (_) {}
  }

  Future<void> setKeepPositionBetweenRestarts(bool enabled) async {
    if (enabled == _keepPositionBetweenRestarts) return;
    _keepPositionBetweenRestarts = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyKeepPositionBetweenRestarts, enabled);
    } catch (_) {}
  }

  Future<void> setLanConnectEnabled(bool enabled) async {
    if (enabled == _lanConnectEnabled) return;
    _lanConnectEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyLanConnectEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setUiScalePercent(int percent) async {
    final normalized = normalizeUiScalePercent(percent);
    if (normalized == _uiScalePercent) return;
    _uiScalePercent = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keyUiScalePercent, normalized);
    } catch (_) {}
  }

  Future<void> stepUiScalePercent(int deltaSteps) async {
    final next = stepUiScalePercentValue(_uiScalePercent, deltaSteps);
    await setUiScalePercent(next);
  }

  Future<void> setFirstBootCompleted(bool value) async {
    if (value == _firstBootCompleted) return;
    _firstBootCompleted = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyFirstBootCompleted, value);
    } catch (_) {}
  }

  Future<void> setProviderEnabled(String id, bool enabled, {String? type}) async {
    final lower = id.toLowerCase();
    final scopedKey = type != null ? '${type.toLowerCase()}:$lower' : null;
    final updated = List<String>.from(_disabledProviderIds);
    if (enabled) {
      if (scopedKey != null) {
        updated.remove(scopedKey);
      }
      updated.remove(lower);
    } else {
      final keyToAdd = scopedKey ?? lower;
      if (!updated.contains(keyToAdd)) {
        updated.add(keyToAdd);
      }
    }
    _disabledProviderIds = updated;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyDisabledProviderIds, updated);
    } catch (_) {}
  }

  Future<void> setLyricsLrclibEnabled(bool enabled) async {
    await setProviderEnabled('lrclib', enabled, type: 'lyrics');
  }

  Future<void> setLyricsSpotifyEnabled(bool enabled) async {
    await setProviderEnabled('spotify', enabled, type: 'lyrics');
  }

  Future<void> setHandoffSecurityLevel(HandoffSecurityLevel level) async {
    if (level == _handoffSecurityLevel) return;
    _handoffSecurityLevel = level;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyHandoffSecurityLevel, level.toJson());
    } catch (_) {}
  }

  Future<void> setTrustedDevices(List<TrustedDevice> devices) async {
    _trustedDevices = List<TrustedDevice>.from(devices);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyTrustedDevices, _encodeTrustedDevices(devices));
    } catch (_) {}
  }

  Future<void> upsertTrustedDevice(TrustedDevice device) async {
    final nextDevices = <TrustedDevice>[
      for (final existing in _trustedDevices)
        if (existing.id != device.id) existing,
      device,
    ];
    nextDevices.sort(
      (a, b) => b.lastConnectionAt.compareTo(a.lastConnectionAt),
    );
    await setTrustedDevices(nextDevices);
  }

  Future<void> forgetTrustedDevice(String deviceId) async {
    final nextDevices = _trustedDevices
        .where((device) => device.id != deviceId)
        .toList(growable: false);
    await setTrustedDevices(nextDevices);
  }

  Future<void> recordTrustedDeviceConnection({
    required String id,
    required String name,
    required String platform,
  }) async {
    final now = DateTime.now();
    final existing = _trustedDevices.where((device) => device.id == id);
    if (existing.isNotEmpty) {
      await upsertTrustedDevice(
        existing.first.copyWith(
          name: name,
          platform: platform,
          lastConnectionAt: now,
        ),
      );
      return;
    }
    await upsertTrustedDevice(
      TrustedDevice(
        id: id,
        name: name,
        platform: platform,
        trustedAt: now,
        lastConnectionAt: now,
      ),
    );
  }

  String _encodeTrustedDevices(List<TrustedDevice> devices) {
    final jsonList = devices.map((device) => device.toJson()).toList();
    return json.encode(jsonList);
  }

  List<TrustedDevice> _decodeTrustedDevices(String? value) {
    if (value == null || value.isEmpty) {
      return <TrustedDevice>[];
    }
    try {
      final decoded = json.decode(value);
      if (decoded is! List<dynamic>) {
        return <TrustedDevice>[];
      }
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(TrustedDevice.fromJson)
          .toList(growable: false);
    } catch (_) {
      return <TrustedDevice>[];
    }
  }
}

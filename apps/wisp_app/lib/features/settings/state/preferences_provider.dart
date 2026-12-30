// Copyright Â© 2026 wizeshi

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/l10n/wisp_locale_info.dart';
import 'package:wisp/l10n/app_localizations.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/cartridges/cartridge_repository_model.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart'
    show
        kEqualizerBandFrequencies,
        kEqualizerMaxGainDb,
        kEqualizerMinGainDb,
        kMaxPlaybackRate,
        kMinPlaybackRate,
        normalizeEqualizerBands;

enum BackgroundWidgetBehavior {
  pause,
  throttle,
}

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
  String localizedDisplayName(AppLocalizations l10n) => switch (this) {
    PausedBackgroundWidget.lyricsView => l10n.pausedWidgetLyricsView,
    PausedBackgroundWidget.lyricsPreview => l10n.pausedWidgetLyricsPreview,
    PausedBackgroundWidget.lyricsFullscreen => l10n.pausedWidgetLyricsFullscreen,
    PausedBackgroundWidget.playerProgressBar => l10n.pausedWidgetProgressBar,
    PausedBackgroundWidget.animatedWaveform => l10n.pausedWidgetWaveform,
    PausedBackgroundWidget.animatedCanvasSidebar =>
      l10n.pausedWidgetCanvasSidebar,
    PausedBackgroundWidget.animatedCanvasFullscreen =>
      l10n.pausedWidgetCanvasFullscreen,
    PausedBackgroundWidget.rotatingAlbumArtFullScreen =>
      l10n.pausedWidgetRotatingArt,
    PausedBackgroundWidget.marqueeText => l10n.pausedWidgetMarquee,
  };

  String get displayName => localizedDisplayName(AppLocaleService.instance.l10n);
}

/// Maps an invariant stored equalizer preset ID (`'Flat'`, `'Bass Boost'`, etc.)
/// to its localized display name without changing persistence keys.
String localizedEqualizerPresetName(
  String presetId,
  AppLocalizations l10n,
) => switch (presetId) {
  'Flat' => l10n.eqPresetFlat,
  'Bass Boost' => l10n.eqPresetBassBoost,
  'Treble Boost' => l10n.eqPresetTrebleBoost,
  'Vocal' => l10n.eqPresetVocal,
  'Rock' => l10n.eqPresetRock,
  'Pop' => l10n.eqPresetPop,
  'Electronic' => l10n.eqPresetElectronic,
  'Acoustic' => l10n.eqPresetAcoustic,
  'Custom' => l10n.eqPresetCustom,
  _ => presetId,
};

class PreferencesProvider extends ChangeNotifier {
  static const _keyStyle = 'preferred_style';
  static const _keyThemeMode = 'preferred_theme_mode';
  static const _keyAppLocaleTag = AppLocaleService.prefKeyAppLocaleTag;
  static const _keyContentRegionOverride =
      AppLocaleService.prefKeyContentRegionOverride;
  static const _keyAnimatedCanvas = 'animated_canvas_enabled';
  static const _keyAllowWriting = 'allow_writing';
  static const _keyAudioYouTubeEnabled = 'audio_youtube_enabled';
  static const _keyGaplessPlaybackEnabled = 'gapless_playback_enabled';
  static const _keyCrossfadeEnabled = 'crossfade_enabled';
  static const _keyCrossfadeDurationSeconds = 'crossfade_duration_seconds';
  static const _keyLyricsLrclibEnabled = 'lyrics_lrclib_enabled';
  static const _keyLyricsSpotifyEnabled = 'lyrics_spotify_enabled';
  static const _keyDisabledCartridgeIds = 'disabled_cartridge_ids';
  static const _keyFirstBootCompleted = 'first_boot_completed';
  static const _keyHandoffSecurityLevel = 'handoff_security_level';
  static const _keyTrustedDevices = 'handoff_trusted_devices';
  static const _keyDebugModeEnabled = 'debug_mode_enabled';
  static const _keyAutoRegisterLocalCartridges =
      'auto_register_local_cartridges';
  static const _keyBypassCartridgeMinVersion =
      'bypass_cartridge_min_version';
  static const _keyPausedBackgroundWidgetsEnabled =
      'paused_background_widgets_enabled';
  static const _keyBackgroundWidgetBehavior = 'background_widget_behavior';
  static const _keyThrottleFocusedPlaybackAnimations =
      'throttle_focused_playback_animations';
  static const _keyThrottledAnimationFps = 'throttled_animation_fps';
  static const _keyKeepPositionBetweenRestarts =
      'keep_position_between_restarts';
  static const _keyCartridgePriorityOrderPrefix =
      'cartridge_priority_order_';
  static const _keyYouTubeEngineOrder = 'youtube_engine_order';
  static const _keyDisabledYouTubeEngines = 'youtube_disabled_engines';
  static const _keyCartridgeRepositories = 'cartridge_repositories_v1';
  static const _keyPreferredAudioQuality = 'preferred_audio_quality';
  static const _keyLanConnectEnabled = 'lan_connect_enabled';
  static const _keyHandoffCartridgesEnabled = 'handoff_cartridges_enabled';
  static const _keyScrobblingEnabled = 'scrobbling_enabled';
  static const _keyDiscordPresenceEnabled = 'discord_presence_enabled';
  static const _keyUiScalePercent = 'ui_scale_percent';
  static const _keyEqualizerEnabled = 'equalizer_enabled';
  static const _keyEqualizerBands = 'equalizer_bands';
  static const _keyEqualizerPreset = 'equalizer_preset';
  static const _keyLoudnessNormalizationEnabled =
      'loudness_normalization_enabled';
  static const _keyPlaybackSpeed = 'playback_speed';
  static const _keyPreferredDJProvider = 'preferred_dj_provider';
  static const _keyAutoSkipDJVoice = 'auto_skip_dj_voice';

  static const bool _defaultEqualizerEnabled = false;
  static const String _defaultEqualizerPreset = 'Flat';
  static const bool _defaultLoudnessNormalizationEnabled = false;
  static const double _defaultPlaybackSpeed = 1.0;
  static const String _defaultPreferredDJProvider = 'auto';
  static const bool _defaultAutoSkipDJVoice = false;

  /// Preset gains (dB) matching the 5 standard bands:
  /// `[60, 230, 910, 3600, 14000]` Hz.
  static const Map<String, List<double>> equalizerPresets = {
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0],
    'Bass Boost': [6.0, 3.5, 0.0, 0.0, 0.0],
    'Treble Boost': [0.0, 0.0, 0.0, 3.5, 6.0],
    'Vocal': [-2.0, 1.0, 4.0, 2.5, -1.0],
    'Rock': [4.5, 2.0, -1.0, 2.5, 4.5],
    'Pop': [-1.0, 2.5, 4.0, 2.0, -0.5],
    'Electronic': [5.0, 2.0, -1.5, 3.0, 5.0],
    'Acoustic': [2.5, 1.0, 2.0, 3.0, 2.0],
  };

  static const List<String> equalizerPresetNames = [
    'Flat',
    'Bass Boost',
    'Treble Boost',
    'Vocal',
    'Rock',
    'Pop',
    'Electronic',
    'Acoustic',
    'Custom',
  ];

  static const bool _defaultAllowWriting = true;
  static const bool _defaultLanConnectEnabled = true;
  static const bool _defaultHandoffCartridgesEnabled = true;
  static const bool _defaultScrobblingEnabled = true;
  static const bool _defaultDiscordPresenceEnabled = true;
  static const AudioQuality _defaultPreferredAudioQuality = AudioQuality.auto;
  static const bool _defaultGaplessPlaybackEnabled = true;
  static const bool _defaultCrossfadeEnabled = false;
  static const double _defaultCrossfadeDurationSeconds = 3.0;
  static const bool _defaultKeepPositionBetweenRestarts = false;
  static const HandoffSecurityLevel _defaultHandoffSecurityLevel =
      HandoffSecurityLevel.keyExchange;
  static const List<PausedBackgroundWidget>
  _defaultPausedBackgroundWidgetsEnabled = PausedBackgroundWidget.values;
  static const BackgroundWidgetBehavior _defaultBackgroundWidgetBehavior =
      BackgroundWidgetBehavior.pause;
  static const bool _defaultThrottleFocusedPlaybackAnimations = true;
  static const int _defaultThrottledAnimationFps = 30;
  static const List<int> throttledAnimationFpsStops = [
    5,
    10,
    15,
    20,
    24,
    30,
    45,
    60,
  ];
  static const ThemeMode _defaultThemeMode = ThemeMode.dark;
  static const bool _defaultDebugModeEnabled = false;
  static const bool _defaultAutoRegisterLocalCartridges = false;
  static const bool _defaultBypassCartridgeMinVersion = false;

  AppStyle _style = AppStyle.platformDefault;
  AppStyle get style => _style;

  ThemeMode _themeMode = _defaultThemeMode;
  ThemeMode get themeMode => _themeMode;

  String? _appLocaleTag;
  String? get appLocaleTag => _appLocaleTag;

  String? _contentRegionOverride;
  String? get contentRegionOverride => _contentRegionOverride;

  bool _animatedCanvasEnabled = false;
  bool get animatedCanvasEnabled => _animatedCanvasEnabled;

  bool _allowWriting = _defaultAllowWriting;
  bool get allowWriting => _allowWriting;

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

  HandoffSecurityLevel _handoffSecurityLevel = _defaultHandoffSecurityLevel;
  HandoffSecurityLevel get handoffSecurityLevel => _handoffSecurityLevel;

  List<TrustedDevice> _trustedDevices = const <TrustedDevice>[];
  List<TrustedDevice> get trustedDevices => _trustedDevices;

  List<PausedBackgroundWidget> _pausedBackgroundWidgetsEnabled =
      List.unmodifiable(_defaultPausedBackgroundWidgetsEnabled);
  List<PausedBackgroundWidget> get pausedBackgroundWidgetsEnabled =>
      _pausedBackgroundWidgetsEnabled;

  BackgroundWidgetBehavior _backgroundWidgetBehavior =
      _defaultBackgroundWidgetBehavior;
  BackgroundWidgetBehavior get backgroundWidgetBehavior =>
      _backgroundWidgetBehavior;

  bool _throttleFocusedPlaybackAnimations =
      _defaultThrottleFocusedPlaybackAnimations;
  bool get throttleFocusedPlaybackAnimations =>
      _throttleFocusedPlaybackAnimations;

  int _throttledAnimationFps = _defaultThrottledAnimationFps;
  int get throttledAnimationFps => _throttledAnimationFps;

  /// Returns the effective FPS cap for [widget] when unfocused, or `null` if
  /// it should freeze (when checked + `pause`) or run uncapped (when unchecked).
  int? unfocusedThrottleFpsFor(PausedBackgroundWidget widget) {
    if (_backgroundWidgetBehavior != BackgroundWidgetBehavior.throttle) {
      return null;
    }
    return _pausedBackgroundWidgetsEnabled.contains(widget)
        ? _throttledAnimationFps
        : null;
  }

  /// Returns the effective FPS cap while focused, or `null` when uncapped.
  int? get focusedThrottleFps =>
      _throttleFocusedPlaybackAnimations ? _throttledAnimationFps : null;

  bool _debugModeEnabled = _defaultDebugModeEnabled;
  bool get debugModeEnabled => _debugModeEnabled;

  bool _autoRegisterLocalCartridges = _defaultAutoRegisterLocalCartridges;
  bool get autoRegisterLocalCartridges => _autoRegisterLocalCartridges;

  bool _bypassCartridgeMinVersion = _defaultBypassCartridgeMinVersion;
  bool get bypassCartridgeMinVersion => _bypassCartridgeMinVersion;

  void _syncBypassMinAppVersion() {
    AppVersionUtils.bypassMinAppVersion =
        _debugModeEnabled && _bypassCartridgeMinVersion;
  }

  bool _lanConnectEnabled = _defaultLanConnectEnabled;
  bool get lanConnectEnabled => _lanConnectEnabled;
  bool _handoffCartridgesEnabled = _defaultHandoffCartridgesEnabled;
  bool get handoffCartridgesEnabled => _handoffCartridgesEnabled;
  bool _scrobblingEnabled = _defaultScrobblingEnabled;
  bool get scrobblingEnabled => _scrobblingEnabled;

  bool _discordPresenceEnabled = _defaultDiscordPresenceEnabled;
  bool get discordPresenceEnabled => _discordPresenceEnabled;

  int _uiScalePercent = kDefaultUiScalePercent;
  int get uiScalePercent => _uiScalePercent;

  bool _equalizerEnabled = _defaultEqualizerEnabled;
  bool get equalizerEnabled => _equalizerEnabled;

  List<double> _equalizerBands = List<double>.unmodifiable(
    List<double>.filled(kEqualizerBandFrequencies.length, 0.0),
  );
  List<double> get equalizerBands => _equalizerBands;

  String _equalizerPreset = _defaultEqualizerPreset;
  String get equalizerPreset => _equalizerPreset;

  bool _loudnessNormalizationEnabled = _defaultLoudnessNormalizationEnabled;
  bool get loudnessNormalizationEnabled => _loudnessNormalizationEnabled;

  double _playbackSpeed = _defaultPlaybackSpeed;
  double get playbackSpeed => _playbackSpeed;

  String _preferredDJProvider = _defaultPreferredDJProvider;
  String get preferredDJProvider => _preferredDJProvider;

  bool _autoSkipDJVoice = _defaultAutoSkipDJVoice;
  bool get autoSkipDJVoice => _autoSkipDJVoice;

  bool _isLoaded = false;
  bool get isLoaded => _isLoaded;

  bool _firstBootCompleted = false;
  bool get isFirstBootCompleted => _firstBootCompleted;

  List<String> _disabledCartridgeIds = const <String>[];
  List<String> get disabledCartridgeIds => _disabledCartridgeIds;

  List<CartridgeRepository> _customRepositories = const <CartridgeRepository>[];
  List<CartridgeRepository> _cachedCartridgeRepositories = List.unmodifiable(
    const [CartridgeRepository.official],
  );
  List<CartridgeRepository> get cartridgeRepositories =>
      _cachedCartridgeRepositories;

  void _setCustomRepositories(List<CartridgeRepository> next) {
    _customRepositories = List.unmodifiable(next);
    _cachedCartridgeRepositories = List.unmodifiable([
      CartridgeRepository.official,
      ..._customRepositories,
    ]);
  }

  CartridgeRepository? getRepositoryById(String repoId) {
    if (repoId == CartridgeRepository.officialRepoId) {
      return CartridgeRepository.official;
    }
    for (final repo in _customRepositories) {
      if (repo.id == repoId) return repo;
    }
    return null;
  }

  bool isCartridgeEnabled(String id, {String? type}) {
    final lower = id.toLowerCase();
    if (type != null) {
      final scopedKey = '${type.toLowerCase()}:$lower';
      if (_disabledCartridgeIds.contains(scopedKey)) return false;
    }
    return !_disabledCartridgeIds.contains(lower);
  }

  PreferencesProvider() {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _style = AppStyle.fromStorage(prefs.getString(_keyStyle));
      _themeMode = _parseThemeMode(prefs.getString(_keyThemeMode));
      _appLocaleTag = WispLocaleInfo.normalizeAppLocaleTag(
        prefs.getString(_keyAppLocaleTag),
      );
      _contentRegionOverride = WispLocaleInfo.normalizeRegionOverride(
        prefs.getString(_keyContentRegionOverride),
      );
      AppLocaleService.instance.updateFromPreferences(
        appLocaleTag: _appLocaleTag,
        contentRegionOverride: _contentRegionOverride,
      );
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
      _autoRegisterLocalCartridges =
          prefs.getBool(_keyAutoRegisterLocalCartridges) ??
          _defaultAutoRegisterLocalCartridges;
      _bypassCartridgeMinVersion =
          prefs.getBool(_keyBypassCartridgeMinVersion) ??
          _defaultBypassCartridgeMinVersion;
      _syncBypassMinAppVersion();
      _lanConnectEnabled =
          prefs.getBool(_keyLanConnectEnabled) ?? _defaultLanConnectEnabled;
      _handoffCartridgesEnabled =
          prefs.getBool(_keyHandoffCartridgesEnabled) ??
          _defaultHandoffCartridgesEnabled;
      _scrobblingEnabled =
          prefs.getBool(_keyScrobblingEnabled) ?? _defaultScrobblingEnabled;
      _discordPresenceEnabled =
          prefs.getBool(_keyDiscordPresenceEnabled) ??
          _defaultDiscordPresenceEnabled;
      _uiScalePercent = normalizeUiScalePercent(
        prefs.getInt(_keyUiScalePercent),
      );
      _equalizerEnabled =
          prefs.getBool(_keyEqualizerEnabled) ?? _defaultEqualizerEnabled;
      _equalizerBands = List<double>.unmodifiable(
        _decodeEqualizerBands(prefs.getStringList(_keyEqualizerBands)),
      );
      _equalizerPreset =
          _normalizeEqualizerPreset(prefs.getString(_keyEqualizerPreset));
      _loudnessNormalizationEnabled =
          prefs.getBool(_keyLoudnessNormalizationEnabled) ??
          _defaultLoudnessNormalizationEnabled;
      _playbackSpeed = _clampPlaybackSpeed(
        prefs.getDouble(_keyPlaybackSpeed) ?? _defaultPlaybackSpeed,
      );
      _preferredDJProvider =
          _normalizeDJProvider(prefs.getString(_keyPreferredDJProvider));
      _autoSkipDJVoice =
          prefs.getBool(_keyAutoSkipDJVoice) ?? _defaultAutoSkipDJVoice;
      _trustedDevices = List.unmodifiable(
        _decodeTrustedDevices(prefs.getString(_keyTrustedDevices)),
      );
      final savedPausedWidgets = prefs.getStringList(
        _keyPausedBackgroundWidgetsEnabled,
      );
      if (savedPausedWidgets == null) {
        _pausedBackgroundWidgetsEnabled = List.unmodifiable(
          _defaultPausedBackgroundWidgetsEnabled,
        );
      } else {
        _pausedBackgroundWidgetsEnabled = savedPausedWidgets
            .expand(
              (name) => PausedBackgroundWidget.values.where(
                (widget) => widget.name == name,
              ),
            )
            .toList(growable: false);
      }
      final savedBehavior = prefs.getString(_keyBackgroundWidgetBehavior);
      _backgroundWidgetBehavior = BackgroundWidgetBehavior.values.firstWhere(
        (b) => b.name == savedBehavior,
        orElse: () => _defaultBackgroundWidgetBehavior,
      );
      _throttleFocusedPlaybackAnimations =
          prefs.getBool(_keyThrottleFocusedPlaybackAnimations) ??
          _defaultThrottleFocusedPlaybackAnimations;
      final savedFps = prefs.getInt(_keyThrottledAnimationFps);
      _throttledAnimationFps = (savedFps != null &&
              throttledAnimationFpsStops.contains(savedFps))
          ? savedFps
          : _defaultThrottledAnimationFps;
      ThrottledAnimationClock.instance.setFps(_throttledAnimationFps);
      _firstBootCompleted = prefs.getBool(_keyFirstBootCompleted) ?? false;
      final loadedDisabledIds = List<String>.from(
        prefs.getStringList(_keyDisabledCartridgeIds) ?? <String>[],
      );
      _setCustomRepositories(
        _decodeCartridgeRepositories(
          prefs.getString(_keyCartridgeRepositories),
        ),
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
              !loadedDisabledIds.contains(entry.value)) {
            loadedDisabledIds.add(entry.value);
          }
          await prefs.remove(entry.key);
          needsSave = true;
        }
      }
      _disabledCartridgeIds = List.unmodifiable(loadedDisabledIds);
      if (needsSave) {
        await prefs.setStringList(
          _keyDisabledCartridgeIds,
          _disabledCartridgeIds,
        );
      }
      for (final type in ['metadata', 'audio', 'lyrics', 'auth']) {
        final list = prefs.getStringList(
          '$_keyCartridgePriorityOrderPrefix$type',
        );
        if (list != null) {
          _cartridgeOrders[type] = List.unmodifiable(list);
        }
      }
      _youtubeEngineOrder = List.unmodifiable(
        prefs.getStringList(_keyYouTubeEngineOrder) ?? const <String>[],
      );
      _disabledYouTubeEngines = List.unmodifiable(
        prefs.getStringList(_keyDisabledYouTubeEngines) ?? const <String>[],
      );
      _isLoaded = true;
      notifyListeners();
    } catch (_) {
      // Ignore load errors; keep default
      _isLoaded = true;
      notifyListeners();
    }
  }

  final Map<String, List<String>> _cartridgeOrders = {};
  List<String> _youtubeEngineOrder = const [];
  List<String> _disabledYouTubeEngines = const [];

  List<String> get youtubeEngineOrder => _youtubeEngineOrder;
  List<String> get disabledYouTubeEngines => _disabledYouTubeEngines;

  bool isYouTubeEngineEnabled(String engineName) {
    return !_disabledYouTubeEngines.contains(engineName);
  }

  Future<void> setYouTubeEngineOrder(List<String> order) async {
    _youtubeEngineOrder = List.unmodifiable(order);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyYouTubeEngineOrder, order);
    } catch (_) {}
  }

  Future<void> resetYouTubeEngineOrder() async {
    _youtubeEngineOrder = const [];
    _disabledYouTubeEngines = const [];
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyYouTubeEngineOrder);
      await prefs.remove(_keyDisabledYouTubeEngines);
    } catch (_) {}
  }

  Future<void> setYouTubeEngineEnabled(String engineName, bool enabled) async {
    final updated = List<String>.from(_disabledYouTubeEngines);
    if (enabled) {
      updated.remove(engineName);
    } else if (!updated.contains(engineName)) {
      updated.add(engineName);
    }
    _disabledYouTubeEngines = List.unmodifiable(updated);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyDisabledYouTubeEngines, updated);
    } catch (_) {}
  }

  static Future<List<String>> getYouTubeEngineOrderStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_keyYouTubeEngineOrder) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<String>> getDisabledYouTubeEnginesStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_keyDisabledYouTubeEngines) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  List<String> getCartridgeOrder(String type) {
    final list = _cartridgeOrders[type.toLowerCase()];
    if (list != null) return list;
    return const [];
  }

  Future<void> setCartridgeOrder(String type, List<String> order) async {
    final key = type.toLowerCase();
    _cartridgeOrders[key] = List.unmodifiable(order);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('$_keyCartridgePriorityOrderPrefix$key', order);
    } catch (_) {}
  }

  Future<void> resetCartridgeOrder(String type) async {
    final key = type.toLowerCase();
    _cartridgeOrders.remove(key);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_keyCartridgePriorityOrderPrefix$key');
    } catch (_) {}
  }

  static Future<List<String>> getCartridgeOrderStatic(String type) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(
            '$_keyCartridgePriorityOrderPrefix${type.toLowerCase()}',
          ) ??
          const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<String>> getDisabledCartridgeIdsStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_keyDisabledCartridgeIds) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> isCartridgeEnabledStatic(
    String id, {
    String? type,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final disabled =
        prefs.getStringList(_keyDisabledCartridgeIds) ?? <String>[];
    final lower = id.toLowerCase();
    if (type != null) {
      final scopedKey = '${type.toLowerCase()}:$lower';
      if (disabled.contains(scopedKey)) return false;
    }
    return !disabled.contains(lower);
  }

  static Future<List<CartridgeRepository>>
  getCartridgeRepositoriesStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final custom = _decodeCartridgeRepositories(
        prefs.getString(_keyCartridgeRepositories),
      );
      return [CartridgeRepository.official, ...custom];
    } catch (_) {
      return const [CartridgeRepository.official];
    }
  }

  Future<bool> addCartridgeRepository(CartridgeRepository repo) async {
    if (repo.isOfficial ||
        repo.id == CartridgeRepository.officialRepoId ||
        _customRepositories.any((r) => r.id == repo.id)) {
      return false;
    }
    _setCustomRepositories([..._customRepositories, repo]);
    notifyListeners();
    await _saveCartridgeRepositories();
    return true;
  }

  Future<bool> removeCartridgeRepository(String repoId) async {
    if (repoId == CartridgeRepository.officialRepoId) return false;
    final next = _customRepositories.where((r) => r.id != repoId).toList();
    if (next.length == _customRepositories.length) return false;
    _setCustomRepositories(next);
    notifyListeners();
    await _saveCartridgeRepositories();
    return true;
  }

  Future<void> setCartridgeRepositoryEnabled(
    String repoId,
    bool enabled,
  ) async {
    if (repoId == CartridgeRepository.officialRepoId) return;
    _setCustomRepositories([
      for (final repo in _customRepositories)
        if (repo.id == repoId) repo.copyWith(isEnabled: enabled) else repo,
    ]);
    notifyListeners();
    await _saveCartridgeRepositories();
  }

  Future<void> setCartridgeRepositoryTrusted(
    String repoId,
    bool trusted,
  ) async {
    if (repoId == CartridgeRepository.officialRepoId) return;
    _setCustomRepositories([
      for (final repo in _customRepositories)
        if (repo.id == repoId) repo.copyWith(isTrusted: trusted) else repo,
    ]);
    notifyListeners();
    await _saveCartridgeRepositories();
  }

  Future<void> updateCartridgeRepositoryMetadata(
    String repoId, {
    String? name,
    String? description,
  }) async {
    if (repoId == CartridgeRepository.officialRepoId) return;
    var changed = false;
    final updated = <CartridgeRepository>[];
    for (final repo in _customRepositories) {
      if (repo.id == repoId) {
        final nextName = (name != null && name.trim().isNotEmpty)
            ? name.trim()
            : repo.name;
        final nextDesc = (description != null && description.trim().isNotEmpty)
            ? description.trim()
            : repo.description;
        if (nextName != repo.name || nextDesc != repo.description) {
          changed = true;
          updated.add(repo.copyWith(name: nextName, description: nextDesc));
        } else {
          updated.add(repo);
        }
      } else {
        updated.add(repo);
      }
    }
    if (!changed) return;
    _setCustomRepositories(updated);
    notifyListeners();
    await _saveCartridgeRepositories();
  }

  Future<void> _saveCartridgeRepositories() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyCartridgeRepositories,
        json.encode(_customRepositories.map((r) => r.toJson()).toList()),
      );
    } catch (_) {}
  }

  static List<CartridgeRepository> _decodeCartridgeRepositories(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => CartridgeRepository.fromJson(m.cast<String, dynamic>()))
          .where((r) => r.id.isNotEmpty && !r.isOfficial)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> isFirstBootCompletedStatic() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyFirstBootCompleted) ?? false;
  }

  static Future<bool> isWritingAllowed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAllowWriting) ?? _defaultAllowWriting;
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

  static Future<bool> isEqualizerEnabledStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyEqualizerEnabled) ?? _defaultEqualizerEnabled;
    } catch (_) {
      return _defaultEqualizerEnabled;
    }
  }

  static Future<List<double>> getEqualizerBandsStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _decodeEqualizerBands(prefs.getStringList(_keyEqualizerBands));
    } catch (_) {
      return List<double>.filled(kEqualizerBandFrequencies.length, 0.0);
    }
  }

  static Future<bool> isLoudnessNormalizationEnabledStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyLoudnessNormalizationEnabled) ??
          _defaultLoudnessNormalizationEnabled;
    } catch (_) {
      return _defaultLoudnessNormalizationEnabled;
    }
  }

  static Future<double> getPlaybackSpeedStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _clampPlaybackSpeed(
        prefs.getDouble(_keyPlaybackSpeed) ?? _defaultPlaybackSpeed,
      );
    } catch (_) {
      return _defaultPlaybackSpeed;
    }
  }

  static Future<String> getPreferredDJProviderStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _normalizeDJProvider(prefs.getString(_keyPreferredDJProvider));
    } catch (_) {
      return _defaultPreferredDJProvider;
    }
  }

  static Future<bool> isAutoSkipDJVoiceEnabledStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyAutoSkipDJVoice) ?? _defaultAutoSkipDJVoice;
    } catch (_) {
      return _defaultAutoSkipDJVoice;
    }
  }

  static String _normalizeDJProvider(String? raw) {
    final trimmed = raw?.trim().toLowerCase() ?? '';
    return trimmed.isEmpty ? _defaultPreferredDJProvider : trimmed;
  }

  static List<double> _decodeEqualizerBands(List<String>? raw) {
    if (raw == null || raw.isEmpty) {
      return List<double>.filled(kEqualizerBandFrequencies.length, 0.0);
    }
    final parsed = raw
        .map((s) => double.tryParse(s) ?? 0.0)
        .toList(growable: false);
    return normalizeEqualizerBands(parsed);
  }

  static String _normalizeEqualizerPreset(String? raw) {
    if (raw != null && equalizerPresetNames.contains(raw)) return raw;
    return _defaultEqualizerPreset;
  }

  static double _clampPlaybackSpeed(double speed) {
    if (!speed.isFinite) return _defaultPlaybackSpeed;
    return speed.clamp(kMinPlaybackRate, kMaxPlaybackRate).toDouble();
  }

  Future<void> _syncCartridgeMinVersionBypass(bool bypassActive) async {
    if (bypassActive) {
      await AuthSourceManager.instance.syncMinVersionBypass();
      await Future.wait([
        AudioSourceManager.instance.syncMinVersionBypass(),
        MetadataSourceManager.instance.syncMinVersionBypass(),
        LyricsSourceManager.instance.syncMinVersionBypass(),
      ]);
    } else {
      await Future.wait([
        AudioSourceManager.instance.syncMinVersionBypass(),
        MetadataSourceManager.instance.syncMinVersionBypass(),
        LyricsSourceManager.instance.syncMinVersionBypass(),
      ]);
      await AuthSourceManager.instance.syncMinVersionBypass();
    }
  }

  Future<bool> setDebugModeEnabled(bool enabled) async {
    if (enabled == _debugModeEnabled) return false;
    final wasBypassActive = AppVersionUtils.bypassMinAppVersion;
    _debugModeEnabled = enabled;
    _syncBypassMinAppVersion();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyDebugModeEnabled, enabled);
      if (wasBypassActive != AppVersionUtils.bypassMinAppVersion) {
        await _syncCartridgeMinVersionBypass(AppVersionUtils.bypassMinAppVersion);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isBypassCartridgeMinVersionEnabledStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final debugEnabled =
          prefs.getBool(_keyDebugModeEnabled) ?? _defaultDebugModeEnabled;
      if (!debugEnabled) {
        AppVersionUtils.bypassMinAppVersion = false;
        return false;
      }
      final bypass =
          prefs.getBool(_keyBypassCartridgeMinVersion) ??
          _defaultBypassCartridgeMinVersion;
      AppVersionUtils.bypassMinAppVersion = bypass;
      return bypass;
    } catch (_) {
      AppVersionUtils.bypassMinAppVersion = false;
      return false;
    }
  }

  Future<bool> setBypassCartridgeMinVersion(bool enabled) async {
    if (enabled == _bypassCartridgeMinVersion) return false;
    _bypassCartridgeMinVersion = enabled;
    _syncBypassMinAppVersion();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyBypassCartridgeMinVersion, enabled);
      await _syncCartridgeMinVersionBypass(AppVersionUtils.bypassMinAppVersion);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isAutoRegisterLocalCartridgesEnabledStatic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyAutoRegisterLocalCartridges) ??
          _defaultAutoRegisterLocalCartridges;
    } catch (_) {
      return _defaultAutoRegisterLocalCartridges;
    }
  }

  Future<bool> setAutoRegisterLocalCartridges(bool enabled) async {
    if (enabled == _autoRegisterLocalCartridges) return false;
    _autoRegisterLocalCartridges = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyAutoRegisterLocalCartridges, enabled);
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
    _pausedBackgroundWidgetsEnabled = List.unmodifiable(widgets);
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

  Future<void> setBackgroundWidgetBehavior(
    BackgroundWidgetBehavior behavior,
  ) async {
    if (behavior == _backgroundWidgetBehavior) return;
    _backgroundWidgetBehavior = behavior;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyBackgroundWidgetBehavior, behavior.name);
    } catch (_) {
      // Ignore save errors
    }
  }

  Future<void> setThrottleFocusedPlaybackAnimations(bool enabled) async {
    if (enabled == _throttleFocusedPlaybackAnimations) return;
    _throttleFocusedPlaybackAnimations = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyThrottleFocusedPlaybackAnimations, enabled);
    } catch (_) {
      // Ignore save errors
    }
  }

  Future<void> setThrottledAnimationFps(int fps) async {
    final normalized = _snapToFpsStop(fps);
    if (normalized == _throttledAnimationFps) return;
    _throttledAnimationFps = normalized;
    ThrottledAnimationClock.instance.setFps(normalized);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keyThrottledAnimationFps, normalized);
    } catch (_) {
      // Ignore save errors
    }
  }

  static int _snapToFpsStop(int fps) {
    var best = throttledAnimationFpsStops.first;
    var bestDist = (fps - best).abs();
    for (final stop in throttledAnimationFpsStops) {
      final dist = (fps - stop).abs();
      if (dist < bestDist) {
        best = stop;
        bestDist = dist;
      }
    }
    return best;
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

  Future<void> setHandoffCartridgesEnabled(bool enabled) async {
    if (enabled == _handoffCartridgesEnabled) return;
    _handoffCartridgesEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyHandoffCartridgesEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setScrobblingEnabled(bool enabled) async {
    if (enabled == _scrobblingEnabled) return;
    _scrobblingEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyScrobblingEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setDiscordPresenceEnabled(bool enabled) async {
    if (enabled == _discordPresenceEnabled) return;
    _discordPresenceEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyDiscordPresenceEnabled, enabled);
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

  Future<void> setEqualizerEnabled(bool enabled) async {
    if (enabled == _equalizerEnabled) return;
    _equalizerEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyEqualizerEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setEqualizerBands(List<double> bands, {String? preset}) async {
    final normalized = List<double>.unmodifiable(
      normalizeEqualizerBands(bands),
    );
    final nextPreset = preset != null
        ? _normalizeEqualizerPreset(preset)
        : _matchingEqualizerPreset(normalized);
    var changed = nextPreset != _equalizerPreset;
    if (!changed) {
      for (var i = 0; i < normalized.length; i++) {
        if (normalized[i] != _equalizerBands[i]) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;
    _equalizerBands = normalized;
    _equalizerPreset = nextPreset;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _keyEqualizerBands,
        normalized
            .map((v) => v.clamp(kEqualizerMinGainDb, kEqualizerMaxGainDb).toStringAsFixed(2))
            .toList(growable: false),
      );
      await prefs.setString(_keyEqualizerPreset, nextPreset);
    } catch (_) {}
  }

  Future<void> setEqualizerPreset(String preset) async {
    final normalizedPreset = _normalizeEqualizerPreset(preset);
    final values = equalizerPresets[normalizedPreset];
    if (values != null) {
      await setEqualizerBands(values, preset: normalizedPreset);
    } else if (normalizedPreset != _equalizerPreset) {
      _equalizerPreset = normalizedPreset;
      notifyListeners();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyEqualizerPreset, normalizedPreset);
      } catch (_) {}
    }
  }

  static String _matchingEqualizerPreset(List<double> bands) {
    for (final entry in equalizerPresets.entries) {
      var matches = true;
      for (var i = 0; i < entry.value.length; i++) {
        if ((bands[i] - entry.value[i]).abs() > 0.05) {
          matches = false;
          break;
        }
      }
      if (matches) return entry.key;
    }
    return 'Custom';
  }

  Future<void> setLoudnessNormalizationEnabled(bool enabled) async {
    if (enabled == _loudnessNormalizationEnabled) return;
    _loudnessNormalizationEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyLoudnessNormalizationEnabled, enabled);
    } catch (_) {}
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final normalized = _clampPlaybackSpeed(speed);
    if (normalized == _playbackSpeed) return;
    _playbackSpeed = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyPlaybackSpeed, normalized);
    } catch (_) {}
  }

  Future<void> setPreferredDJProvider(String providerId) async {
    final normalized = _normalizeDJProvider(providerId);
    if (normalized == _preferredDJProvider) return;
    _preferredDJProvider = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyPreferredDJProvider, normalized);
    } catch (_) {}
  }

  Future<void> setAutoSkipDJVoice(bool enabled) async {
    if (enabled == _autoSkipDJVoice) return;
    _autoSkipDJVoice = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyAutoSkipDJVoice, enabled);
    } catch (_) {}
  }

  Future<void> setAppLocaleTag(String? tag) async {
    final normalized = WispLocaleInfo.normalizeAppLocaleTag(tag);
    if (normalized == _appLocaleTag) return;
    _appLocaleTag = normalized;
    AppLocaleService.instance.updateFromPreferences(
      appLocaleTag: _appLocaleTag,
      contentRegionOverride: _contentRegionOverride,
    );
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized == null) {
        await prefs.remove(_keyAppLocaleTag);
      } else {
        await prefs.setString(_keyAppLocaleTag, normalized);
      }
    } catch (_) {}
  }

  Future<void> setContentRegionOverride(String? region) async {
    final normalized = WispLocaleInfo.normalizeRegionOverride(region);
    if (normalized == _contentRegionOverride) return;
    _contentRegionOverride = normalized;
    AppLocaleService.instance.updateFromPreferences(
      appLocaleTag: _appLocaleTag,
      contentRegionOverride: _contentRegionOverride,
    );
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized == null) {
        await prefs.remove(_keyContentRegionOverride);
      } else {
        await prefs.setString(_keyContentRegionOverride, normalized);
      }
    } catch (_) {}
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

  Future<void> setCartridgeEnabled(String id, bool enabled, {String? type}) async {
    final lower = id.toLowerCase();
    final scopedKey = type != null ? '${type.toLowerCase()}:$lower' : null;
    final updated = List<String>.from(_disabledCartridgeIds);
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
    _disabledCartridgeIds = List.unmodifiable(updated);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyDisabledCartridgeIds, updated);
    } catch (_) {}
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
    _trustedDevices = List.unmodifiable(devices);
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
    if (existing.isEmpty) {
      return;
    }
    await upsertTrustedDevice(
      existing.first.copyWith(
        name: name,
        platform: platform,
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

// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/l10n/app_localizations.dart';

import 'wisp_locale_info.dart';

/// Central singleton managing wisp's resolved UI locale, content region/market,
/// RFC 9110 `Accept-Language` header, and canonical IANA timezone ID.
class AppLocaleService {
  AppLocaleService._();

  static final AppLocaleService instance = AppLocaleService._();

  static const String prefKeyAppLocaleTag = 'app_locale_tag';
  static const String prefKeyContentRegionOverride = 'content_region_override';
  static const String prefKeyLastContentLocaleSignature =
      'last_content_locale_signature';

  /// Locales registered on `MaterialApp.router`.
  ///
  /// Both `Locale('pt', 'PT')` and `Locale('pt')` are listed so Flutter's
  /// built-in Material/Cupertino delegates resolve to European Portuguese
  /// (`pt_PT`) while keeping base `pt` fallback intact.
  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('pt', 'PT'),
    Locale('pt'),
  ];

  final ValueNotifier<WispLocaleInfo> _notifier =
      ValueNotifier<WispLocaleInfo>(WispLocaleInfo.fallback);
  final StreamController<WispLocaleInfo> _changeController =
      StreamController<WispLocaleInfo>.broadcast();

  String? _appLocaleTag;
  String? _contentRegionOverride;
  String _timezone = 'UTC';
  List<Locale>? _systemLocalesOverride;
  bool _initialized = false;

  ValueListenable<WispLocaleInfo> get listenable => _notifier;
  WispLocaleInfo get current => _notifier.value;
  Stream<WispLocaleInfo> get onLocaleChanged => _changeController.stream;

  String? get appLocaleTag => _appLocaleTag;
  String? get contentRegionOverride => _contentRegionOverride;
  String get timezone => _timezone;

  /// Returns an [AppLocalizations] instance for non-`BuildContext` code
  /// (services, audio handler, Discord RPC, notifications).
  AppLocalizations get l10n => lookupAppLocalizations(current.uiLocale);

  /// Initializes timezone detection and loads saved locale preferences before
  /// cartridges or UI views start making localized requests.
  Future<void> initialize({
    String? appLocaleTag,
    String? contentRegionOverride,
    List<Locale>? systemLocalesOverride,
    Future<String> Function()? timezoneLoader,
  }) async {
    _systemLocalesOverride = systemLocalesOverride;
    _timezone = await _loadIanaTimezone(timezoneLoader: timezoneLoader);
    try {
      await Future.wait([
        initializeDateFormatting('en'),
        initializeDateFormatting('en_US'),
        initializeDateFormatting('pt'),
        initializeDateFormatting('pt_PT'),
      ]);
    } catch (e) {
      logger.d('[AppLocaleService] Date formatting init warning: $e');
    }

    String? loadedLocale = appLocaleTag;
    String? loadedRegion = contentRegionOverride;
    if (loadedLocale == null || loadedRegion == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        loadedLocale ??= prefs.getString(prefKeyAppLocaleTag);
        loadedRegion ??= prefs.getString(prefKeyContentRegionOverride);
      } catch (e) {
        logger.d('[AppLocaleService] Failed to read saved locale prefs: $e');
      }
    }

    _appLocaleTag = WispLocaleInfo.normalizeAppLocaleTag(loadedLocale);
    _contentRegionOverride =
        WispLocaleInfo.normalizeRegionOverride(loadedRegion);
    _initialized = true;
    _applyResolved(emitIfChanged: true);
  }

  /// Updates the active locale snapshot when user preferences change.
  void updateFromPreferences({
    String? appLocaleTag,
    String? contentRegionOverride,
    List<Locale>? systemLocalesOverride,
  }) {
    _appLocaleTag = WispLocaleInfo.normalizeAppLocaleTag(appLocaleTag);
    _contentRegionOverride =
        WispLocaleInfo.normalizeRegionOverride(contentRegionOverride);
    if (systemLocalesOverride != null) {
      _systemLocalesOverride = systemLocalesOverride;
    }
    _applyResolved(emitIfChanged: true);
  }

  /// Handles live OS locale changes (`WidgetsBindingObserver.didChangeLocales`).
  void handleSystemLocalesChanged(List<Locale>? locales) {
    if (locales != null) {
      _systemLocalesOverride = locales;
    } else {
      _systemLocalesOverride = null;
    }
    _applyResolved(emitIfChanged: true);
  }

  /// Updates the cached IANA timezone (primarily useful for testing).
  @visibleForTesting
  void setTimezoneForTesting(String timezone) {
    _timezone = _sanitizeTimezone(timezone);
    _applyResolved(emitIfChanged: true);
  }

  /// Resets in-memory state for isolated unit tests.
  @visibleForTesting
  void resetForTesting() {
    _appLocaleTag = null;
    _contentRegionOverride = null;
    _timezone = 'UTC';
    _systemLocalesOverride = null;
    _initialized = false;
    _notifier.value = WispLocaleInfo.fallback;
    Intl.defaultLocale = 'en_US';
  }

  /// Checks whether the persisted content locale signature changed since the
  /// previous run/update, updates the stored signature, and returns `true` when
  /// localized metadata caches should be invalidated.
  Future<bool> consumeContentLocaleChangeFlag({
    String? currentSignature,
  }) async {
    final next = currentSignature ?? current.contentLocaleSignature;
    try {
      final prefs = await SharedPreferences.getInstance();
      final prev = prefs.getString(prefKeyLastContentLocaleSignature);
      if (prev == next) return false;
      await prefs.setString(prefKeyLastContentLocaleSignature, next);
      // On first ever run (no previous signature saved), don't treat it as a switch.
      return prev != null && prev.isNotEmpty;
    } catch (e) {
      logger.d('[AppLocaleService] Failed to sync locale signature: $e');
      return false;
    }
  }

  /// Detects which system locale label matches the OS preference for display
  /// in `"System default (<language>)"`.
  String detectedSystemLanguageEndonym({List<Locale>? systemLocales}) {
    final locales =
        systemLocales ??
        _systemLocalesOverride ??
        PlatformDispatcher.instance.locales;
    for (final loc in locales) {
      final lang = loc.languageCode.toLowerCase();
      if (lang == 'pt') return 'Português (Portugal)';
      if (lang == 'en') return 'English';
    }
    return 'English';
  }

  void _applyResolved({required bool emitIfChanged}) {
    final systemLocales =
        _systemLocalesOverride ?? PlatformDispatcher.instance.locales;
    final resolved = WispLocaleInfo.resolve(
      appLocaleTag: _appLocaleTag,
      contentRegionOverride: _contentRegionOverride,
      systemLocales: systemLocales,
      timezone: _timezone,
    );
    final changed = resolved != _notifier.value;
    Intl.defaultLocale = resolved.tag.replaceAll('-', '_');
    if (changed || !_initialized) {
      _notifier.value = resolved;
      if (changed && emitIfChanged && !_changeController.isClosed) {
        _changeController.add(resolved);
      }
    }
  }

  Future<String> _loadIanaTimezone({
    Future<String> Function()? timezoneLoader,
  }) async {
    try {
      final raw = timezoneLoader != null
          ? await timezoneLoader()
          : (await FlutterTimezone.getLocalTimezone()).identifier;
      return _sanitizeTimezone(raw);
    } catch (e) {
      logger.d('[AppLocaleService] Timezone lookup failed, using UTC: $e');
      return 'UTC';
    }
  }

  static String _sanitizeTimezone(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return 'UTC';
    if (trimmed == 'UTC' || trimmed == 'GMT' || trimmed.contains('/')) {
      return trimmed == 'GMT' ? 'UTC' : trimmed;
    }
    return 'UTC';
  }
}

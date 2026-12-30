// Copyright © 2026 wizeshi

library;

import 'dart:ui' show Locale;

/// Describes a selectable app UI language option.
class WispLanguageOption {
  final String tag;
  final String endonym;

  const WispLanguageOption({
    required this.tag,
    required this.endonym,
  });
}

/// Describes a selectable ISO 3166-1 alpha-2 content region / market option.
class WispRegionOption {
  final String code;
  final String name;

  const WispRegionOption({
    required this.code,
    required this.name,
  });
}

/// Immutable localization snapshot shared across Flutter UI, non-UI services,
/// formatters, and the sandboxed JavaScript cartridge runtime (`wisp.locale`).
class WispLocaleInfo {
  final Locale uiLocale;
  final String tag;
  final String language;
  final String region;
  final String market;
  final String timezone;
  final String acceptLanguage;
  final String systemTag;
  final bool isRtl;

  const WispLocaleInfo({
    required this.uiLocale,
    required this.tag,
    required this.language,
    required this.region,
    required this.market,
    required this.timezone,
    required this.acceptLanguage,
    required this.systemTag,
    this.isRtl = false,
  });

  /// Stable signature representing locale/market fields that affect remote
  /// metadata responses and cache validity.
  String get contentLocaleSignature => '$tag|$market';

  /// Default fallback snapshot used before async initialization finishes.
  static const WispLocaleInfo fallback = WispLocaleInfo(
    uiLocale: Locale('en'),
    tag: 'en-US',
    language: 'en',
    region: 'US',
    market: '',
    timezone: 'UTC',
    acceptLanguage: 'en-US,en;q=0.9',
    systemTag: 'en-US',
    isRtl: false,
  );

  /// Supported UI language choices shown using endonyms so users can always
  /// recognize their native language.
  static const List<WispLanguageOption> supportedLanguageOptions = [
    WispLanguageOption(tag: 'en', endonym: 'English'),
    WispLanguageOption(tag: 'pt-PT', endonym: 'Português (Portugal)'),
  ];

  /// Curated ISO 3166-1 alpha-2 content region / market overrides.
  static const List<WispRegionOption> contentRegionOptions = [
    WispRegionOption(code: 'AR', name: 'Argentina'),
    WispRegionOption(code: 'AU', name: 'Australia'),
    WispRegionOption(code: 'AT', name: 'Austria'),
    WispRegionOption(code: 'BE', name: 'Belgium'),
    WispRegionOption(code: 'BR', name: 'Brazil'),
    WispRegionOption(code: 'CA', name: 'Canada'),
    WispRegionOption(code: 'DK', name: 'Denmark'),
    WispRegionOption(code: 'FI', name: 'Finland'),
    WispRegionOption(code: 'FR', name: 'France'),
    WispRegionOption(code: 'DE', name: 'Germany'),
    WispRegionOption(code: 'IN', name: 'India'),
    WispRegionOption(code: 'IE', name: 'Ireland'),
    WispRegionOption(code: 'IT', name: 'Italy'),
    WispRegionOption(code: 'JP', name: 'Japan'),
    WispRegionOption(code: 'MX', name: 'Mexico'),
    WispRegionOption(code: 'NL', name: 'Netherlands'),
    WispRegionOption(code: 'NO', name: 'Norway'),
    WispRegionOption(code: 'PL', name: 'Poland'),
    WispRegionOption(code: 'PT', name: 'Portugal'),
    WispRegionOption(code: 'KR', name: 'South Korea'),
    WispRegionOption(code: 'ES', name: 'Spain'),
    WispRegionOption(code: 'SE', name: 'Sweden'),
    WispRegionOption(code: 'CH', name: 'Switzerland'),
    WispRegionOption(code: 'GB', name: 'United Kingdom'),
    WispRegionOption(code: 'US', name: 'United States'),
  ];

  static final RegExp _isoRegionRegex = RegExp(r'^[A-Z]{2}$');
  static const Set<String> _rtlLanguages = {
    'ar',
    'fa',
    'he',
    'ur',
    'ps',
    'yi',
  };

  /// Normalizes a persisted UI locale tag (`'system'` / empty -> `null`).
  static String? normalizeAppLocaleTag(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase().replaceAll('_', '-');
    if (lower == 'system' || lower == 'auto' || lower == 'default') {
      return null;
    }
    if (lower == 'pt' || lower.startsWith('pt-')) {
      return 'pt-PT';
    }
    if (lower == 'en' || lower.startsWith('en-')) {
      return 'en';
    }
    return null;
  }

  /// Normalizes a persisted ISO 3166-1 alpha-2 region override (`'auto'` / empty -> `null`).
  static String? normalizeRegionOverride(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower == 'auto' || lower == 'automatic' || lower == 'system') {
      return null;
    }
    final upper = trimmed.toUpperCase();
    return _isoRegionRegex.hasMatch(upper) ? upper : null;
  }

  /// Formats a [Locale] as a BCP-47 tag (e.g. `pt-PT`, `en-GB`, `en`).
  static String localeToBcp47(Locale locale) {
    final lang = locale.languageCode.trim().toLowerCase();
    final script = locale.scriptCode?.trim();
    final country = locale.countryCode?.trim().toUpperCase();
    final parts = <String>[
      if (lang.isNotEmpty) lang,
      if (script != null && script.isNotEmpty) script,
      if (country != null && country.isNotEmpty) country,
    ];
    return parts.isEmpty ? 'en' : parts.join('-');
  }

  /// Returns the endonym for a supported language tag (`'en'`, `'pt-PT'`).
  static String endonymForLocale(Locale locale) {
    final lang = locale.languageCode.toLowerCase();
    if (lang == 'pt') return 'Português (Portugal)';
    return 'English';
  }

  /// Returns the human-readable name for a region code, or the code itself.
  static String regionNameForCode(String code) {
    final upper = code.trim().toUpperCase();
    for (final option in contentRegionOptions) {
      if (option.code == upper) return option.name;
    }
    return upper;
  }

  /// Builds an RFC 9110 `Accept-Language` header value for [tag] and [language].
  static String buildAcceptLanguage({
    required String tag,
    required String language,
  }) {
    final cleanLang = language.trim().toLowerCase();
    final cleanTag = tag.trim();
    if (cleanLang.isEmpty) return 'en-US,en;q=0.9';
    if (cleanLang == 'pt') {
      final primary = cleanTag.isNotEmpty ? cleanTag : 'pt-PT';
      return primary.toLowerCase() == 'pt'
          ? 'pt-PT,pt;q=0.9,en;q=0.5'
          : '$primary,pt;q=0.9,en;q=0.5';
    }
    if (cleanTag.toLowerCase() == cleanLang) {
      return cleanLang == 'en' ? 'en-US,en;q=0.9' : '$cleanLang,en;q=0.5';
    }
    if (cleanLang == 'en') {
      return '$cleanTag,en;q=0.9';
    }
    return '$cleanTag,$cleanLang;q=0.9,en;q=0.5';
  }

  /// Resolves the effective [WispLocaleInfo] deterministically from user
  /// preferences, OS locales, and detected IANA timezone.
  factory WispLocaleInfo.resolve({
    required String? appLocaleTag,
    required String? contentRegionOverride,
    required List<Locale> systemLocales,
    required String timezone,
  }) {
    final normalizedPref = normalizeAppLocaleTag(appLocaleTag);
    final market = normalizeRegionOverride(contentRegionOverride) ?? '';
    final primarySystem = systemLocales.isNotEmpty
        ? systemLocales.first
        : const Locale('en', 'US');
    final systemTag = localeToBcp47(primarySystem);

    final Locale uiLocale;
    if (normalizedPref == 'pt-PT') {
      uiLocale = const Locale('pt', 'PT');
    } else if (normalizedPref == 'en') {
      uiLocale = const Locale('en');
    } else {
      Locale matched = const Locale('en');
      for (final loc in systemLocales) {
        final lang = loc.languageCode.toLowerCase();
        if (lang == 'pt') {
          matched = const Locale('pt', 'PT');
          break;
        }
        if (lang == 'en') {
          matched = const Locale('en');
          break;
        }
      }
      uiLocale = matched;
    }

    final language = uiLocale.languageCode.toLowerCase();
    final uiCountry = uiLocale.countryCode?.trim().toUpperCase() ?? '';
    final systemCountry = primarySystem.countryCode?.trim().toUpperCase() ?? '';

    final String tag;
    if (language == 'pt') {
      tag = 'pt-PT';
    } else if (language == 'en') {
      if (primarySystem.languageCode.toLowerCase() == 'en' &&
          _isoRegionRegex.hasMatch(systemCountry)) {
        tag = 'en-$systemCountry';
      } else {
        tag = 'en-US';
      }
    } else {
      tag = localeToBcp47(uiLocale);
    }

    final String region;
    if (market.isNotEmpty) {
      region = market;
    } else if (_isoRegionRegex.hasMatch(uiCountry)) {
      region = uiCountry;
    } else if (_isoRegionRegex.hasMatch(systemCountry)) {
      region = systemCountry;
    } else {
      region = '';
    }

    final cleanTz = timezone.trim().isNotEmpty ? timezone.trim() : 'UTC';
    final acceptLanguage = buildAcceptLanguage(tag: tag, language: language);

    return WispLocaleInfo(
      uiLocale: uiLocale,
      tag: tag,
      language: language,
      region: region,
      market: market,
      timezone: cleanTz,
      acceptLanguage: acceptLanguage,
      systemTag: systemTag,
      isRtl: _rtlLanguages.contains(language),
    );
  }

  /// Serializes this snapshot for injection into `globalThis.__wisp_locale`.
  Map<String, dynamic> toJsJson() => {
    'tag': tag,
    'language': language,
    'region': region,
    'market': market,
    'timezone': timezone,
    'acceptLanguage': acceptLanguage,
    'systemTag': systemTag,
    'isRtl': isRtl,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WispLocaleInfo &&
        other.uiLocale == uiLocale &&
        other.tag == tag &&
        other.language == language &&
        other.region == region &&
        other.market == market &&
        other.timezone == timezone &&
        other.acceptLanguage == acceptLanguage &&
        other.systemTag == systemTag &&
        other.isRtl == isRtl;
  }

  @override
  int get hashCode => Object.hash(
    uiLocale,
    tag,
    language,
    region,
    market,
    timezone,
    acceptLanguage,
    systemTag,
    isRtl,
  );

  @override
  String toString() =>
      'WispLocaleInfo(ui=$uiLocale, tag=$tag, region=$region, market=$market, tz=$timezone)';
}

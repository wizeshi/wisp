import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/l10n/wisp_locale_info.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocaleService.instance.resetForTesting();
  });

  group('WispLocaleInfo.resolve', () {
    test('uses system English regional tag while resolving UI to base en', () {
      final info = WispLocaleInfo.resolve(
        appLocaleTag: null,
        contentRegionOverride: null,
        systemLocales: const [Locale('en', 'GB')],
        timezone: 'Europe/London',
      );
      expect(info.uiLocale, const Locale('en'));
      expect(info.tag, 'en-GB');
      expect(info.language, 'en');
      expect(info.region, 'GB');
      expect(info.market, '');
      expect(info.timezone, 'Europe/London');
      expect(info.acceptLanguage, 'en-GB,en;q=0.9');
    });

    test('resolves Portuguese system locales to pt-PT', () {
      final ptPt = WispLocaleInfo.resolve(
        appLocaleTag: null,
        contentRegionOverride: null,
        systemLocales: const [Locale('pt', 'PT')],
        timezone: 'Europe/Lisbon',
      );
      expect(ptPt.uiLocale, const Locale('pt', 'PT'));
      expect(ptPt.tag, 'pt-PT');
      expect(ptPt.language, 'pt');
      expect(ptPt.region, 'PT');
      expect(ptPt.market, '');
      expect(ptPt.acceptLanguage, 'pt-PT,pt;q=0.9,en;q=0.5');

      final ptBr = WispLocaleInfo.resolve(
        appLocaleTag: null,
        contentRegionOverride: null,
        systemLocales: const [Locale('pt', 'BR')],
        timezone: 'America/Sao_Paulo',
      );
      expect(ptBr.uiLocale, const Locale('pt', 'PT'));
      expect(ptBr.tag, 'pt-PT');
      expect(ptBr.acceptLanguage, 'pt-PT,pt;q=0.9,en;q=0.5');
    });

    test('falls back to English for unsupported OS locale', () {
      final info = WispLocaleInfo.resolve(
        appLocaleTag: null,
        contentRegionOverride: null,
        systemLocales: const [Locale('fr', 'FR')],
        timezone: 'Europe/Paris',
      );
      expect(info.uiLocale, const Locale('en'));
      expect(info.tag, 'en-US');
      expect(info.region, 'FR');
      expect(info.acceptLanguage, 'en-US,en;q=0.9');
    });

    test('explicit language and content market overrides take precedence', () {
      final info = WispLocaleInfo.resolve(
        appLocaleTag: 'pt-PT',
        contentRegionOverride: 'de',
        systemLocales: const [Locale('en', 'US')],
        timezone: 'Europe/Berlin',
      );
      expect(info.uiLocale, const Locale('pt', 'PT'));
      expect(info.tag, 'pt-PT');
      expect(info.market, 'DE');
      expect(info.region, 'DE');
      expect(info.contentLocaleSignature, 'pt-PT|DE');
    });
  });

  group('AppLocaleService', () {
    test('initializes timezone safely and emits updates on change', () async {
      final emitted = <WispLocaleInfo>[];
      final sub = AppLocaleService.instance.onLocaleChanged.listen(emitted.add);
      addTearDown(sub.cancel);

      await AppLocaleService.instance.initialize(
        systemLocalesOverride: const [Locale('en', 'US')],
        timezoneLoader: () async => 'Europe/Lisbon',
      );
      expect(AppLocaleService.instance.current.timezone, 'Europe/Lisbon');

      AppLocaleService.instance.updateFromPreferences(
        appLocaleTag: 'pt-PT',
        contentRegionOverride: 'PT',
      );
      await Future<void>.delayed(Duration.zero);

      expect(AppLocaleService.instance.current.uiLocale, const Locale('pt', 'PT'));
      expect(AppLocaleService.instance.l10n.settingsLanguageTitle, 'Língua');
      expect(emitted.any((e) => e.tag == 'pt-PT' && e.market == 'PT'), isTrue);
    });

    test('rejects non-IANA Windows timezone names and falls back to UTC', () async {
      await AppLocaleService.instance.initialize(
        systemLocalesOverride: const [Locale('en', 'US')],
        timezoneLoader: () async => 'GMT Standard Time',
      );
      expect(AppLocaleService.instance.current.timezone, 'UTC');
    });
  });
}

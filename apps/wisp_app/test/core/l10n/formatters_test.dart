import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/l10n/formatters.dart';

void main() {
  setUpAll(() async {
    await Future.wait([
      initializeDateFormatting('en'),
      initializeDateFormatting('en_US'),
      initializeDateFormatting('pt'),
      initializeDateFormatting('pt_PT'),
    ]);
  });

  group('formatLocalizedReleaseDate', () {
    final date = DateTime(2026, 12, 29);

    test('formats day/month/year in English', () {
      expect(
        formatLocalizedReleaseDate(date, precision: 'day', localeTag: 'en-US'),
        'December 29, 2026',
      );
      expect(
        formatLocalizedReleaseDate(date, precision: 'month', localeTag: 'en-US'),
        'December 2026',
      );
      expect(
        formatLocalizedReleaseDate(date, precision: 'year', localeTag: 'en-US'),
        '2026',
      );
    });

    test('formats day/month/year in European Portuguese (pt-PT)', () {
      expect(
        formatLocalizedReleaseDate(date, precision: 'day', localeTag: 'pt-PT'),
        '29 de dezembro de 2026',
      );
      expect(
        formatLocalizedReleaseDate(date, precision: 'month', localeTag: 'pt-PT'),
        'dezembro de 2026',
      );
      expect(
        formatLocalizedReleaseDate(date, precision: 'year', localeTag: 'pt-PT'),
        '2026',
      );
    });

    test('returns null for null or epoch sentinel dates', () {
      expect(formatLocalizedReleaseDate(null), isNull);
      expect(
        formatLocalizedReleaseDate(DateTime.fromMillisecondsSinceEpoch(0)),
        isNull,
      );
      expect(formatLocalizedReleaseDate(DateTime(1900, 1, 1)), isNull);
    });
  });

  group('numbers, short dates, relative time, and durations', () {
    test('formats numbers in en-US and pt-PT', () {
      expect(formatLocalizedNumber(1234567, localeTag: 'en-US'), '1,234,567');
      final ptFormatted = formatLocalizedNumber(1234567, localeTag: 'pt-PT');
      expect(ptFormatted.replaceAll('\u00A0', ' '), '1 234 567');
    });

    test('formats compact numbers without crashing', () {
      expect(
        formatLocalizedCompactNumber(1500000, localeTag: 'en-US'),
        isNotEmpty,
      );
      expect(
        formatLocalizedCompactNumber(1500000, localeTag: 'pt-PT'),
        isNotEmpty,
      );
    });

    test('formats short ISO dates in en-US and pt-PT', () {
      expect(
        formatLocalizedShortDate('2026-12-29', localeTag: 'en-US'),
        'Dec 29, 2026',
      );
      expect(
        formatLocalizedShortDate('2026-12-29', localeTag: 'pt-PT'),
        contains('2026'),
      );
      expect(formatLocalizedShortDate(null), '');
    });

    test('formats relative time and human/remaining durations', () {
      final l10n = AppLocaleService.instance.l10n;
      final now = DateTime(2026, 12, 30, 12, 0);

      expect(
        formatLocalizedRelativeTime(
          now.subtract(const Duration(seconds: 20)),
          l10n,
          now: now,
        ),
        'Just now',
      );
      expect(
        formatLocalizedRelativeTime(
          now.subtract(const Duration(minutes: 5)),
          l10n,
          now: now,
        ),
        '5m ago',
      );
      expect(
        formatLocalizedRelativeTime(
          now.subtract(const Duration(hours: 3)),
          l10n,
          now: now,
        ),
        '3h ago',
      );
      expect(
        formatLocalizedRelativeTime(
          now.subtract(const Duration(days: 2)),
          l10n,
          now: now,
        ),
        '2d ago',
      );

      expect(formatLocalizedHumanDuration(0, l10n), '');
      expect(formatLocalizedHumanDuration(45, l10n), '45 sec');
      expect(formatLocalizedHumanDuration(720, l10n), '12 min');
      expect(formatLocalizedHumanDuration(3600, l10n), '1 hr');
      expect(formatLocalizedHumanDuration(4980, l10n), '1 hr 23 min');
      expect(formatLocalizedRemainingDuration(720, l10n), '12 min left');
    });
  });
}

// Copyright © 2026 wizeshi

library;

import 'package:intl/intl.dart';
import 'package:wisp/l10n/app_localizations.dart';

import 'app_locale_service.dart';

const List<String> _kFallbackMonthsFull = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _kFallbackMonthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _intlLocale(String? localeTag) {
  final raw = (localeTag ?? AppLocaleService.instance.current.tag).trim();
  if (raw.isEmpty) return 'en_US';
  return raw.replaceAll('-', '_');
}

/// Formats an album or release date according to [precision] (`'day'`,
/// `'month'`, `'year'`). Returns `null` when [releaseDate] represents an
/// unknown epoch fallback.
String? formatLocalizedReleaseDate(
  DateTime? releaseDate, {
  String? precision,
  String? localeTag,
}) {
  if (releaseDate == null) return null;
  if (releaseDate.millisecondsSinceEpoch == 0) return null;
  if (releaseDate.year <= 1900) return null;
  if (releaseDate.year == 1970 &&
      releaseDate.month == 1 &&
      releaseDate.day == 1 &&
      (precision == null || precision.trim().isEmpty)) {
    return null;
  }

  final norm = precision?.trim().toLowerCase() ?? 'day';
  if (norm == 'year') {
    return '${releaseDate.year}';
  }

  final locale = _intlLocale(localeTag);
  try {
    if (norm == 'month') {
      return DateFormat.yMMMM(locale).format(releaseDate);
    }
    return DateFormat.yMMMMd(locale).format(releaseDate);
  } catch (_) {
    final monthName = _kFallbackMonthsFull[(releaseDate.month - 1).clamp(0, 11)];
    if (norm == 'month') {
      return '$monthName ${releaseDate.year}';
    }
    return '$monthName ${releaseDate.day}, ${releaseDate.year}';
  }
}

/// Formats a [DateTime] in a locale-appropriate medium format
/// (e.g. `Dec 29, 2026` / `29/12/2026` or `29 de dez. de 2026`).
String formatLocalizedShortDateTime(DateTime date, {String? localeTag}) {
  final locale = _intlLocale(localeTag);
  try {
    return DateFormat.yMMMd(locale).format(date);
  } catch (_) {
    final month = _kFallbackMonthsShort[(date.month - 1).clamp(0, 11)];
    return '$month ${date.day}, ${date.year}';
  }
}

/// Formats an ISO-8601 release date string (e.g. podcast episode date) in a
/// locale-appropriate medium format (`Dec 29, 2026` / `29/12/2026` or `29 de dez. de 2026`).
String formatLocalizedShortDate(String? iso, {String? localeTag}) {
  if (iso == null || iso.trim().isEmpty) return '';
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return iso.trim();

  final locale = _intlLocale(localeTag);
  try {
    return DateFormat.yMMMd(locale).format(parsed);
  } catch (_) {
    final month = _kFallbackMonthsShort[(parsed.month - 1).clamp(0, 11)];
    return '$month ${parsed.day}, ${parsed.year}';
  }
}

/// Formats an integer or decimal count using locale grouping separators.
String formatLocalizedNumber(num value, {String? localeTag}) {
  final locale = _intlLocale(localeTag);
  try {
    return NumberFormat.decimalPattern(locale).format(value);
  } catch (_) {
    return value.toString();
  }
}

/// Formats a large count compactly (e.g. `1.2M` / `1,2 M`).
String formatLocalizedCompactNumber(num value, {String? localeTag}) {
  final locale = _intlLocale(localeTag);
  try {
    return NumberFormat.compact(locale: locale).format(value);
  } catch (_) {
    return value.toString();
  }
}

/// Formats a relative timestamp using localized ICU plural strings.
String formatLocalizedRelativeTime(
  DateTime timestamp,
  AppLocalizations l10n, {
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(timestamp);
  if (diff.inSeconds < 60) {
    return l10n.timeJustNow;
  }
  if (diff.inMinutes < 60) {
    return l10n.timeMinutesAgo(diff.inMinutes);
  }
  if (diff.inHours < 24) {
    return l10n.timeHoursAgo(diff.inHours);
  }
  return l10n.timeDaysAgo(diff.inDays);
}

/// Formats a duration in seconds as a localized human-readable label
/// (e.g. `1 hr 23 min`, `42 min`, `15 sec`).
String formatLocalizedHumanDuration(
  int totalSeconds,
  AppLocalizations l10n,
) {
  if (totalSeconds <= 0) return '';
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return minutes > 0
        ? l10n.durationHoursMinutes(hours, minutes)
        : l10n.durationHours(hours);
  }
  if (minutes > 0) {
    return l10n.durationMinutes(minutes);
  }
  return l10n.durationSeconds(seconds);
}

/// Formats remaining time in seconds (e.g. `12 min left`).
String formatLocalizedRemainingDuration(
  int remainingSeconds,
  AppLocalizations l10n,
) {
  final formatted = formatLocalizedHumanDuration(remainingSeconds, l10n);
  if (formatted.isEmpty) return '';
  return l10n.durationRemaining(formatted);
}

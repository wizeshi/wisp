// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

const List<String> _kMonths = [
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

/// Formats an album release date according to [precision] (`'day'`, `'month'`,
/// `'year'`). Returns `null` when the date represents an unknown epoch fallback.
String? formatAlbumReleaseDate(DateTime? releaseDate, {String? precision}) {
  if (releaseDate == null) return null;
  // Treat Unix epoch fallback (1970-01-01) and very old sentinel dates as unknown.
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
  final monthName = _kMonths[(releaseDate.month - 1).clamp(0, 11)];
  if (norm == 'month') {
    return '$monthName ${releaseDate.year}';
  }
  return '$monthName ${releaseDate.day}, ${releaseDate.year}';
}

/// Renders album release date and copyright / label lines at the bottom of
/// album detail views.
class AlbumFooterInfo extends StatelessWidget {
  final DateTime? releaseDate;
  final String? releaseDatePrecision;
  final String? label;
  final List<String> copyrights;
  final EdgeInsetsGeometry padding;

  const AlbumFooterInfo({
    super.key,
    required this.releaseDate,
    this.releaseDatePrecision,
    this.label,
    this.copyrights = const [],
    this.padding = const EdgeInsets.fromLTRB(24, 24, 24, 32),
  });

  @override
  Widget build(BuildContext context) {
    final dateText = formatAlbumReleaseDate(
      releaseDate,
      precision: releaseDatePrecision,
    );
    final lines = copyrights
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList(growable: false);
    final fallbackLabel = label?.trim() ?? '';
    final hasAnyCopyright = lines.isNotEmpty;

    if (dateText == null && !hasAnyCopyright && fallbackLabel.isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final dateStyle = TextStyle(
      color: colors.textSecondary,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );
    final legalStyle = TextStyle(
      color: colors.textMuted,
      fontSize: 11.5,
      height: 1.4,
    );

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dateText != null) ...[
            Text(dateText, style: dateStyle),
            if (hasAnyCopyright || fallbackLabel.isNotEmpty)
              const SizedBox(height: 6),
          ],
          if (hasAnyCopyright)
            for (final line in lines) Text(line, style: legalStyle)
          else if (fallbackLabel.isNotEmpty)
            Text(fallbackLabel, style: legalStyle),
        ],
      ),
    );
  }
}

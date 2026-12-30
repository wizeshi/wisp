// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

/// Formats an album release date according to [precision] (`'day'`, `'month'`,
/// `'year'`). Returns `null` when the date represents an unknown epoch fallback.
String? formatAlbumReleaseDate(
  DateTime? releaseDate, {
  String? precision,
  String? localeTag,
}) {
  return formatLocalizedReleaseDate(
    releaseDate,
    precision: precision,
    localeTag: localeTag,
  );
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
      localeTag: Localizations.maybeLocaleOf(context)?.toLanguageTag(),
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

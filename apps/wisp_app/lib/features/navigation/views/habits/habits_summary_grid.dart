// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/habits/models/habits_analytics.dart';

class HabitsSummaryGrid extends StatelessWidget {
  final HabitsAnalytics analytics;

  const HabitsSummaryGrid({super.key, required this.analytics});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = [
      (
        icon: Icons.play_circle_outline_rounded,
        label: l10n.habitsTotalPlays,
        value: '${analytics.totalPlays}',
        hint: analytics.ingestedCount > 0
            ? l10n.habitsImportedExcluded(analytics.ingestedCount)
            : null,
      ),
      (
        icon: Icons.schedule_rounded,
        label: l10n.habitsListeningTime,
        value: formatListeningDuration(analytics.totalDurationSecs),
        hint: analytics.range.fullLabel,
      ),
      (
        icon: Icons.music_note_rounded,
        label: l10n.habitsUniqueTracks,
        value: '${analytics.uniqueTracks}',
        hint: l10n.habitsArtistsCount(analytics.uniqueArtists),
      ),
      (
        icon: Icons.local_fire_department_outlined,
        label: l10n.habitsDayStreak,
        value: '${analytics.currentStreakDays}d',
        hint: l10n.habitsBestStreak(analytics.bestStreakDays),
      ),
      (
        icon: Icons.headphones_rounded,
        label: l10n.habitsDjReadiness,
        value:
            '${analytics.totalRecordsForDj.clamp(0, HabitsAnalytics.djRequiredTracks)}/${HabitsAnalytics.djRequiredTracks}',
        hint: analytics.isDjReady
            ? l10n.ytEnginesStatusReady
            : l10n.habitsKeepListening,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 880
            ? 5
            : width >= 620
            ? 3
            : 2;
        const spacing = 12.0;
        final tileWidth = (width - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items)
              SizedBox(
                width: tileWidth,
                child: _KpiTile(
                  icon: item.icon,
                  label: item.label,
                  value: item.value,
                  hint: item.hint,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _KpiTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? hint;

  const _KpiTile({
    required this.icon,
    required this.label,
    required this.value,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.tokens;
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: tokens.cardRadius,
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: colors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

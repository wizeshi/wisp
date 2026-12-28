// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/habits/models/habits_analytics.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';

import 'habits_activity_charts.dart';
import 'habits_summary_grid.dart';
import 'habits_top_lists.dart';

/// Displays listening statistics, top artists/tracks/albums/genres, activity
/// charts, recent history, and a Clear History control.
class HabitsView extends StatefulWidget {
  const HabitsView({super.key});

  @override
  State<HabitsView> createState() => _HabitsViewState();
}

class _HabitsViewState extends State<HabitsView> {
  HabitsTimeRange _selectedRange = HabitsTimeRange.last30Days;

  Future<void> _confirmClearHistory() async {
    final colors = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: const Text('Clear listening history?'),
        content: const Text(
          'This will permanently remove all recorded listening habits and reset your streaks and DJ profile progress.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear history'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await context.read<ListeningHabitsService>().clearHistory();
    if (!mounted) return;
    context.showSuccessAlert('Listening history cleared');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final bottomPadding = mobileBottomBarPadding(context);
    final showBack = isMobilePlatform && Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        bottom: false,
        child: Consumer<ListeningHabitsService>(
          builder: (context, service, _) {
            final analytics = HabitsAnalytics.compute(
              service.history,
              range: _selectedRange,
            );
            final hasAnyHistory = service.history.isNotEmpty;

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: WispSingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    isMobilePlatform ? 16 : 28,
                    isMobilePlatform ? 12 : 24,
                    isMobilePlatform ? 16 : 28,
                    bottomPadding + 28,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (showBack) ...[
                                IconButton(
                                  icon: const Icon(Icons.arrow_back_rounded),
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                  tooltip: 'Back',
                                ),
                                const SizedBox(width: 4),
                              ],
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Listening Habits',
                                    style: TextStyle(
                                      fontSize: isMobilePlatform ? 24 : 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.4,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'Your plays, streaks, and taste profile',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _RangeSelector(
                                selected: _selectedRange,
                                accentColor: primary,
                                onChanged: (range) =>
                                    setState(() => _selectedRange = range),
                              ),
                              const SizedBox(width: 10),
                              Tooltip(
                                message: 'Clear listening history',
                                child: OutlinedButton.icon(
                                  onPressed: hasAnyHistory
                                      ? _confirmClearHistory
                                      : null,
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Clear'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    side: BorderSide(
                                      color: colors.borderSubtle,
                                    ),
                                    foregroundColor: colors.textSecondary,
                                    textStyle: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      HabitsSummaryGrid(analytics: analytics),
                      const SizedBox(height: 16),
                      if (analytics.isEmpty)
                        _EmptyHabitsBanner(
                          hasOtherRanges: hasAnyHistory,
                          range: _selectedRange,
                          onShowAllTime: _selectedRange != HabitsTimeRange.allTime
                              ? () => setState(
                                  () => _selectedRange = HabitsTimeRange.allTime,
                                )
                              : null,
                        )
                      else ...[
                        HabitsActivityCharts(analytics: analytics),
                        const SizedBox(height: 16),
                        HabitsTopListsSection(analytics: analytics),
                        const SizedBox(height: 16),
                        HabitsRecentHistoryCard(
                          recentPlays: analytics.recentPlays,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RangeSelector extends StatelessWidget {
  final HabitsTimeRange selected;
  final Color accentColor;
  final ValueChanged<HabitsTimeRange> onChanged;

  const _RangeSelector({
    required this.selected,
    required this.accentColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.borderSubtle, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final range in HabitsTimeRange.values)
            InkWell(
              onTap: () => onChanged(range),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: range == selected
                      ? accentColor.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  range.shortLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: range == selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: range == selected
                        ? accentColor
                        : colors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyHabitsBanner extends StatelessWidget {
  final bool hasOtherRanges;
  final HabitsTimeRange range;
  final VoidCallback? onShowAllTime;

  const _EmptyHabitsBanner({
    required this.hasOtherRanges,
    required this.range,
    this.onShowAllTime,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: context.tokens.cardRadius,
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        children: [
          Icon(
            Icons.insights_rounded,
            size: 40,
            color: colors.textMuted,
          ),
          const SizedBox(height: 12),
          Text(
            hasOtherRanges
                ? 'No plays recorded for ${range.fullLabel.toLowerCase()}'
                : 'Start listening to build your habits',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasOtherRanges
                ? 'Try switching to All time to view older listening history.'
                : 'Finish songs to unlock play stats, streaks, charts, and personalized DJ recommendations.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.textSecondary),
          ),
          if (hasOtherRanges && onShowAllTime != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onShowAllTime,
              child: const Text('Show all time'),
            ),
          ],
        ],
      ),
    );
  }
}

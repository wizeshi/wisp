// Copyright © 2026 wizeshi

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/habits/models/habits_analytics.dart';

class HabitsActivityCharts extends StatelessWidget {
  final HabitsAnalytics analytics;

  const HabitsActivityCharts({super.key, required this.analytics});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final l10n = context.l10n;
        final weekdayCard = _BarChartCard(
          title: l10n.habitsByWeekdayTitle,
          subtitle: l10n.habitsByWeekdaySub,
          values: analytics.playsByWeekday,
          labels: [
            l10n.habitsWeekdayMon,
            l10n.habitsWeekdayTue,
            l10n.habitsWeekdayWed,
            l10n.habitsWeekdayThu,
            l10n.habitsWeekdayFri,
            l10n.habitsWeekdaySat,
            l10n.habitsWeekdaySun,
          ],
          showAllLabels: true,
        );
        final hourCard = _BarChartCard(
          title: l10n.habitsByHourTitle,
          subtitle: l10n.habitsByHourSub,
          values: analytics.playsByHour,
          labels: List.generate(24, (h) => h.toString().padLeft(2, '0')),
          showAllLabels: false,
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: weekdayCard),
              const SizedBox(width: 14),
              Expanded(child: hourCard),
            ],
          );
        }
        return Column(
          children: [
            weekdayCard,
            const SizedBox(height: 14),
            hourCard,
          ],
        );
      },
    );
  }
}

class _BarChartCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<int> values;
  final List<String> labels;
  final bool showAllLabels;

  const _BarChartCard({
    required this.title,
    required this.subtitle,
    required this.values,
    required this.labels,
    required this.showAllLabels,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.tokens;
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: tokens.cardRadius,
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 140,
            width: double.infinity,
            child: CustomPaint(
              painter: _ActivityBarChartPainter(
                values: values,
                labels: labels,
                showAllLabels: showAllLabels,
                barColor: primary,
                trackColor: colors.inputFill.withValues(alpha: 0.65),
                labelColor: colors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityBarChartPainter extends CustomPainter {
  final List<int> values;
  final List<String> labels;
  final bool showAllLabels;
  final Color barColor;
  final Color trackColor;
  final Color labelColor;

  _ActivityBarChartPainter({
    required this.values,
    required this.labels,
    required this.showAllLabels,
    required this.barColor,
    required this.trackColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const bottomLabelSpace = 22.0;
    final chartHeight = math.max(10.0, size.height - bottomLabelSpace);
    final maxVal = values.reduce(math.max);
    final count = values.length;
    final slotWidth = size.width / count;
    final barWidth = (slotWidth * (count > 12 ? 0.62 : 0.48)).clamp(3.0, 28.0);
    final radius = Radius.circular(barWidth / 2);

    final trackPaint = Paint()..color = trackColor;
    final activePaint = Paint()..color = barColor;

    for (var i = 0; i < count; i++) {
      final centerX = slotWidth * i + slotWidth / 2;
      final left = centerX - barWidth / 2;

      final bgRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 0, barWidth, chartHeight),
        radius,
      );
      canvas.drawRRect(bgRect, trackPaint);

      final v = values[i];
      if (maxVal > 0 && v > 0) {
        final h = math.max(4.0, (v / maxVal) * chartHeight);
        final intensity = 0.45 + 0.55 * (v / maxVal);
        final fgRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, chartHeight - h, barWidth, h),
          radius,
        );
        canvas.drawRRect(
          fgRect,
          activePaint..color = barColor.withValues(alpha: intensity),
        );
      }

      final shouldDrawLabel =
          showAllLabels || i == 0 || i == 6 || i == 12 || i == 18 || i == 23;
      if (shouldDrawLabel && i < labels.length) {
        final tp = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: TextStyle(fontSize: 10, color: labelColor),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset(
            (centerX - tp.width / 2).clamp(0.0, math.max(0.0, size.width - tp.width)),
            chartHeight + 6,
          ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ActivityBarChartPainter oldDelegate) {
    if (oldDelegate.barColor != barColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.values.length != values.length) {
      return true;
    }
    for (var i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
    }
    return false;
  }
}

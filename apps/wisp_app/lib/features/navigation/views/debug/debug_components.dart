// Copyright © 2026 wizeshi

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';

String formatDebugDuration(int? duration, {bool milliseconds = false}) {
  if (duration == null) return '--:--';
  final totalSeconds = milliseconds ? duration ~/ 1000 : duration;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String formatDebugBool(Object? value) {
  final s = value?.toString() ?? 'Unknown';
  if (s.isEmpty) return s;
  return s[0].toUpperCase() + s.substring(1);
}

Color debugSuccessColor(BuildContext context) =>
    context.colors.isDark ? Colors.greenAccent : Colors.green.shade700;

Color debugErrorColor(BuildContext context) =>
    context.colors.isDark ? Colors.redAccent : Colors.red.shade700;

void copyDebugValue(BuildContext context, String value, String label) {
  Clipboard.setData(ClipboardData(text: value));
  context.showSuccessAlert('$label copied');
}

/// Consistent bordered card wrapper for all Debug screen sections.
class DebugSectionCard extends StatelessWidget {
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final List<Widget> children;

  const DebugSectionCard({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: colors.borderSubtle),
          const SizedBox(height: 12),
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

/// Auto-wrapping responsive grid (1–4 columns) that avoids hardcoded column
/// counts and expensive `IntrinsicHeight` drift.
class DebugMetricGrid extends StatelessWidget {
  final List<Widget> children;
  final double minTileWidth;
  final int maxColumns;
  final double spacing;

  const DebugMetricGrid({
    super.key,
    required this.children,
    this.minTileWidth = 185.0,
    this.maxColumns = 4,
    this.spacing = 8.0,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 600.0;
        final rawCols = ((width + spacing) / (minTileWidth + spacing)).floor();
        final cols = rawCols.clamp(1, maxColumns);
        final tileWidth = (width - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children) SizedBox(width: tileWidth, child: child),
          ],
        );
      },
    );
  }
}

/// Compact scannable metric card with optional monospace font and copy action.
class DebugMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;
  final Color? valueColor;
  final bool copyable;

  const DebugMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.monospace = true,
    this.valueColor,
    this.copyable = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle, width: 0.7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textMuted,
                  ),
                ),
              ),
              if (copyable && value.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => copyDebugValue(context, value, label),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: colors.textMuted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? colors.textPrimary,
              fontFamily: monospace ? 'monospace' : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal key-value row with selectable text and optional trailing widget.
class DebugKeyValueRow extends StatelessWidget {
  final String label;
  final String? value;
  final Widget? valueWidget;
  final bool monospace;
  final Color? valueColor;
  final bool copyable;

  const DebugKeyValueRow({
    super.key,
    required this.label,
    this.value,
    this.valueWidget,
    this.monospace = true,
    this.valueColor,
    this.copyable = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textValue = value ?? '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle, width: 0.7),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack = constraints.maxWidth < 420 && valueWidget == null;
          final labelWidget = Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          );
          final resolvedValue =
              valueWidget ??
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      textValue,
                      textAlign: stack ? TextAlign.left : TextAlign.right,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: valueColor ?? colors.textPrimary,
                        fontFamily: monospace ? 'monospace' : null,
                      ),
                    ),
                  ),
                  if (copyable && textValue.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => copyDebugValue(context, textValue, label),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              );

          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                labelWidget,
                const SizedBox(height: 4),
                resolvedValue,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 2, child: labelWidget),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: resolvedValue,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class DebugTrackRow extends StatelessWidget {
  final GenericSong track;

  const DebugTrackRow({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ArtworkThumbnail(
          source: ArtworkSource.fromUrl(track.thumbnailUrl),
          size: ArtworkSize.small,
          sizeOverride: 38,
          borderRadius: BorderRadius.circular(6),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              Text(
                track.artists.map((a) => a.name).join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          formatDebugDuration(track.durationSecs),
          style: TextStyle(
            fontSize: 11.5,
            color: colors.textMuted,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }
}

Future<void> showDebugTrackListDialog(
  BuildContext context,
  String title,
  List<GenericSong> tracks,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colors = dialogContext.colors;
      final size = MediaQuery.sizeOf(dialogContext);
      return AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: Text(
          '$title (${tracks.length})',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (size.width - 64).clamp(260.0, 560.0),
            maxHeight: (size.height * 0.6).clamp(200.0, 420.0),
          ),
          child: SizedBox(
            width: 520,
            child: tracks.isEmpty
                ? Center(
                    child: Text(
                      'Empty',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  )
                : WispListView.separated(
                    itemCount: tracks.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 12, color: colors.borderSubtle),
                    itemBuilder: (_, index) =>
                        DebugTrackRow(track: tracks[index]),
                  ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

Future<void> showDebugStreamCacheDialog(
  BuildContext context,
  Map<dynamic, dynamic> streamUrlCache,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colors = dialogContext.colors;
      final size = MediaQuery.sizeOf(dialogContext);
      final entries = streamUrlCache.entries.toList(growable: false);
      return AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: Text(
          'Stream URL Cache (${entries.length})',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (size.width - 64).clamp(260.0, 620.0),
            maxHeight: (size.height * 0.6).clamp(200.0, 420.0),
          ),
          child: SizedBox(
            width: 560,
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      'Empty',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  )
                : WispListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 12, color: colors.borderSubtle),
                    itemBuilder: (_, index) {
                      final entry = entries[index];
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SelectableText(
                              '${entry.key}: ${entry.value}',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => copyDebugValue(
                              dialogContext,
                              entry.value.toString(),
                              entry.key.toString(),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

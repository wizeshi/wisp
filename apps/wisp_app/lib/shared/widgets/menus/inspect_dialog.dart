// Copyright © 2026 wizeshi

import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';

import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

/// A reusable dev-mode inspector dialog that dumps and traverses an arbitrary
/// [Map<String, dynamic>] in a readable, copy-friendly tree view with collapsible
/// subsections.
class InspectDialog extends StatelessWidget {
  final Map<String, dynamic> data;
  final String title;

  const InspectDialog({
    super.key,
    required this.data,
    this.title = '',
  });

  /// Convenience launcher — displays a modal bottom sheet on mobile (< 600px width)
  /// and a centered dialog on desktop/tablet.
  static Future<void> show(
    BuildContext context, {
    required Map<String, dynamic> data,
    String? title,
  }) {
    final resolvedTitle = title ?? context.l10n.menuInspectElement;
    final isNarrow = context.isCompactWidth;
    if (isNarrow) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => InspectDialog(data: data, title: resolvedTitle),
      );
    }

    final halfWidth = MediaQuery.sizeOf(context).width / 2;
    final padding = EdgeInsets.symmetric(horizontal: halfWidth * 0.5);

    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: padding,
        child: InspectDialog(data: data, title: resolvedTitle),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final effectiveTitle = title.isNotEmpty ? title : l10n.menuInspectElement;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border, width: 1),
        ),
        constraints: const BoxConstraints(maxHeight: 580),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Icon(Icons.code, size: 16, color: primaryColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      effectiveTitle,
                      style: TextStyle(
                        color: primaryColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  GenericIconButton(
                    icon: Icon(Icons.close, size: 18, color: colors.textMuted),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(color: colors.border, height: 1),

            // Fields list with recursive subsections
            Flexible(
              child: data.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          l10n.menuNoData,
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    )
                  : WispListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: _buildNodes(data, primaryColor),
                    ),
            ),

            Divider(color: colors.border, height: 1),

            // Copy all button
            Padding(
              padding: const EdgeInsets.all(12),
              child: GenericTextButton.icon(
                icon: const Icon(Icons.copy, size: 14),
                label: Text(l10n.menuCopyAllJson),
                foregroundColor: colors.textSecondary,
                textStyle: const TextStyle(fontSize: 12),
                onPressed: () async {
                  final json = _formatJson(data);
                  await Clipboard.setData(ClipboardData(text: json));
                  if (!context.mounted) return;
                  context.showSuccessAlert(l10n.menuCopiedAllClipboard);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<Widget> _buildNodes(
    Map<String, dynamic> map,
    Color primaryColor, {
    int depth = 0,
  }) {
    final widgets = <Widget>[];

    for (final entry in map.entries) {
      final key = entry.key;
      final value = entry.value;

      if (value is Map<String, dynamic>) {
        widgets.add(
          _CollapsibleSection(
            label: key,
            badge: '{${value.length}}',
            primaryColor: primaryColor,
            dataForCopy: value,
            depth: depth,
            children: _buildNodes(value, primaryColor, depth: depth + 1),
          ),
        );
      } else if (value is Map) {
        final castMap = value.map((k, v) => MapEntry(k.toString(), v));
        widgets.add(
          _CollapsibleSection(
            label: key,
            badge: '{${castMap.length}}',
            primaryColor: primaryColor,
            dataForCopy: castMap,
            depth: depth,
            children: _buildNodes(castMap, primaryColor, depth: depth + 1),
          ),
        );
      } else if (value is List && _isComplexList(value)) {
        widgets.add(
          _CollapsibleSection(
            label: key,
            badge: '[${value.length}]',
            primaryColor: primaryColor,
            dataForCopy: value,
            depth: depth,
            children: _buildListNodes(value, primaryColor, depth: depth + 1),
          ),
        );
      } else {
        widgets.add(
          _FieldRow(keyName: key, value: value, primaryColor: primaryColor),
        );
      }
    }

    return widgets;
  }

  static List<Widget> _buildListNodes(
    List list,
    Color primaryColor, {
    int depth = 0,
  }) {
    final widgets = <Widget>[];

    for (var i = 0; i < list.length; i++) {
      final item = list[i];
      final itemKey = '[$i]';

      if (item is Map<String, dynamic>) {
        widgets.add(
          _CollapsibleSection(
            label: itemKey,
            badge: '{${item.length}}',
            primaryColor: primaryColor,
            dataForCopy: item,
            depth: depth,
            children: _buildNodes(item, primaryColor, depth: depth + 1),
          ),
        );
      } else if (item is Map) {
        final castMap = item.map((k, v) => MapEntry(k.toString(), v));
        widgets.add(
          _CollapsibleSection(
            label: itemKey,
            badge: '{${castMap.length}}',
            primaryColor: primaryColor,
            dataForCopy: castMap,
            depth: depth,
            children: _buildNodes(castMap, primaryColor, depth: depth + 1),
          ),
        );
      } else if (item is List && _isComplexList(item)) {
        widgets.add(
          _CollapsibleSection(
            label: itemKey,
            badge: '[${item.length}]',
            primaryColor: primaryColor,
            dataForCopy: item,
            depth: depth,
            children: _buildListNodes(item, primaryColor, depth: depth + 1),
          ),
        );
      } else {
        widgets.add(
          _FieldRow(keyName: itemKey, value: item, primaryColor: primaryColor),
        );
      }
    }

    return widgets;
  }

  static bool _isComplexList(List list) {
    if (list.isEmpty) return false;
    return list.any((item) => item is Map || (item is List && item.isNotEmpty));
  }

  static String _formatJson(Object? data) {
    try {
      return JsonEncoder.withIndent('  ', (nonEncodable) {
        if (nonEncodable is DateTime) {
          return nonEncodable.toIso8601String();
        }
        return nonEncodable.toString();
      }).convert(data);
    } catch (_) {
      return data.toString();
    }
  }
}

class _CollapsibleSection extends StatefulWidget {
  final String label;
  final String badge;
  final Color primaryColor;
  final Object dataForCopy;
  final int depth;
  final List<Widget> children;

  const _CollapsibleSection({
    required this.label,
    required this.badge,
    required this.primaryColor,
    required this.dataForCopy,
    required this.depth,
    required this.children,
  });

  @override
  State<_CollapsibleSection> createState() => _CollapsibleSectionState();
}

class _CollapsibleSectionState extends State<_CollapsibleSection> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(() => _isExpanded = !_isExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Icon(
                    _isExpanded
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_right,
                    size: 16,
                    color: context.colors.textMuted,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: TextStyle(
                    color: widget.primaryColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: context.colors.border,
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    widget.badge,
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                ),
                const Spacer(),
                GenericIconButton(
                  icon: Icon(
                    Icons.copy,
                    size: 12,
                    color: context.colors.textMuted,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 24,
                    minHeight: 24,
                  ),
                  onPressed: () async {
                    final json = InspectDialog._formatJson(widget.dataForCopy);
                    await Clipboard.setData(ClipboardData(text: json));
                    if (!context.mounted) return;
                    context.showSuccessAlert(
                      '"${widget.label}" JSON copied to clipboard',
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        if (_isExpanded)
          Container(
            margin: const EdgeInsets.only(left: 28, right: 12, bottom: 4),
            padding: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: widget.primaryColor.withValues(alpha: 0.3),
                  width: 1.5,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.children,
            ),
          ),
      ],
    );
  }
}

class _FieldRow extends StatelessWidget {
  final String keyName;
  final dynamic value;
  final Color primaryColor;

  const _FieldRow({
    required this.keyName,
    required this.value,
    required this.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    final stringValue = _formatValue(value);
    final isUrl =
        value is String &&
        (value.startsWith('http://') || value.startsWith('https://'));
    final isNull = value == null;
    final isBool = value is bool;

    final colors = context.colors;
    Color? textColor;
    if (isUrl) {
      textColor = colors.isDark ? Colors.blue[300] : Colors.blue[700];
    } else if (isNull) {
      textColor = colors.textMuted;
    } else if (isBool) {
      textColor = colors.isDark
          ? (value ? Colors.tealAccent[400] : Colors.red[300])
          : (value ? Colors.teal[700] : Colors.red[700]);
    } else if (value is num) {
      textColor = colors.isDark ? Colors.amber[200] : Colors.amber[900];
    } else {
      textColor = colors.isDark ? Colors.grey[300] : colors.textPrimary;
    }

    return GestureDetector(
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: stringValue));
        if (!context.mounted) return;
        context.showSuccessAlert(context.l10n.menuInspectKeyCopied(keyName));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 120,
              child: Text(
                keyName,
                style: TextStyle(
                  color: primaryColor.withValues(alpha: 0.85),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MouseRegion(
                cursor: isUrl
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                child: Text(
                  stringValue,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 11,
                    fontStyle: isNull ? FontStyle.italic : FontStyle.normal,
                    decoration: isUrl ? TextDecoration.underline : null,
                    decorationColor: isUrl ? textColor : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Icon(Icons.copy, size: 12, color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  String _formatValue(dynamic val) {
    if (val == null) return 'null';
    if (val is String) {
      return val.isEmpty ? '(empty)' : val;
    }
    if (val is List) {
      if (val.isEmpty) return '[] (empty)';
      return '[${val.join(', ')}]';
    }
    if (val is DateTime) {
      return val.toIso8601String();
    }
    return val.toString();
  }
}

// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

/// Standard scaffold for mobile Settings subpages.
class MobileSettingsSubpageScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const MobileSettingsSubpageScaffold({
    super.key,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: WispListView(
        padding: EdgeInsets.fromLTRB(0, 4, 0, bottomInset + 24),
        children: children,
      ),
    );
  }
}

/// Muted uppercase section heading used inside mobile Settings pages.
class MobileSettingsSectionHeader extends StatelessWidget {
  final String title;

  const MobileSettingsSectionHeader(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: context.colors.textMuted,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// Subtle hairline divider between logical groups on mobile Settings pages.
class MobileSettingsDivider extends StatelessWidget {
  const MobileSettingsDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Divider(
        height: 1,
        thickness: 1,
        indent: 20,
        endIndent: 20,
        color: context.colors.borderSubtle,
      ),
    );
  }
}

/// Category row shown on the main mobile Settings hub.
class MobileSettingsCategoryTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final Color? iconColor;
  final Widget? trailingBadge;
  final VoidCallback onTap;

  const MobileSettingsCategoryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.iconColor,
    this.trailingBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = iconColor ?? Theme.of(context).colorScheme.primary;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: primary, size: 22),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (trailingBadge != null) ...[
              const SizedBox(width: 8),
              trailingBadge!,
            ],
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: colors.textMuted,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-row tappable toggle item using [GenericSwitch].
class MobileSettingsToggleTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const MobileSettingsToggleTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 16),
            GenericSwitch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-row tappable setting/action row used for pickers and navigation links.
class MobileSettingsActionTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final bool showChevron;
  final bool isDestructive;
  final VoidCallback? onTap;

  const MobileSettingsActionTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.showChevron = false,
    this.isDestructive = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final destructiveColor = colors.isDark ? Colors.red[300]! : Colors.red[700]!;
    final titleColor = isDestructive ? destructiveColor : colors.textPrimary;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: subtitleColor ?? colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.textMuted,
                size: 20,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Borderless slider setting row using [GenericSlider].
class MobileSettingsSliderTile extends StatefulWidget {
  final String title;
  final String valueLabel;
  final String Function(double)? valueLabelBuilder;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  const MobileSettingsSliderTile({
    super.key,
    required this.title,
    required this.valueLabel,
    this.valueLabelBuilder,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.onChanged,
    this.onChangeEnd,
  });

  @override
  State<MobileSettingsSliderTile> createState() =>
      _MobileSettingsSliderTileState();
}

class _MobileSettingsSliderTileState extends State<MobileSettingsSliderTile> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant MobileSettingsSliderTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _dragValue != null) {
      _dragValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final effectiveValue = (_dragValue ?? widget.value)
        .clamp(widget.min, widget.max)
        .toDouble();
    final effectiveLabel =
        _dragValue != null && widget.valueLabelBuilder != null
        ? widget.valueLabelBuilder!(effectiveValue)
        : widget.valueLabel;
    final hasInteraction =
        widget.onChanged != null || widget.onChangeEnd != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                effectiveLabel,
                style: TextStyle(
                  color: primary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          GenericSlider(
            value: effectiveValue,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChanged: !hasInteraction
                ? null
                : (value) {
                    if (widget.onChangeEnd != null) {
                      setState(() => _dragValue = value);
                    }
                    widget.onChanged?.call(value);
                  },
            onChangeEnd: widget.onChangeEnd == null
                ? null
                : (value) {
                    setState(() => _dragValue = null);
                    widget.onChangeEnd!(value);
                  },
            activeTrackColor: primary,
            inactiveTrackColor: colors.trackInactive,
            thumbColor: primary,
            overlayColor: primary.withValues(alpha: 0.2),
            trackHeight: 4,
          ),
        ],
      ),
    );
  }
}

/// Descriptor for an option inside [showMobileSettingsPickerSheet].
class MobileSettingsPickerOption<T> {
  final T value;
  final String label;
  final String? subtitle;

  const MobileSettingsPickerOption({
    required this.value,
    required this.label,
    this.subtitle,
  });
}

/// Presents a rounded modal bottom sheet for choosing one of [options].
Future<T?> showMobileSettingsPickerSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required T selectedValue,
  required List<MobileSettingsPickerOption<T>> options,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: context.colors.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetContext) {
      final sheetColors = sheetContext.colors;
      final primary = Theme.of(sheetContext).colorScheme.primary;

      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: sheetColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: sheetColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...options.map((option) {
                      final isSelected = option.value == selectedValue;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 2,
                        ),
                        title: Text(
                          option.label,
                          style: TextStyle(
                            color: sheetColors.textPrimary,
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                        subtitle: option.subtitle != null
                            ? Text(
                                option.subtitle!,
                                style: TextStyle(
                                  color: sheetColors.textSecondary,
                                  fontSize: 12,
                                ),
                              )
                            : null,
                        trailing: isSelected
                            ? Icon(Icons.check_rounded, color: primary)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(option.value),
                      );
                    }),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

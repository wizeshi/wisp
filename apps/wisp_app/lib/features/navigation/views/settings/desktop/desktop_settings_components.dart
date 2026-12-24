// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

/// Standard padding applied to rows inside a [DesktopSettingsGroup].
const EdgeInsets kDesktopSettingsRowPadding = EdgeInsets.symmetric(
  horizontal: 18,
  vertical: 14,
);

/// Standard compact padding for secondary management buttons in desktop settings.
const EdgeInsets kDesktopSettingsButtonPadding = EdgeInsets.symmetric(
  horizontal: 14,
  vertical: 8,
);

/// Top heading for a desktop Settings category pane.
class DesktopSettingsPageHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const DesktopSettingsPageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 16),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Framed card container grouping related desktop settings with hairline dividers.
class DesktopSettingsGroup extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  const DesktopSettingsGroup({
    super.key,
    this.title,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cardRadius = context.tokens.cardRadius;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null || trailing != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
            child: Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title!.toUpperCase(),
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.9,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                ?trailing,
              ],
            ),
          ),
        Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: cardRadius,
            side: BorderSide(color: colors.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 18,
                    endIndent: 18,
                    color: colors.borderSubtle,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Full-row clickable toggle item using [GenericSwitch].
class DesktopSettingsToggleRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? leading;

  const DesktopSettingsToggleRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return InkWell(
      onTap: () => onChanged(!value),
      hoverColor: colors.hoverOverlay,
      splashColor: colors.hoverOverlay,
      highlightColor: colors.hoverOverlay,
      mouseCursor: SystemMouseCursors.click,
      child: Padding(
        padding: kDesktopSettingsRowPadding,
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
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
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

/// Standardized row for actions, navigation links, pickers, and account items.
class DesktopSettingsActionRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final Widget? titleBadge;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  const DesktopSettingsActionRow({
    super.key,
    this.leading,
    required this.title,
    this.titleBadge,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.showChevron = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final content = Padding(
      padding: kDesktopSettingsRowPadding,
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
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (titleBadge != null) ...[
                      const SizedBox(width: 8),
                      titleBadge!,
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: subtitleColor ?? colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 16),
            trailing!,
          ],
          if (showChevron) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: colors.textMuted,
              size: 18,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;

    return InkWell(
      onTap: onTap,
      hoverColor: colors.hoverOverlay,
      splashColor: colors.hoverOverlay,
      highlightColor: colors.hoverOverlay,
      mouseCursor: SystemMouseCursors.click,
      child: content,
    );
  }
}

/// Slider setting row using deferred drag state to avoid spamming providers.
class DesktopSettingsSliderRow extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String valueLabel;
  final String Function(double)? valueLabelBuilder;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChangeEnd;

  const DesktopSettingsSliderRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.valueLabel,
    this.valueLabelBuilder,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChangeEnd,
  });

  @override
  State<DesktopSettingsSliderRow> createState() =>
      _DesktopSettingsSliderRowState();
}

class _DesktopSettingsSliderRowState extends State<DesktopSettingsSliderRow> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant DesktopSettingsSliderRow oldWidget) {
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

    return Padding(
      padding: kDesktopSettingsRowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                effectiveLabel,
                style: TextStyle(
                  color: primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GenericSlider(
            value: effectiveValue,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChanged: (value) {
              setState(() => _dragValue = value);
            },
            onChangeEnd: (value) {
              setState(() => _dragValue = null);
              widget.onChangeEnd(value);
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

/// Option descriptor for [DesktopSegmentedControl].
class DesktopSegmentOption<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Color? accentDot;
  final String? tooltip;

  const DesktopSegmentOption({
    required this.value,
    required this.label,
    this.icon,
    this.accentDot,
    this.tooltip,
  });
}

/// Style-aware pill segmented control for compact 2–3 option desktop pickers.
class DesktopSegmentedControl<T> extends StatelessWidget {
  final List<DesktopSegmentOption<T>> options;
  final T selectedValue;
  final ValueChanged<T> onChanged;

  const DesktopSegmentedControl({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final outerRadius = context.tokens.isOriginal ? 12.0 : 8.0;
    final innerRadius = outerRadius - 3.0;

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(outerRadius),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in options)
            _DesktopSegmentItem<T>(
              option: option,
              isSelected: option.value == selectedValue,
              borderRadius: BorderRadius.circular(innerRadius),
              onTap: () {
                if (option.value != selectedValue) {
                  onChanged(option.value);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _DesktopSegmentItem<T> extends StatefulWidget {
  final DesktopSegmentOption<T> option;
  final bool isSelected;
  final BorderRadius borderRadius;
  final VoidCallback onTap;

  const _DesktopSegmentItem({
    required this.option,
    required this.isSelected,
    required this.borderRadius,
    required this.onTap,
  });

  @override
  State<_DesktopSegmentItem<T>> createState() => _DesktopSegmentItemState<T>();
}

class _DesktopSegmentItemState<T> extends State<_DesktopSegmentItem<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final opt = widget.option;
    final isSelected = widget.isSelected;
    final fgColor = isSelected ? colors.textPrimary : colors.textSecondary;

    Widget content = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? colors.surfaceElevated
                : (_hovered ? colors.hoverOverlay : Colors.transparent),
            borderRadius: widget.borderRadius,
            border: Border.all(
              color: isSelected ? colors.borderSubtle : Colors.transparent,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: colors.shadow.withValues(
                        alpha: colors.isDark ? 0.25 : 0.08,
                      ),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (opt.accentDot != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: opt.accentDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ] else if (opt.icon != null) ...[
                Icon(opt.icon, size: 14, color: fgColor),
                const SizedBox(width: 5),
              ],
              Text(
                opt.label,
                style: TextStyle(
                  color: fgColor,
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (opt.tooltip != null && opt.tooltip!.isNotEmpty) {
      content = Tooltip(message: opt.tooltip!, child: content);
    }

    return content;
  }
}

/// Option descriptor for [DesktopDropdownButton].
class DesktopDropdownOption<T> {
  final T value;
  final String label;

  const DesktopDropdownOption({
    required this.value,
    required this.label,
  });
}

/// Styled dropdown pill using [PopupMenuButton] to avoid Material underlines.
class DesktopDropdownButton<T> extends StatelessWidget {
  final T value;
  final List<DesktopDropdownOption<T>> options;
  final ValueChanged<T> onChanged;

  const DesktopDropdownButton({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final currentLabel = options
        .where((o) => o.value == value)
        .map((o) => o.label)
        .firstOrNull;
    final radius = BorderRadius.circular(context.tokens.isOriginal ? 10 : 8);

    return PopupMenuButton<T>(
      initialValue: value,
      onSelected: onChanged,
      tooltip: '',
      color: colors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.borderSubtle),
      ),
      itemBuilder: (menuContext) {
        final menuColors = menuContext.colors;
        return options.map((option) {
          final isSelected = option.value == value;
          return PopupMenuItem<T>(
            value: option.value,
            mouseCursor: SystemMouseCursors.click,
            height: 38,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    option.label,
                    style: TextStyle(
                      color: menuColors.textPrimary,
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 16,
                  child: isSelected
                      ? Icon(Icons.check_rounded, size: 16, color: primary)
                      : null,
                ),
              ],
            ),
          );
        }).toList(growable: false);
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: colors.inputFill,
            borderRadius: radius,
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                currentLabel ?? '',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact pill status indicator shared across desktop Settings sections.
class DesktopSettingsStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  final bool showDot;

  const DesktopSettingsStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.showDot = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Standardized inline alert banner rendered inside a [DesktopSettingsGroup].
class DesktopSettingsInlineBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color? textColor;
  final String message;

  const DesktopSettingsInlineBanner({
    super.key,
    required this.icon,
    required this.color,
    this.textColor,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: textColor ?? context.colors.textPrimary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

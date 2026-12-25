import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

class GenericSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeThumbColor;
  final Color? inactiveThumbColor;
  final Color? inactiveTrackColor;
  final AppStyle? style;

  const GenericSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeThumbColor,
    this.inactiveThumbColor,
    this.inactiveTrackColor,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? context.appStyle;
    final colors = context.colors;

    final Widget result = switch (effectiveStyle) {
      AppStyle.Original => () {
        final switchWidget = M3ESwitch(
          value: value,
          onChanged: onChanged,
          selectedIcon: Icon(
            Icons.check,
            color: onChanged != null
                ? (activeThumbColor ?? Theme.of(context).colorScheme.primary)
                : null,
          ),
        );
        if (activeThumbColor == null &&
            inactiveThumbColor == null &&
            inactiveTrackColor == null) {
          return switchWidget;
        }
        return Builder(
          builder: (innerContext) {
            final m3eTheme = M3ETheme.of(innerContext);
            final overridden = Theme.of(innerContext).colorScheme.copyWith(
              primary:
                  activeThumbColor ?? Theme.of(innerContext).colorScheme.primary,
              outline:
                  inactiveThumbColor ?? Theme.of(innerContext).colorScheme.outline,
              surfaceContainerHighest:
                  inactiveTrackColor ??
                  Theme.of(innerContext).colorScheme.surfaceContainerHighest,
            );
            return M3ETheme(
              data: m3eTheme.copyWith(
                colorScheme: M3EColorScheme.fromColorScheme(overridden),
              ),
              child: switchWidget,
            );
          },
        );
      }(),
      AppStyle.Spotify => Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: activeThumbColor ?? Theme.of(context).colorScheme.primary,
        inactiveThumbColor: inactiveThumbColor ?? colors.textMuted,
        inactiveTrackColor: inactiveTrackColor ?? colors.trackInactive,
      ),
      AppStyle.AppleMusic => () {
        final appleActive = Theme.of(context).colorScheme.primary;
        final enabled = onChanged != null;
        final glassSwitch = LiquidGlassSwitch(
          value: value,
          onChanged: onChanged ?? (_) {},
          activeColor: activeThumbColor ?? appleActive,
          inactiveColor: inactiveTrackColor ?? colors.trackInactive,
          thumbColor: inactiveThumbColor ?? Colors.white,
        );
        if (enabled) return glassSwitch;
        return IgnorePointer(
          child: Opacity(opacity: 0.5, child: glassSwitch),
        );
      }(),
    };

    return RepaintBoundary(child: result);
  }
}

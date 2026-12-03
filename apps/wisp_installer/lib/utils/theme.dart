import 'dart:io';

import 'package:material_ui/material_ui.dart';

@immutable
class InstallerColors extends ThemeExtension<InstallerColors> {
  final Brightness brightness;
  final Color canvas;
  final Color chrome;
  final Color sidebar;
  final Color surface;
  final Color surfaceElevated;
  final Color inputFill;
  final Color surfaceSubtle;
  final Color hoverOverlay;
  final Color borderSubtle;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color success;
  final Color warning;
  final Color danger;

  const InstallerColors({
    required this.brightness,
    required this.canvas,
    required this.chrome,
    required this.sidebar,
    required this.surface,
    required this.surfaceElevated,
    required this.inputFill,
    required this.surfaceSubtle,
    required this.hoverOverlay,
    required this.borderSubtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.warning,
    required this.danger,
  });

  bool get isDark => brightness == Brightness.dark;

  factory InstallerColors.fromBrightness(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const InstallerColors(
        brightness: Brightness.dark,
        canvas: Color(0xFF121212),
        chrome: Color(0xFF0C0C0E),
        sidebar: Color(0xFF101012),
        surface: Color(0xFF181818),
        surfaceElevated: Color(0xFF242424),
        inputFill: Color(0xFF26262A),
        surfaceSubtle: Color(0x0DFFFFFF),
        hoverOverlay: Color(0x14FFFFFF),
        borderSubtle: Color(0x1AFFFFFF),
        border: Color(0x33FFFFFF),
        textPrimary: Color(0xFFFFFFFF),
        textSecondary: Color(0xFFB3B3B3),
        textMuted: Color(0xFF7A7A7A),
        success: Color(0xFF22C55E),
        warning: Color(0xFFF59E0B),
        danger: Color(0xFFEF4444),
      );
    }

    return const InstallerColors(
      brightness: Brightness.light,
      canvas: Color(0xFFFFFFFF),
      chrome: Color(0xFFF2F2F5),
      sidebar: Color(0xFFF3F3F7),
      surface: Color(0xFFF4F4F8),
      surfaceElevated: Color(0xFFFFFFFF),
      inputFill: Color(0xFFE9E9F0),
      surfaceSubtle: Color(0x0A000000),
      hoverOverlay: Color(0x0F000000),
      borderSubtle: Color(0x17000000),
      border: Color(0x2E000000),
      textPrimary: Color(0xFF141416),
      textSecondary: Color(0xFF52525B),
      textMuted: Color(0xFF71717A),
      success: Color(0xFF16A34A),
      warning: Color(0xFFD97706),
      danger: Color(0xFFDC2626),
    );
  }

  @override
  ThemeExtension<InstallerColors> copyWith({
    Brightness? brightness,
    Color? canvas,
    Color? chrome,
    Color? sidebar,
    Color? surface,
    Color? surfaceElevated,
    Color? inputFill,
    Color? surfaceSubtle,
    Color? hoverOverlay,
    Color? borderSubtle,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? success,
    Color? warning,
    Color? danger,
  }) {
    return InstallerColors(
      brightness: brightness ?? this.brightness,
      canvas: canvas ?? this.canvas,
      chrome: chrome ?? this.chrome,
      sidebar: sidebar ?? this.sidebar,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      inputFill: inputFill ?? this.inputFill,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      hoverOverlay: hoverOverlay ?? this.hoverOverlay,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
    );
  }

  @override
  ThemeExtension<InstallerColors> lerp(
    covariant ThemeExtension<InstallerColors>? other,
    double t,
  ) {
    if (other is! InstallerColors) return this;
    return InstallerColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      chrome: Color.lerp(chrome, other.chrome, t) ?? chrome,
      sidebar: Color.lerp(sidebar, other.sidebar, t) ?? sidebar,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
      inputFill: Color.lerp(inputFill, other.inputFill, t) ?? inputFill,
      surfaceSubtle:
          Color.lerp(surfaceSubtle, other.surfaceSubtle, t) ?? surfaceSubtle,
      hoverOverlay:
          Color.lerp(hoverOverlay, other.hoverOverlay, t) ?? hoverOverlay,
      borderSubtle:
          Color.lerp(borderSubtle, other.borderSubtle, t) ?? borderSubtle,
      border: Color.lerp(border, other.border, t) ?? border,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
      success: Color.lerp(success, other.success, t) ?? success,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
    );
  }
}

extension InstallerThemeContext on BuildContext {
  InstallerColors get installerColors =>
      Theme.of(this).extension<InstallerColors>() ??
      InstallerColors.fromBrightness(Theme.of(this).brightness);
}

class AppTheme {
  AppTheme._();

  static const Color brandColor = Color(0xFF0096FF);
  static const Color lightBrandColor = Color(0xFF0077CC);

  static ThemeData dark() => _build(Brightness.dark);
  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final colors = InstallerColors.fromBrightness(brightness);
    final primary = brightness == Brightness.dark
        ? brandColor
        : lightBrandColor;

    final scheme =
        (brightness == Brightness.dark
                ? ColorScheme.dark(
                    primary: primary,
                    secondary: primary,
                    surface: colors.canvas,
                    onPrimary: Colors.white,
                    onSecondary: Colors.white,
                    onSurface: colors.textPrimary,
                    error: colors.danger,
                  )
                : ColorScheme.light(
                    primary: primary,
                    secondary: primary,
                    surface: colors.canvas,
                    onPrimary: Colors.white,
                    onSecondary: Colors.white,
                    onSurface: colors.textPrimary,
                    error: colors.danger,
                  ))
            .copyWith(
              surfaceContainerLowest: colors.chrome,
              surfaceContainerLow: colors.sidebar,
              surfaceContainer: colors.surface,
              surfaceContainerHigh: colors.surfaceElevated,
              surfaceContainerHighest: colors.inputFill,
              onSurfaceVariant: colors.textSecondary,
              outline: colors.border,
              outlineVariant: colors.borderSubtle,
            );

    const clickableCursor = WidgetStatePropertyAll<MouseCursor>(
      SystemMouseCursors.click,
    );

    final fontFamily = Platform.isMacOS ? 'SF Pro' : 'Google Sans';

    return ThemeData(
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      package: 'wisp_assets',
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      cardColor: colors.surface,
      dividerColor: colors.borderSubtle,
      dividerTheme: DividerThemeData(
        color: colors.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.borderSubtle),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.surfaceElevated,
        contentTextStyle: TextStyle(color: colors.textPrimary, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: colors.borderSubtle),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          mouseCursor: clickableCursor,
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          mouseCursor: clickableCursor,
          foregroundColor: const WidgetStatePropertyAll(Colors.white),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          mouseCursor: clickableCursor,
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          mouseCursor: clickableCursor,
          side: WidgetStatePropertyAll(BorderSide(color: colors.border)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
        ),
      ),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(mouseCursor: clickableCursor),
      ),
      checkboxTheme: CheckboxThemeData(
        mouseCursor: clickableCursor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        side: BorderSide(color: colors.border, width: 1.5),
      ),
      listTileTheme: const ListTileThemeData(
        mouseCursor: clickableCursor,
        style: ListTileStyle.drawer,
      ),
      useMaterial3: true,
      extensions: [colors],
    );
  }
}

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Design tokens for Noklyr's Editorial Technical Minimalist Dark/Light aesthetic.
abstract final class NoklyrColors {
  // Dark palette (stratified obsidian/slate surfaces with crisp hairlines)
  static const darkBackground = Color(0xFF0A0B0E);
  static const darkSurface = Color(0xFF12141A);
  static const darkSurfaceElevated = Color(0xFF1A1D26);
  static const darkBorder = Color(0xFF262A36);
  static const darkBorderSubtle = Color(0xFF1D202A);
  static const darkTextPrimary = Color(0xFFF3F4F6);
  static const darkTextSecondary = Color(0xFF9499A8);
  static const darkAccent = Color(0xFF6384FF);
  static const darkAccentSubtle = Color(0x1F6384FF);

  // Light palette (clean gallery zinc surfaces with crisp borders)
  static const lightBackground = Color(0xFFF7F8FA);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFEEF0F5);
  static const lightBorder = Color(0xFFDFE3EC);
  static const lightBorderSubtle = Color(0xFFEBEFF5);
  static const lightTextPrimary = Color(0xFF111318);
  static const lightTextSecondary = Color(0xFF5C6270);
  static const lightAccent = Color(0xFF2F5BEA);
  static const lightAccentSubtle = Color(0x142F5BEA);
}

/// Semantic WCAG AA tokens adapted separately for Dark and Light themes.
@immutable
class NoklyrSemanticColors extends ThemeExtension<NoklyrSemanticColors> {
  const NoklyrSemanticColors({
    required this.accent,
    required this.accentMuted,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.danger,
    required this.dangerBg,
    required this.info,
    required this.infoBg,
    required this.surfaceElevated,
    required this.borderSubtle,
    required this.codeBackground,
  });

  final Color accent;
  final Color accentMuted;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color danger;
  final Color dangerBg;
  final Color info;
  final Color infoBg;
  final Color surfaceElevated;
  final Color borderSubtle;
  final Color codeBackground;

  static const dark = NoklyrSemanticColors(
    accent: NoklyrColors.darkAccent,
    accentMuted: NoklyrColors.darkAccentSubtle,
    success: Color(0xFF34D399),
    successBg: Color(0x1A34D399),
    warning: Color(0xFFFBBF24),
    warningBg: Color(0x1AFBBF24),
    danger: Color(0xFFF87171),
    dangerBg: Color(0x1AF87171),
    info: Color(0xFF60A5FA),
    infoBg: Color(0x1A60A5FA),
    surfaceElevated: NoklyrColors.darkSurfaceElevated,
    borderSubtle: NoklyrColors.darkBorderSubtle,
    codeBackground: Color(0xFF0E1016),
  );

  static const light = NoklyrSemanticColors(
    accent: NoklyrColors.lightAccent,
    accentMuted: NoklyrColors.lightAccentSubtle,
    success: Color(0xFF0E7C53),
    successBg: Color(0x140E7C53),
    warning: Color(0xFF9A5B00),
    warningBg: Color(0x149A5B00),
    danger: Color(0xFFC82333),
    dangerBg: Color(0x14C82333),
    info: Color(0xFF1D56C6),
    infoBg: Color(0x141D56C6),
    surfaceElevated: NoklyrColors.lightSurfaceElevated,
    borderSubtle: NoklyrColors.lightBorderSubtle,
    codeBackground: Color(0xFFF1F3F8),
  );

  @override
  NoklyrSemanticColors copyWith({
    Color? accent,
    Color? accentMuted,
    Color? success,
    Color? successBg,
    Color? warning,
    Color? warningBg,
    Color? danger,
    Color? dangerBg,
    Color? info,
    Color? infoBg,
    Color? surfaceElevated,
    Color? borderSubtle,
    Color? codeBackground,
  }) {
    return NoklyrSemanticColors(
      accent: accent ?? this.accent,
      accentMuted: accentMuted ?? this.accentMuted,
      success: success ?? this.success,
      successBg: successBg ?? this.successBg,
      warning: warning ?? this.warning,
      warningBg: warningBg ?? this.warningBg,
      danger: danger ?? this.danger,
      dangerBg: dangerBg ?? this.dangerBg,
      info: info ?? this.info,
      infoBg: infoBg ?? this.infoBg,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      codeBackground: codeBackground ?? this.codeBackground,
    );
  }

  @override
  NoklyrSemanticColors lerp(
    covariant ThemeExtension<NoklyrSemanticColors>? other,
    double t,
  ) {
    if (other is! NoklyrSemanticColors) return this;
    return NoklyrSemanticColors(
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentMuted: Color.lerp(accentMuted, other.accentMuted, t) ?? accentMuted,
      success: Color.lerp(success, other.success, t) ?? success,
      successBg: Color.lerp(successBg, other.successBg, t) ?? successBg,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      warningBg: Color.lerp(warningBg, other.warningBg, t) ?? warningBg,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      dangerBg: Color.lerp(dangerBg, other.dangerBg, t) ?? dangerBg,
      info: Color.lerp(info, other.info, t) ?? info,
      infoBg: Color.lerp(infoBg, other.infoBg, t) ?? infoBg,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
      borderSubtle:
          Color.lerp(borderSubtle, other.borderSubtle, t) ?? borderSubtle,
      codeBackground:
          Color.lerp(codeBackground, other.codeBackground, t) ?? codeBackground,
    );
  }
}

/// Controls the active [ThemeMode] for the application.
class ThemeController extends ChangeNotifier {
  ThemeController({ThemeMode initialMode = ThemeMode.dark})
    : _mode = initialMode;

  ThemeMode _mode;
  ThemeMode get mode => _mode;

  bool get isDark => _mode == ThemeMode.dark;

  void setMode(ThemeMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
  }

  void toggle() {
    setMode(_mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  }
}

/// Builds the Editorial Technical Minimalist Dark and Light [ThemeData] for Noklyr.
abstract final class NoklyrTheme {
  static const String monoFontFamily = 'JetBrainsMono';

  static NoklyrSemanticColors semantic(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<NoklyrSemanticColors>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark
        ? NoklyrSemanticColors.dark
        : NoklyrSemanticColors.light;
  }

  static SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: isDark
          ? NoklyrColors.darkBackground
          : NoklyrColors.lightBackground,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  static TextStyle monoStyle(BuildContext context, {double fontSize = 12}) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return TextStyle(
      fontFamily: monoFontFamily,
      fontSize: fontSize,
      color: color,
      letterSpacing: 0.15,
    );
  }

  static ThemeData dark() {
    const sem = NoklyrSemanticColors.dark;
    final colorScheme = ColorScheme.dark(
      surface: NoklyrColors.darkSurface,
      onSurface: NoklyrColors.darkTextPrimary,
      onSurfaceVariant: NoklyrColors.darkTextSecondary,
      primary: NoklyrColors.darkTextPrimary,
      onPrimary: NoklyrColors.darkBackground,
      secondary: sem.accent,
      onSecondary: Colors.white,
      error: sem.danger,
      onError: NoklyrColors.darkBackground,
      outline: NoklyrColors.darkBorder,
      outlineVariant: NoklyrColors.darkBorderSubtle,
      surfaceContainerHighest: NoklyrColors.darkSurfaceElevated,
    );

    return _buildTheme(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      semantic: sem,
      scaffoldBackground: NoklyrColors.darkBackground,
      borderColor: NoklyrColors.darkBorder,
    );
  }

  static ThemeData light() {
    const sem = NoklyrSemanticColors.light;
    final colorScheme = ColorScheme.light(
      surface: NoklyrColors.lightSurface,
      onSurface: NoklyrColors.lightTextPrimary,
      onSurfaceVariant: NoklyrColors.lightTextSecondary,
      primary: NoklyrColors.lightTextPrimary,
      onPrimary: NoklyrColors.lightSurface,
      secondary: sem.accent,
      onSecondary: Colors.white,
      error: sem.danger,
      onError: Colors.white,
      outline: NoklyrColors.lightBorder,
      outlineVariant: NoklyrColors.lightBorderSubtle,
      surfaceContainerHighest: NoklyrColors.lightSurfaceElevated,
    );

    return _buildTheme(
      brightness: Brightness.light,
      colorScheme: colorScheme,
      semantic: sem,
      scaffoldBackground: NoklyrColors.lightBackground,
      borderColor: NoklyrColors.lightBorder,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required NoklyrSemanticColors semantic,
    required Color scaffoldBackground,
    required Color borderColor,
  }) {
    final textTheme = TextTheme(
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.35,
        color: colorScheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: colorScheme.onSurface,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: colorScheme.onSurface,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: colorScheme.onSurface,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        height: 1.4,
        color: colorScheme.onSurfaceVariant,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colorScheme.onSurface,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: colorScheme.onSurfaceVariant,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      textTheme: textTheme,
      extensions: [semantic],
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBackground,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyleFor(brightness),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 17.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.25,
        ),
        shape: Border(
          bottom: BorderSide(color: borderColor, width: 1),
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: borderColor,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colorScheme.onSurface,
        contentTextStyle: TextStyle(
          color: colorScheme.surface,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: semantic.accentMuted,
        elevation: 0,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? semantic.accent
                : colorScheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected
                ? semantic.accent
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surfaceContainerHighest,
        selectedColor: semantic.accentMuted,
        side: BorderSide(color: borderColor, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return colorScheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return semantic.accent;
          return colorScheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return borderColor;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: semantic.accent,
        thumbColor: semantic.accent,
        inactiveTrackColor: borderColor,
        overlayColor: semantic.accentMuted,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: semantic.accent,
        linearTrackColor: borderColor,
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          side: BorderSide(color: borderColor, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: semantic.accent, width: 1.4),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

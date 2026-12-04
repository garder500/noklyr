import 'package:material_ui/material_ui.dart';

/// Design tokens for Noklyr's obsidian monochrome Dark/Light aesthetic.
abstract final class NoklyrColors {
  // Dark palette (true neutral obsidian charcoal with razor-thin hairlines)
  static const darkBackground = Color(0xFF0B0B0D);
  static const darkSurface = Color(0xFF121215);
  static const darkSurfaceElevated = Color(0xFF18181C);
  static const darkBorder = Color(0xFF232329);
  static const darkTextPrimary = Color(0xFFF4F4F6);
  static const darkTextSecondary = Color(0xFF8E8E98);

  // Light palette
  static const lightBackground = Color(0xFFFAFAFB);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFF3F3F6);
  static const lightBorder = Color(0xFFE2E2E8);
  static const lightTextPrimary = Color(0xFF0B0B0D);
  static const lightTextSecondary = Color(0xFF63636E);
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

/// Builds the monochrome Dark and Light [ThemeData] for Noklyr.
abstract final class NoklyrTheme {
  static const String monoFontFamily = 'monospace';

  static TextStyle monoStyle(BuildContext context, {double fontSize = 12}) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return TextStyle(
      fontFamily: monoFontFamily,
      fontSize: fontSize,
      color: color,
      letterSpacing: 0.2,
    );
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme.dark(
      surface: NoklyrColors.darkSurface,
      onSurface: NoklyrColors.darkTextPrimary,
      onSurfaceVariant: NoklyrColors.darkTextSecondary,
      primary: NoklyrColors.darkTextPrimary,
      onPrimary: NoklyrColors.darkBackground,
      secondary: NoklyrColors.darkTextSecondary,
      onSecondary: NoklyrColors.darkBackground,
      outline: NoklyrColors.darkBorder,
      outlineVariant: NoklyrColors.darkBorder,
      surfaceContainerHighest: NoklyrColors.darkSurfaceElevated,
    );

    return _buildTheme(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackground: NoklyrColors.darkBackground,
      borderColor: NoklyrColors.darkBorder,
    );
  }

  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      surface: NoklyrColors.lightSurface,
      onSurface: NoklyrColors.lightTextPrimary,
      onSurfaceVariant: NoklyrColors.lightTextSecondary,
      primary: NoklyrColors.lightTextPrimary,
      onPrimary: NoklyrColors.lightBackground,
      secondary: NoklyrColors.lightTextSecondary,
      onSecondary: NoklyrColors.lightBackground,
      outline: NoklyrColors.lightBorder,
      outlineVariant: NoklyrColors.lightBorder,
      surfaceContainerHighest: NoklyrColors.lightSurfaceElevated,
    );

    return _buildTheme(
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackground: NoklyrColors.lightBackground,
      borderColor: NoklyrColors.lightBorder,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required Color scaffoldBackground,
    required Color borderColor,
  }) {
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBackground,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        shape: Border(
          bottom: BorderSide(color: borderColor, width: 1),
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scaffoldBackground,
        indicatorColor: colorScheme.surfaceContainerHighest,
        elevation: 0,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          side: BorderSide(color: borderColor, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: colorScheme.onSurface, width: 1.2),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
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

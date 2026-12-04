import 'package:material_ui/material_ui.dart';

/// Design tokens for Noklyr's monochrome Dark/Light aesthetic.
abstract final class NoklyrColors {
  // Dark palette
  static const darkBackground = Color(0xFF0B0D10);
  static const darkSurface = Color(0xFF12151A);
  static const darkSurfaceElevated = Color(0xFF181C23);
  static const darkBorder = Color(0xFF242A33);
  static const darkTextPrimary = Color(0xFFF3F5F7);
  static const darkTextSecondary = Color(0xFF8C95A4);

  // Light palette
  static const lightBackground = Color(0xFFFAFAFA);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFF2F3F5);
  static const lightBorder = Color(0xFFE2E5EA);
  static const lightTextPrimary = Color(0xFF0B0D10);
  static const lightTextSecondary = Color(0xFF5D6675);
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
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scaffoldBackground,
        indicatorColor: colorScheme.surfaceContainerHighest,
        elevation: 0,
        height: 68,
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
            size: 22,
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
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
          borderSide: BorderSide(color: colorScheme.onSurface, width: 1.4),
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

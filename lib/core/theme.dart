import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Brand colours, taken from the approved mockups.
abstract final class AppColors {
  static const brown = Color(0xFF833900);
  static const brownDark = Color(0xFF5C2800);
  static const peach = Color(0xFFFFDBC9);
  static const peachLight = Color(0xFFFFEDE3);
  static const cream = Color(0xFFFBF7F3);
  static const border = Color(0xFFEADFD6);
  static const divider = Color(0xFFF1E8E1);
  static const ink = Color(0xFF2A1A12);
  static const muted = Color(0xFF6E5A4E);
  static const checked = Color(0xFF3F6B3A);

  /// Tints used behind recipes that have no photo yet.
  static const photoTints = <Color>[
    Color(0xFFF3C9A8),
    Color(0xFFF6E1A6),
    Color(0xFFCFE0C3),
    Color(0xFFD8D4EE),
    Color(0xFFE9D3BE),
    Color(0xFFF2B9AE),
  ];

  static Color tintFor(String id) =>
      photoTints[id.hashCode.abs() % photoTints.length];
}

/// The "Caitlyn's Cookbook" wordmark font.
TextStyle wordmarkStyle({double size = 38, Color color = Colors.white}) =>
    GoogleFonts.lobster(fontSize: size, color: color);

ThemeData buildTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.brown,
    brightness: brightness,
  ).copyWith(
    primary: isLight ? AppColors.brown : null,
    onPrimary: isLight ? Colors.white : null,
    primaryContainer: isLight ? AppColors.peach : null,
    onPrimaryContainer: isLight ? AppColors.brownDark : null,
    surface: isLight ? AppColors.cream : null,
    onSurface: isLight ? AppColors.ink : null,
    onSurfaceVariant: isLight ? AppColors.muted : null,
    outlineVariant: isLight ? AppColors.border : null,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
  );

  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: GoogleFonts.latoTextTheme(base.textTheme).apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: isLight ? Colors.white : scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      height: 72,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(44),
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.primary, width: 1.5),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

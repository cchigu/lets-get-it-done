import 'package:material_ui/material_ui.dart';

const _fallbackAccent = Color(0xFF4A7FD8);

ThemeData buildTheme(Brightness brightness, Color? accent) {
  final scheme = ColorScheme.fromSeed(
    seedColor: accent ?? _fallbackAccent,
    brightness: brightness,
  );
  final dark = brightness == Brightness.dark;
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    // Pure black in dark mode suits the S23 Ultra's OLED screen.
    scaffoldBackgroundColor: dark ? Colors.black : scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? Colors.black : scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xFF121212) : scheme.surface,
      showDragHandle: true,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: const CircleBorder(),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

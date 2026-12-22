import 'package:flutter/material.dart';

/// Minimalist Dark Monochromatic design system for Ember Engine.
///
/// Follows "Minimal Surface, Maximum Control" guidelines (Zed / Linear / Blender):
/// - Surface 0 (Viewport canvas): `#121316`
/// - Surface Input (Recessed fields): `#15171C`
/// - Surface 1 (Side panels / drawers): `#18191E`
/// - Surface Elevated (Panel headers / HUDs / toolbars): `#1D1F26`
/// - Surface 2 (Cards / raised pills): `#22242B`
/// - Accent 2D (Flame Teal): `#00F5D4`
/// - Accent 3D (Ember Indigo): `#6366F1`
class EmberTheme {
  // Surface Colors
  static const Color surfaceCanvas = Color(0xFF121316);
  static const Color surfaceInput = Color(0xFF15171C);
  static const Color surfacePanel = Color(0xFF18191E);
  static const Color surfaceElevated = Color(0xFF1D1F26);
  static const Color surfaceCard = Color(0xFF22242B);
  static const Color surfaceHover = Color(0xFF2A2D36);
  static const Color surfaceActive = Color(0xFF333642);

  // Border & Dividers
  static const Color borderSubtle = Color(0xFF252730);
  static const Color borderMedium = Color(0xFF2C2E38);
  static const Color borderHighlight = Color(0xFF3D4150);

  // Accent Colors
  static const Color accentFlame = Color(0xFF00F5D4); // 2D Flame Teal
  static const Color accentEmber = Color(0xFF6366F1); // 3D Ember Indigo
  static const Color accentEmberFill = Color(0xFF4F46E5); // High-contrast button fill for white text
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color accentGreen = Color(0xFF22C55E);
  static const Color accentRed = Color(0xFFEF4444);
  static const Color accentRedFill = Color(0xFFB91C1C); // High-contrast error SnackBar/badge fill
  static const Color accentBlue = Color(0xFF3B82F6);

  // Simulation Mode Tints
  static const Color playModeTint = Color(0xFF22C55E);
  static const Color pauseModeTint = Color(0xFFF59E0B);

  // Text Colors
  static const Color textPrimary = Color(0xFFE2E8F0);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF8596AC);
  static const Color textDark = Color(0xFF121316);

  // Radii
  static const double radiusSm = 4.0;
  static const double radiusMd = 6.0;
  static const double radiusLg = 10.0;

  // Convenience Aliases for Workstation & Launcher
  static const Color panelBg = surfacePanel;
  static const Color canvasBg = surfaceCanvas;
  static const Color surfaceBg = surfaceCard;
  static const Color borderMuted = borderMedium;
  static const Color emberOrange = accentAmber;

  /// Mode-aware primary accent (Flame Teal for 2D, Ember Indigo for 3D).
  static Color modeAccent(bool is2D) => is2D ? accentFlame : accentEmber;

  // Typography Styles
  static const TextStyle codeStyle = TextStyle(
    fontFamily: 'monospace',
    fontSize: 11,
    color: textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle monoSmallStyle = TextStyle(
    fontFamily: 'monospace',
    fontSize: 10,
    color: textSecondary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle labelStyle = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
    color: textSecondary,
  );

  static const TextStyle panelTitleStyle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.4,
    color: textPrimary,
  );

  static const TextStyle mutedStyle = TextStyle(
    fontSize: 10,
    color: textMuted,
  );

  static const TextStyle headerStyle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
    color: textSecondary,
  );

  static ThemeData get darkTheme {
    const scheme = ColorScheme.dark(
      surface: surfacePanel,
      surfaceContainerLowest: surfaceCanvas,
      surfaceContainerLow: surfaceInput,
      surfaceContainer: surfaceElevated,
      surfaceContainerHigh: surfaceCard,
      surfaceContainerHighest: surfaceHover,
      primary: accentEmber,
      secondary: accentFlame,
      error: accentRed,
      outline: borderMedium,
      outlineVariant: borderSubtle,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      onPrimary: Colors.white,
      onSecondary: textDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: surfaceCanvas,
      primaryColor: accentEmber,
      canvasColor: surfacePanel,
      cardColor: surfaceCard,
      dividerColor: borderMedium,
      colorScheme: scheme,
      dividerTheme: const DividerThemeData(
        color: borderSubtle,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceElevated,
        elevation: 16,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: const BorderSide(color: borderMedium),
        ),
        titleTextStyle: const TextStyle(
          color: textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
        contentTextStyle: const TextStyle(
          color: textSecondary,
          fontSize: 12,
          height: 1.4,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceElevated,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderHighlight),
        ),
        textStyle: const TextStyle(color: textPrimary, fontSize: 11),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceInput,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        hintStyle: const TextStyle(color: textMuted, fontSize: 11),
        labelStyle: const TextStyle(color: textSecondary, fontSize: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: accentEmber),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: accentRed),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accentEmberFill,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accentEmberFill,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return accentEmber.withValues(alpha: 0.22);
            }
            return surfaceInput;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return textPrimary;
            return textSecondary;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const BorderSide(color: accentEmber);
            }
            return const BorderSide(color: borderSubtle);
          }),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm),
            ),
          ),
          textStyle: WidgetStateProperty.all(
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: surfaceElevated,
        contentTextStyle: const TextStyle(color: textPrimary, fontSize: 12),
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderHighlight),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(borderHighlight),
        thickness: WidgetStateProperty.all(5),
        radius: const Radius.circular(3),
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: surfaceElevated,
          borderRadius: BorderRadius.all(Radius.circular(radiusSm)),
          border: Border.fromBorderSide(BorderSide(color: borderHighlight)),
        ),
        textStyle: TextStyle(color: textPrimary, fontSize: 11),
      ),
    );
  }
}

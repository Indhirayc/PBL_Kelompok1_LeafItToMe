import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';

@immutable
class LeafThemeColors extends ThemeExtension<LeafThemeColors> {
  const LeafThemeColors({
    required this.backgroundSecondary,
    required this.cardPrimary,
    required this.cardSecondary,
    required this.heading,
    required this.bodyText,
    required this.secondaryText,
    required this.border,
    required this.divider,
    required this.accentSurface,
    this.emeraldAccent = AppColors.emeraldAccent,
    this.tealAccent = AppColors.tealAccent,
    this.softBlue = AppColors.softBlue,
    this.warmAmber = AppColors.warmAmber,
  });

  final Color backgroundSecondary;
  final Color cardPrimary;
  final Color cardSecondary;
  final Color heading;
  final Color bodyText;
  final Color secondaryText;
  final Color border;
  final Color divider;
  final Color accentSurface;
  final Color emeraldAccent;
  final Color tealAccent;
  final Color softBlue;
  final Color warmAmber;

  static const LeafThemeColors light = LeafThemeColors(
    backgroundSecondary: AppColors.backgroundSecondary,
    cardPrimary: Colors.white,
    cardSecondary: AppColors.cardSecondary,
    heading: AppColors.darkGreen,
    bodyText: AppColors.bodyText,
    secondaryText: AppColors.secondaryText,
    border: AppColors.border,
    divider: AppColors.divider,
    accentSurface: Color(0xFFEAF5EE),
    emeraldAccent: AppColors.emeraldAccent,
    tealAccent: AppColors.tealAccent,
    softBlue: AppColors.softBlue,
    warmAmber: AppColors.warmAmber,
  );

  static const LeafThemeColors dark = LeafThemeColors(
    backgroundSecondary: AppColors.darkBackgroundSecondary,
    cardPrimary: AppColors.darkSurface,
    cardSecondary: AppColors.darkSurfaceElevated,
    heading: AppColors.darkPrimaryText,
    bodyText: AppColors.darkBodyText,
    secondaryText: AppColors.darkSecondaryText,
    border: AppColors.darkBorder,
    divider: AppColors.darkDivider,
    accentSurface: Color(0xFF1E352D),
    emeraldAccent: AppColors.darkSecondaryGreen,
    tealAccent: AppColors.darkTealAccent,
    softBlue: AppColors.darkSoftBlue,
    warmAmber: AppColors.darkWarmAmber,
  );

  @override
  LeafThemeColors copyWith({
    Color? backgroundSecondary,
    Color? cardPrimary,
    Color? cardSecondary,
    Color? heading,
    Color? bodyText,
    Color? secondaryText,
    Color? border,
    Color? divider,
    Color? accentSurface,
  }) {
    return LeafThemeColors(
      backgroundSecondary: backgroundSecondary ?? this.backgroundSecondary,
      cardPrimary: cardPrimary ?? this.cardPrimary,
      cardSecondary: cardSecondary ?? this.cardSecondary,
      heading: heading ?? this.heading,
      bodyText: bodyText ?? this.bodyText,
      secondaryText: secondaryText ?? this.secondaryText,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      accentSurface: accentSurface ?? this.accentSurface,
    );
  }

  @override
  LeafThemeColors lerp(covariant ThemeExtension<LeafThemeColors>? other, double t) {
    if (other is! LeafThemeColors) return this;
    return LeafThemeColors(
      backgroundSecondary: Color.lerp(backgroundSecondary, other.backgroundSecondary, t)!,
      cardPrimary: Color.lerp(cardPrimary, other.cardPrimary, t)!,
      cardSecondary: Color.lerp(cardSecondary, other.cardSecondary, t)!,
      heading: Color.lerp(heading, other.heading, t)!,
      bodyText: Color.lerp(bodyText, other.bodyText, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      accentSurface: Color.lerp(accentSurface, other.accentSurface, t)!,
    );
  }
}

abstract final class AppTheme {
  static final ThemeData light = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: const ColorScheme.light(
      primary: AppColors.primaryGreen,
      onPrimary: Colors.white,
      secondary: AppColors.tealAccent,
      onSecondary: Colors.white,
      tertiary: AppColors.warmAmber,
      onTertiary: Colors.white,
      surface: Colors.white,
      surfaceContainerLow: AppColors.backgroundSecondary,
      surfaceContainerHigh: AppColors.cardSecondary,
      onSurface: AppColors.darkGreen,
      onSurfaceVariant: AppColors.secondaryText,
      outlineVariant: AppColors.border,
      error: AppColors.error,
      onError: Colors.white,
    ),
    scaffoldBackgroundColor: AppColors.background,
    extensions: const <ThemeExtension<dynamic>>[LeafThemeColors.light],
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: AppColors.darkGreen,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.divider,
      thickness: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.backgroundSecondary,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: AppColors.primaryGreen,
          width: 1.5,
        ),
      ),
    ),
  );

  static final ThemeData dark = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.darkPrimaryGreen,
      onPrimary: Color(0xFF0A2213),
      secondary: AppColors.darkTealAccent,
      onSecondary: Color(0xFF092320),
      tertiary: AppColors.darkWarmAmber,
      onTertiary: Color(0xFF2B1C06),
      surface: AppColors.darkSurface,
      surfaceContainerLow: AppColors.darkBackgroundSecondary,
      surfaceContainerHigh: AppColors.darkSurfaceElevated,
      onSurface: AppColors.darkPrimaryText,
      onSurfaceVariant: AppColors.darkSecondaryText,
      outlineVariant: AppColors.darkBorder,
      error: AppColors.darkError,
      onError: Color(0xFF2B0B0B),
    ),
    scaffoldBackgroundColor: AppColors.darkBackground,
    extensions: const <ThemeExtension<dynamic>>[LeafThemeColors.dark],
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.darkBackgroundSecondary,
      foregroundColor: AppColors.darkPrimaryText,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
    ),
    cardTheme: CardThemeData(
      color: AppColors.darkSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.darkBorder),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.darkDivider,
      thickness: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.darkSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.darkSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.darkPrimaryGreen,
      linearTrackColor: AppColors.darkSurfaceElevated,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.darkSurfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.darkBorder),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.darkBackgroundSecondary,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.darkBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.darkBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: AppColors.darkPrimaryGreen,
          width: 1.5,
        ),
      ),
    ),
  );
}

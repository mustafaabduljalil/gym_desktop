import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Exact 1-to-1 Flutter ThemeExtension port of Dumbbell Web Design System
/// (`resources/js/dashboard/styles/dashboard.css`).
@immutable
class DumbbellTokens extends ThemeExtension<DumbbellTokens> {
  const DumbbellTokens({
    required this.paper,
    required this.backdrop,
    required this.stage,
    required this.sheet,
    required this.panel,
    required this.raise,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.rule,
    required this.ruleStrong,
    required this.side,
    required this.sideInk,
    required this.sideRule,
    required this.accent,
    required this.accentInk,
    required this.danger,
    required this.success,
    required this.caution,
  });

  final Color paper;
  final Color backdrop;
  final Color stage;
  final Color sheet;
  final Color panel;
  final Color raise;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color rule;
  final Color ruleStrong;
  final Color side;
  final Color sideInk;
  final Color sideRule;
  final Color accent;
  final Color accentInk;
  final Color danger;
  final Color success;
  final Color caution;

  static DumbbellTokens light({Color accent = const Color(0xFFFFD400)}) =>
      DumbbellTokens(
        paper: const Color(0xFFF4F4F1),
        backdrop: const Color(0xFFE4E4DE),
        stage: const Color(0xFFE9E9E3),
        sheet: const Color(0xFFFFFFFF),
        panel: const Color(0xFFFFFFFF),
        raise: const Color(0xFFECECE6),
        ink: const Color(0xFF0B0B0B),
        ink2: const Color(0xFF3A3A38),
        ink3: const Color(0xFF63635E),
        rule: const Color(0xFFE2E2DC),
        ruleStrong: const Color(0xFFB3B3AB),
        side: const Color(0xFF0B0B0B),
        sideInk: const Color(0xFFFFFFFF),
        sideRule: const Color(0xFF2A2A2A),
        accent: accent,
        accentInk: const Color(0xFF0B0B0B),
        danger: const Color(0xFFD63A1F),
        success: const Color(0xFF4A8F12),
        caution: const Color(0xFFC2620A),
      );

  static DumbbellTokens dark({Color accent = const Color(0xFFFFD400)}) =>
      DumbbellTokens(
        paper: const Color(0xFF080808),
        backdrop: const Color(0xFF000000),
        stage: const Color(0xFF161616),
        sheet: const Color(0xFF1F1F1F),
        panel: const Color(0xFF262626),
        raise: const Color(0xFF2A2A2A),
        ink: const Color(0xFFF4F4F1),
        ink2: const Color(0xFFC7C7C0),
        ink3: const Color(0xFF9A9A93),
        rule: const Color(0xFF2A2A2A),
        ruleStrong: const Color(0xFF4D4D4A),
        side: const Color(0xFF0E0E0E),
        sideInk: const Color(0xFFFFFFFF),
        sideRule: const Color(0xFF222222),
        accent: accent,
        accentInk: const Color(0xFF0B0B0B),
        danger: const Color(0xFFEE4B2F),
        success: const Color(0xFF9EF051),
        caution: const Color(0xFFFF9F1C),
      );

  @override
  DumbbellTokens copyWith({Color? accent}) => DumbbellTokens(
        paper: paper,
        backdrop: backdrop,
        stage: stage,
        sheet: sheet,
        panel: panel,
        raise: raise,
        ink: ink,
        ink2: ink2,
        ink3: ink3,
        rule: rule,
        ruleStrong: ruleStrong,
        side: side,
        sideInk: sideInk,
        sideRule: sideRule,
        accent: accent ?? this.accent,
        accentInk: accentInk,
        danger: danger,
        success: success,
        caution: caution,
      );

  @override
  DumbbellTokens lerp(ThemeExtension<DumbbellTokens>? other, double t) {
    if (other is! DumbbellTokens) return this;
    return DumbbellTokens(
      paper: Color.lerp(paper, other.paper, t)!,
      backdrop: Color.lerp(backdrop, other.backdrop, t)!,
      stage: Color.lerp(stage, other.stage, t)!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      raise: Color.lerp(raise, other.raise, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      rule: Color.lerp(rule, other.rule, t)!,
      ruleStrong: Color.lerp(ruleStrong, other.ruleStrong, t)!,
      side: Color.lerp(side, other.side, t)!,
      sideInk: Color.lerp(sideInk, other.sideInk, t)!,
      sideRule: Color.lerp(sideRule, other.sideRule, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
      caution: Color.lerp(caution, other.caution, t)!,
    );
  }
}

class DumbbellTheme {
  static Color parseBrandHex(String? hex) {
    if (hex == null || hex.isEmpty) return const Color(0xFFFFD400);
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    }
    return const Color(0xFFFFD400);
  }

  static final Map<String, ThemeData> _themeCache = {};
  static TextTheme? _cairoLightCache;
  static TextTheme? _cairoDarkCache;
  static final TextStyle _barlowBase = GoogleFonts.barlowCondensed(
    fontWeight: FontWeight.w800,
    height: 1.05,
  );
  static final TextStyle _cairoBold13 = GoogleFonts.cairo(fontWeight: FontWeight.w800, fontSize: 13);
  static final TextStyle _cairoSemi13 = GoogleFonts.cairo(fontWeight: FontWeight.w700, fontSize: 13);

  static TextStyle scoreStyle(
    BuildContext context, {
    double fontSize = 28,
    Color? color,
  }) {
    final t = context.tokens;
    return _barlowBase.copyWith(
      fontSize: fontSize,
      color: color ?? t.ink,
    );
  }

  static ThemeData build({
    required Brightness brightness,
    Color accentColor = const Color(0xFFFFD400),
  }) {
    final key = '${brightness.name}:${accentColor.toARGB32()}';
    final cached = _themeCache[key];
    if (cached != null) return cached;

    final isDark = brightness == Brightness.dark;
    final tokens = isDark
        ? DumbbellTokens.dark(accent: accentColor)
        : DumbbellTokens.light(accent: accentColor);

    final baseText = isDark
        ? (_cairoDarkCache ??= GoogleFonts.cairoTextTheme(ThemeData.dark().textTheme).apply(bodyColor: tokens.ink, displayColor: tokens.ink))
        : (_cairoLightCache ??= GoogleFonts.cairoTextTheme(ThemeData.light().textTheme).apply(bodyColor: tokens.ink, displayColor: tokens.ink));

    final theme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: tokens.backdrop,
      cardColor: tokens.sheet,
      dividerColor: tokens.rule,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: tokens.accent,
        onPrimary: tokens.accentInk,
        secondary: tokens.side,
        onSecondary: tokens.sideInk,
        error: tokens.danger,
        onError: Colors.white,
        surface: tokens.sheet,
        onSurface: tokens.ink,
      ),
      textTheme: baseText,
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.sheet,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      cardTheme: CardThemeData(
        color: tokens.sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: tokens.rule),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.paper,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: tokens.accent, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.accent,
          foregroundColor: tokens.accentInk,
          textStyle: _cairoBold13,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.ink,
          backgroundColor: tokens.paper,
          side: BorderSide(color: tokens.rule),
          textStyle: _cairoSemi13,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tokens.ink2,
          textStyle: _cairoSemi13,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: const WidgetStatePropertyAll(Colors.transparent),
        headingRowHeight: 44,
        dataRowMinHeight: 58,
        dataRowMaxHeight: 68,
        horizontalMargin: 24,
        columnSpacing: 24,
        dividerThickness: 0.7,
        headingTextStyle: GoogleFonts.cairo(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: tokens.ink3,
        ),
        dataTextStyle: GoogleFonts.cairo(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: tokens.ink,
        ),
        dataRowColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered)) {
            return tokens.paper.withValues(alpha: 0.65);
          }
          return Colors.transparent;
        }),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: tokens.accentInk,
        unselectedLabelColor: tokens.ink2,
        labelStyle: GoogleFonts.cairo(fontSize: 12.5, fontWeight: FontWeight.w800),
        unselectedLabelStyle: GoogleFonts.cairo(fontSize: 12.5, fontWeight: FontWeight.w700),
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: tokens.accent,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(999),
        thumbColor: WidgetStatePropertyAll(tokens.ink3.withValues(alpha: 0.35)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.side,
        contentTextStyle: GoogleFonts.cairo(color: tokens.sideInk, fontWeight: FontWeight.w700, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: tokens.side,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: GoogleFonts.cairo(color: tokens.sideInk, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
      extensions: [tokens],
    );
    _themeCache[key] = theme;
    return theme;
  }
}

extension DumbbellThemeExt on BuildContext {
  DumbbellTokens get tokens =>
      Theme.of(this).extension<DumbbellTokens>() ?? DumbbellTokens.light();
}

/// Black, white and one highlighter. The same look as the website.
library;

import 'package:flutter/material.dart';

class Look {
  const Look._(this.paper, this.ink, this.soft, this.rule, this.fill, this.wash);
  final Color paper, ink, soft, rule, fill, wash;
  static const mark = Color(0xFFFFE14A), onMark = Color(0xFF111111);
  static const light = Look._(Color(0xFFFFFFFF), Color(0xFF111111), Color(0xFF5D5D5D), Color(0xFFE2E2E2), Color(0xFFF4F4F4), Color(0xFFFFEF9A));
  static const dark = Look._(Color(0xFF131313), Color(0xFFF4F4F1), Color(0xFFA9A9A4), Color(0xFF333333), Color(0xFF1F1F1F), Color(0xFF5F5300));
  static Look of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? dark : light;

  static ThemeData theme(Brightness b) {
    final l = b == Brightness.dark ? dark : light;
    final corners = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const label = TextStyle(fontFamily: 'Schibsted', fontSize: 17, fontWeight: FontWeight.w600);
    return ThemeData(
      brightness: b,
      fontFamily: 'Schibsted',
      scaffoldBackgroundColor: l.paper,
      colorScheme: ColorScheme.fromSeed(seedColor: mark, brightness: b).copyWith(
        primary: l.ink, onPrimary: l.paper, surface: l.paper, onSurface: l.ink, onSurfaceVariant: l.soft, outline: l.soft, outlineVariant: l.rule, surfaceTint: Colors.transparent),
      textTheme: TextTheme(
        displayLarge: TextStyle(fontSize: 38, height: 1.04, letterSpacing: -1.3, fontWeight: FontWeight.w800, color: l.ink),
        headlineMedium: TextStyle(fontSize: 29, height: 1.1, letterSpacing: -0.8, fontWeight: FontWeight.w800, color: l.ink),
        titleLarge: TextStyle(fontSize: 23, height: 1.2, letterSpacing: -0.4, fontWeight: FontWeight.w800, color: l.ink),
        titleMedium: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w600, color: l.ink),
        bodyLarge: TextStyle(fontSize: 18.5, height: 1.45, color: l.ink),
        bodyMedium: TextStyle(fontSize: 16.5, height: 1.5, color: l.ink),
        bodySmall: TextStyle(fontSize: 15, height: 1.4, color: l.soft),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 56), shape: corners, textStyle: label, padding: const EdgeInsets.symmetric(horizontal: 24))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 50), shape: corners, foregroundColor: l.ink, side: BorderSide(color: l.ink, width: 1.5), textStyle: label.copyWith(fontSize: 16))),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: l.ink, textStyle: label.copyWith(fontSize: 16, decoration: TextDecoration.underline))),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: l.soft),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: l.soft)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: l.soft)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: l.ink, width: 2)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: l.paper, indicatorColor: mark, elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? onMark : l.soft)),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(fontFamily: 'Schibsted', fontSize: 13, fontWeight: FontWeight.w600, color: s.contains(WidgetState.selected) ? l.ink : l.soft)),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

enum StripStyle { rounded, filmstrip, doubleBorder, scallop }

class StripFrame {
  final String name;
  final Color bg;
  final Color ink;
  final Color accent;
  const StripFrame(this.name, this.bg, this.ink, this.accent);
}

class BoothTheme {
  final String id, name, emoji;
  final bool isDark;
  final Color bgTop, bgBottom, ink, accent, surface, button, onButton, boothBorder;
  final double radius, boothBorderWidth;
  final StripStyle stripStyle;
  final List<StripFrame> frames;
  final List<String> stickers, floaters;
  final String title, ticket, cornerMark;
  final bool uppercaseCaption, captionItalic;
  final TextStyle Function(TextStyle) serifFont, sansFont;

  const BoothTheme({
    required this.id,
    required this.name,
    required this.emoji,
    required this.isDark,
    required this.bgTop,
    required this.bgBottom,
    required this.ink,
    required this.accent,
    required this.surface,
    required this.button,
    required this.onButton,
    required this.boothBorder,
    required this.radius,
    required this.boothBorderWidth,
    required this.stripStyle,
    required this.frames,
    required this.stickers,
    required this.floaters,
    required this.title,
    required this.ticket,
    required this.cornerMark,
    required this.uppercaseCaption,
    required this.captionItalic,
    required this.serifFont,
    required this.sansFont,
  });

  TextStyle serif(double size, {Color? color, FontStyle? style, FontWeight? weight}) =>
      serifFont(TextStyle(fontSize: size, color: color ?? ink, fontStyle: style, fontWeight: weight));

  TextStyle sans(double size, {Color? color, FontWeight? weight, double? spacing}) =>
      sansFont(TextStyle(fontSize: size, color: color ?? ink, fontWeight: weight, letterSpacing: spacing));

  ThemeData materialTheme() {
    final b = isDark ? Brightness.dark : Brightness.light;
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      scaffoldBackgroundColor: bgBottom,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: b,
        primary: button,
        onPrimary: onButton,
        surface: surface,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: sans(14, color: bgBottom),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

final boothThemes = <BoothTheme>[
  // 1. Soft Blush — soft, rounded, warm studio palette
  BoothTheme(
    id: 'blush',
    name: 'Soft Blush',
    emoji: '🌸',
    isDark: false,
    bgTop: const Color(0xFFF7D9DC),
    bgBottom: const Color(0xFFFFF4E8),
    ink: const Color(0xFF6B1F35),
    accent: const Color(0xFFE8A2AE),
    surface: const Color(0xFFFFFBF6),
    button: const Color(0xFF6B1F35),
    onButton: const Color(0xFFFFF4E8),
    boothBorder: const Color(0xFF6B1F35),
    radius: 28,
    boothBorderWidth: 8,
    stripStyle: StripStyle.rounded,
    frames: const [
      StripFrame('Blush', Color(0xFFF7D9DC), Color(0xFF6B1F35), Color(0xFFFFFBF6)),
      StripFrame('Cream', Color(0xFFFFF4E8), Color(0xFF6B1F35), Color(0xFFE8A2AE)),
      StripFrame('Burgundy', Color(0xFF6B1F35), Color(0xFFFFF4E8), Color(0xFFE8A2AE)),
    ],
    stickers: const ['📷', '✨', '🌸', '🎀', '💫', '🎞️'],
    floaters: const ['✨', '🌸', '🎀', '📷', '💫', '🌷'],
    title: 'Memory Booth',
    ticket: 'CAPTURE MOMENTS  ·  SHARE SMILES',
    cornerMark: '✿',
    uppercaseCaption: false,
    captionItalic: true,
    serifFont: (s) => GoogleFonts.playfairDisplay(textStyle: s),
    sansFont: (s) => GoogleFonts.dmSans(textStyle: s),
  ),
  // 2. Midnight Stars — dark navy + gold, double-line frame, stars
  BoothTheme(
    id: 'midnight',
    name: 'Midnight Stars',
    emoji: '🌙',
    isDark: true,
    bgTop: const Color(0xFF191331),
    bgBottom: const Color(0xFF3B2354),
    ink: const Color(0xFFF6E7C1),
    accent: const Color(0xFFD4A94F),
    surface: const Color(0xFF2A2042),
    button: const Color(0xFFD4A94F),
    onButton: const Color(0xFF191331),
    boothBorder: const Color(0xFFD4A94F),
    radius: 20,
    boothBorderWidth: 4,
    stripStyle: StripStyle.doubleBorder,
    frames: const [
      StripFrame('Navy', Color(0xFF191331), Color(0xFFF6E7C1), Color(0xFFD4A94F)),
      StripFrame('Plum', Color(0xFF3B2354), Color(0xFFF6E7C1), Color(0xFFD4A94F)),
      StripFrame('Gold', Color(0xFFD4A94F), Color(0xFF191331), Color(0xFFF6E7C1)),
    ],
    stickers: const ['⭐', '🌙', '✨', '💫', '📷', '🎇'],
    floaters: const ['✨', '⭐', '🌙', '💫', '✨', '⭐'],
    title: 'Memory Booth',
    ticket: 'STARLIT STUDIO  ·  KEEP MEMORIES',
    cornerMark: '✦',
    uppercaseCaption: false,
    captionItalic: true,
    serifFont: (s) => GoogleFonts.cormorantGaramond(textStyle: s),
    sansFont: (s) => GoogleFonts.josefinSans(textStyle: s),
  ),
  // 3. Retro Booth — paper, black film strip, sharp corners, mono type
  BoothTheme(
    id: 'retro',
    name: 'Retro Booth',
    emoji: '🎞️',
    isDark: false,
    bgTop: const Color(0xFFF2E6D0),
    bgBottom: const Color(0xFFE6D2AC),
    ink: const Color(0xFF1A1A1A),
    accent: const Color(0xFFC8372D),
    surface: const Color(0xFFFFF8E7),
    button: const Color(0xFFC8372D),
    onButton: const Color(0xFFFFF8E7),
    boothBorder: const Color(0xFF1A1A1A),
    radius: 4,
    boothBorderWidth: 12,
    stripStyle: StripStyle.filmstrip,
    frames: const [
      StripFrame('Film', Color(0xFF111111), Color(0xFFF2E6D0), Color(0xFFC8372D)),
      StripFrame('Paper', Color(0xFFF2E6D0), Color(0xFF1A1A1A), Color(0xFFC8372D)),
      StripFrame('Red', Color(0xFFC8372D), Color(0xFFFFF8E7), Color(0xFF111111)),
    ],
    stickers: const ['📷', '🎞️', '✨', '⭐', '🖼️', '🤍'],
    floaters: const ['📷', '🎞️', '✨', '⭐', '🖼️'],
    title: 'MEMORY BOOTH',
    ticket: 'PHOTO BOOTH  ·  4 FOR A SMILE',
    cornerMark: '+',
    uppercaseCaption: true,
    captionItalic: false,
    serifFont: (s) => GoogleFonts.specialElite(textStyle: s),
    sansFont: (s) => GoogleFonts.courierPrime(textStyle: s),
  ),
  // 4. Sage Garden — sage + peach, scalloped edge, botanical
  BoothTheme(
    id: 'garden',
    name: 'Sage Garden',
    emoji: '🌿',
    isDark: false,
    bgTop: const Color(0xFFD9EACD),
    bgBottom: const Color(0xFFFCEBDA),
    ink: const Color(0xFF2F4A32),
    accent: const Color(0xFFF08E7E),
    surface: const Color(0xFFFFFDF7),
    button: const Color(0xFF3E6B48),
    onButton: const Color(0xFFFFFDF7),
    boothBorder: const Color(0xFF3E6B48),
    radius: 40,
    boothBorderWidth: 8,
    stripStyle: StripStyle.scallop,
    frames: const [
      StripFrame('Sage', Color(0xFFC9DDBB), Color(0xFF2F4A32), Color(0xFFFFFDF7)),
      StripFrame('Peach', Color(0xFFFCD9C4), Color(0xFF2F4A32), Color(0xFF3E6B48)),
      StripFrame('Cream', Color(0xFFFFFDF7), Color(0xFF3E6B48), Color(0xFFF08E7E)),
    ],
    stickers: const ['🌸', '🌼', '🦋', '🍓', '🌿', '📷'],
    floaters: const ['🌸', '🌿', '🦋', '🌼', '🍃', '✨'],
    title: 'Memory Booth',
    ticket: 'SAGE STUDIO  ·  SHARED MEMORIES',
    cornerMark: '❀',
    uppercaseCaption: false,
    captionItalic: true,
    serifFont: (s) => GoogleFonts.fraunces(textStyle: s),
    sansFont: (s) => GoogleFonts.nunito(textStyle: s),
  ),
];

/// Holds the currently selected theme for the whole app. Every screen reads it
/// via [ThemeScope.of], so the choice survives navigation.
class ThemeScope extends InheritedNotifier<ValueNotifier<BoothTheme>> {
  const ThemeScope({super.key, required ValueNotifier<BoothTheme> notifier, required super.child})
      : super(notifier: notifier);

  /// Reads the theme and rebuilds the caller when it changes.
  static BoothTheme of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()!.notifier!.value;

  /// Reads the theme without subscribing (safe in initState / async code).
  static BoothTheme read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ThemeScope>()!.notifier!.value;

  static void set(BuildContext context, BoothTheme theme) =>
      context.getInheritedWidgetOfExactType<ThemeScope>()!.notifier!.value = theme;
}

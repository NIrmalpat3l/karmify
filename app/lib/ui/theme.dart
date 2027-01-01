import 'package:flutter/material.dart';

/// Colours for one brightness.
///
/// Karmify looks like what hostel accounts are really kept on: ruled notebook
/// pages, a ballpoint pen, and mess coupons. Ballpoint blue is the only button
/// colour. Yellow and pink paper mean money between people and nothing else.
class Palette {
  const Palette({
    required this.bg,
    required this.surface,
    required this.chip,
    required this.rule,
    required this.margin,
    required this.edge,
    required this.text,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.onAccent,
    required this.good,
    required this.bad,
    required this.owedMark,
    required this.onOwedMark,
    required this.oweMark,
    required this.onOweMark,
  });

  final Color bg, surface, chip;

  /// The notebook's printed lines: between rows, and down the left margin.
  final Color rule, margin;

  /// Outline of something you can type in or tap.
  final Color edge;
  final Color text, muted, faint;
  final Color accent, onAccent;

  /// Money that came in, and what needs your attention or can't be undone.
  final Color good, bad;

  /// Highlighter behind an amount: owed to you, and owed by you.
  final Color owedMark, onOwedMark, oweMark, onOweMark;

  static const light = Palette(
    bg: Color(0xFFF5F7FB),
    surface: Color(0xFFFFFFFF),
    chip: Color(0xFFE6ECF6),
    rule: Color(0xFFD3DDEC),
    margin: Color(0xFFEFA9B6),
    edge: Color(0xFF8491AB),
    text: K.ink,
    muted: Color(0xFF4E5B75),
    faint: Color(0xFF5B6883),
    accent: Color(0xFF1D43C6),
    onAccent: Color(0xFFFFFFFF),
    good: Color(0xFF0B6B4B),
    bad: Color(0xFFB3203A),
    owedMark: K.yellow,
    onOwedMark: K.ink,
    oweMark: K.pink,
    onOweMark: K.ink,
  );

  static const dark = Palette(
    bg: Color(0xFF0F1526),
    surface: Color(0xFF18203A),
    chip: Color(0xFF222C4A),
    rule: Color(0xFF27324F),
    margin: Color(0xFF6B3A4C),
    edge: Color(0xFF66759B),
    text: Color(0xFFE8EDF8),
    muted: Color(0xFFA9B5D0),
    faint: Color(0xFF8E9BBA),
    accent: Color(0xFF9DB2FF),
    onAccent: Color(0xFF0F1526),
    good: Color(0xFF7FD8B0),
    bad: Color(0xFFFF9BA8),
    owedMark: Color(0xFF4A4117),
    onOwedMark: Color(0xFFFFE07A),
    oweMark: Color(0xFF55283A),
    onOweMark: Color(0xFFFFC2CE),
  );
}

/// The colours in use now. [ThemeKeeper] switches them and redraws everything.
class K {
  static Palette now = Palette.light;
  static bool get isDark => identical(now, Palette.dark);

  static Color get bg => now.bg;
  static Color get surface => now.surface;
  static Color get chip => now.chip;
  static Color get rule => now.rule;
  static Color get margin => now.margin;
  static Color get edge => now.edge;
  static Color get text => now.text;
  static Color get muted => now.muted;
  static Color get faint => now.faint;
  static Color get accent => now.accent;
  static Color get onAccent => now.onAccent;
  static Color get good => now.good;
  static Color get bad => now.bad;

  // Coloured paper stays the same day and night, and is always written on in ink.
  static const ink = Color(0xFF16203A);
  static const yellow = Color(0xFFFFD83D);
  static const pink = Color(0xFFFFB3C3);
  static const slip = Color(0xFFD6E0F4);

  static const avatars = [
    Color(0xFFA9C8FF),
    Color(0xFFFFBE7D),
    Color(0xFFCDB8FF),
    Color(0xFF9FE0C3),
    Color(0xFFFFB0C8),
    Color(0xFFF5D868),
    Color(0xFF9EDDEB),
    Color(0xFFD9DCE3),
  ];
  static Color avatar(int i) => avatars[i % avatars.length];

  // Corners: controls and cards, then sheets. Chips and faces are fully round.
  static const corner = 14.0;
  static const sheetCorner = 28.0;
}

/// How things move. Short, and only to show that something changed or where it
/// came from. The coupon tearing is the one longer moment.
class M {
  static const quick = Duration(milliseconds: 140);
  static const change = Duration(milliseconds: 220);
  static const sheet = Duration(milliseconds: 340);
  static const tear = Duration(milliseconds: 760);
  static const out = Cubic(.23, 1, .32, 1);
  static const drawer = Cubic(.32, .72, 0, 1);
}

/// Headings and big amounts: the narrow, heavy cut, like print on a ticket.
TextStyle display(double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
    TextStyle(fontFamily: 'AnekTicket', fontSize: size, fontWeight: weight, color: color, height: 1.08, letterSpacing: -size * .008);

/// Amounts and numbers, with digits of equal width so they line up in a list.
TextStyle figure(double size, {FontWeight weight = FontWeight.w600, Color? color}) =>
    TextStyle(fontFamily: 'AnekText', fontSize: size, fontWeight: weight, color: color, height: 1.3, fontFeatures: const [FontFeature.tabularFigures()]);

/// Everything else. Takes the colour of the paper it's on unless given one.
TextStyle body(double size, {FontWeight weight = FontWeight.w400, Color? color, double height = 1.3}) =>
    TextStyle(fontFamily: 'AnekText', fontSize: size, fontWeight: weight, color: color, height: height, leadingDistribution: TextLeadingDistribution.even);

RoundedRectangleBorder rounded([double r = K.corner]) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

ThemeData karmifyTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final scheme = ColorScheme.fromSeed(seedColor: Palette.light.accent, brightness: brightness).copyWith(
    primary: p.accent,
    onPrimary: p.onAccent,
    primaryContainer: p.chip,
    onPrimaryContainer: p.text,
    secondary: p.accent,
    onSecondary: p.onAccent,
    secondaryContainer: p.chip,
    onSecondaryContainer: p.text,
    surface: p.bg,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    surfaceContainerLowest: p.surface,
    surfaceContainerLow: p.surface,
    surfaceContainer: p.surface,
    surfaceContainerHigh: p.surface,
    surfaceContainerHighest: p.chip,
    surfaceTint: Colors.transparent,
    outline: p.edge,
    outlineVariant: p.rule,
    error: p.bad,
    onError: p.bg,
  );
  OutlineInputBorder line(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(K.corner), borderSide: BorderSide(color: c, width: w));
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'AnekText');
  return base.copyWith(
    scaffoldBackgroundColor: p.bg,
    textTheme: base.textTheme.apply(bodyColor: p.text, displayColor: p.text),
    textSelectionTheme: TextSelectionThemeData(cursorColor: p.accent, selectionColor: p.accent.withValues(alpha: .28), selectionHandleColor: p.accent),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      hintStyle: body(16, color: p.faint),
      labelStyle: body(16, color: p.muted),
      errorStyle: body(14, weight: FontWeight.w500, color: p.bad),
      enabledBorder: line(p.edge),
      focusedBorder: line(p.accent, 2),
      errorBorder: line(p.bad),
      focusedErrorBorder: line(p.bad, 2),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        textStyle: body(16, weight: FontWeight.w600),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: rounded(),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: p.text, minimumSize: const Size.square(48))),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onAccent : p.edge),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.chip),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.edge),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent, linearTrackColor: p.chip),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.text,
      contentTextStyle: body(16, weight: FontWeight.w500, color: p.bg),
      behavior: SnackBarBehavior.floating,
      shape: rounded(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      shape: rounded(K.sheetCorner),
      titleTextStyle: display(26, color: p.text),
      contentTextStyle: body(16, color: p.muted, height: 1.4),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.bg,
      modalBackgroundColor: p.bg,
      showDragHandle: true,
      dragHandleColor: p.edge,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(K.sheetCorner))),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: p.text, borderRadius: BorderRadius.circular(8)),
      textStyle: body(14, color: p.bg),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()}),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
}

/// Follows the theme: points [K] at the right colours, and redraws the screens
/// under it when they change, keeping whatever you were doing.
class ThemeKeeper extends StatefulWidget {
  const ThemeKeeper({super.key, required this.child});
  final Widget child;
  @override
  State<ThemeKeeper> createState() => _ThemeKeeperState();
}

class _ThemeKeeperState extends State<ThemeKeeper> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Theme.of(context).brightness == Brightness.dark ? Palette.dark : Palette.light;
    if (identical(p, K.now)) return;
    K.now = p;
    // Colours aren't looked up through the tree, so nothing else says they changed.
    void redraw(Element e) {
      e.markNeedsBuild();
      e.visitChildren(redraw);
    }

    // (Not visitChildElements, which refuses to run while building.)
    (context as Element).visitChildren(redraw);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

part of 'theme.dart';

// Use opaque sheet colours even when the window shows the system sidebar material.
Palette _macPalette(Brightness brightness) {
  final light = brightness == Brightness.light;
  Color tone(int day, int night) => Color(light ? day : night);
  // Keep the configured accent darker on the light material and lighter on dark.
  int component(int shift) => (((brandColor >> shift) & 0xff) + (light ? -32 : 44)).clamp(0, 255).toInt();
  final accent = Color.fromARGB(255, component(16), component(8), component(0));
  final ink = tone(0xff212226, 0xfff1f1f3);
  final card = tone(0xffffffff, 0xff313236);
  final selected = tone(0xffdedfe2, 0xff434449);
  return Palette(
    background: tone(0xfffcfcfd, 0xff202124),
    sidebar: tone(0xffededef, 0xff26272a),
    selected: selected,
    card: card,
    line: tone(0xffdedfe3, 0xff424347),
    text: ink,
    textMuted: tone(0xff5f6066, 0xffc7c8cf),
    userBubble: tone(0xfff9ded1, 0xff623a2e),
    userBubbleText: ink,
    botBubble: tone(0xffeff0f2, 0xff303135),
    accent: accent,
    ink: ink,
    onInk: tone(0xffffffff, 0xff202124),
    needsInput: tone(0xffb16b10, 0xffffc778),
    danger: tone(0xffb93434, 0xffff8989),
    done: tone(0xff337348, 0xff8ed69e),
    progress: tone(0xff396ba4, 0xff94c3ff),
    shadow: const Color(0x19000000),
    circle: tone(0xffffffff, 0xff55565c),
    inputFill: tone(0xffededef, 0xff323337),
    tabSelected: selected,
    tabSelectedBorder: tone(0xffc9cacf, 0xff54555b),
    send: tone(0xffb54b29, 0xffffa383),
    onSend: tone(0xffffffff, 0xff271911),
  );
}

TextTheme _macText(TextTheme base) {
  TextStyle size(TextStyle? role, double pt, double line) => role!.copyWith(fontSize: pt, height: line / pt);
  return base.copyWith(
    titleLarge: size(base.titleLarge, 17, 23),
    titleMedium: size(base.titleMedium, 15, 21),
    titleSmall: size(base.titleMedium, 14, 20),
    bodyLarge: size(base.bodyLarge, 14, 21),
    bodyMedium: size(base.bodyMedium, 13, 19),
    bodySmall: size(base.bodySmall, 12, 17),
    labelLarge: size(base.labelLarge, 13, 18),
    labelMedium: size(base.labelMedium, 13, 18),
  );
}

ThemeData _macTheme(ThemeData theme, Palette p) {
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  return theme.copyWith(
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    splashFactory: NoSplash.splashFactory,
    badgeTheme: BadgeThemeData(textColor: p.onSend),
    iconTheme: theme.iconTheme.copyWith(size: 18),
    appBarTheme: AppBarThemeData(toolbarHeight: 48, titleTextStyle: theme.textTheme.titleMedium, centerTitle: false),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(backgroundColor: p.ink, foregroundColor: p.onInk, minimumSize: const Size(44, 38), shape: buttonShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        minimumSize: const Size(44, 38),
        side: BorderSide(color: p.tabSelectedBorder),
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: p.link, shape: buttonShape),
    ),
    searchBarTheme: SearchBarThemeData(
      constraints: const BoxConstraints(minHeight: 36),
      backgroundColor: WidgetStatePropertyAll(p.card),
      shape: WidgetStatePropertyAll(buttonShape),
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused) ? BorderSide(color: p.link, width: 2) : BorderSide(color: p.tabSelectedBorder),
      ),
      textStyle: WidgetStatePropertyAll(theme.textTheme.bodyLarge),
    ),
    hoverColor: p.text.withValues(alpha: 0.07),
    focusColor: p.accent.withValues(alpha: 0.18),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 420)),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        iconSize: const WidgetStatePropertyAll(18),
        shape: WidgetStatePropertyAll(buttonShape),
        mouseCursor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? SystemMouseCursors.basic : SystemMouseCursors.click,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused) ? BorderSide(color: p.link, width: 2) : BorderSide.none,
        ),
      ),
    ),
  );
}

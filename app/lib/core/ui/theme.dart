import 'package:modori/core/product.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

part 'mac_theme.dart';

// Warm off-white in light mode, warm near-black in dark mode.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.background,
    required this.sidebar,
    required this.selected,
    required this.card,
    required this.line,
    required this.text,
    required this.textMuted,
    required this.userBubble,
    required this.userBubbleText,
    required this.botBubble,
    required this.accent,
    required this.ink,
    required this.onInk,
    required this.needsInput,
    required this.danger,
    required this.done,
    required this.progress,
    required this.shadow,
    required this.circle,
    required this.inputFill,
    required this.tabSelected,
    required this.tabSelectedBorder,
    required this.send,
    required this.onSend,
  });

  final Color background, sidebar, selected, card, line, text, textMuted;
  final Color userBubble, userBubbleText, botBubble, accent, ink, onInk;
  final Color needsInput, danger, done, progress, shadow;
  final Color circle, inputFill, tabSelected, tabSelectedBorder, send, onSend;

  static const light = Palette(
    background: Color(0xFFFCFAF7),
    sidebar: Color(0xFFF5F3EE),
    selected: Color(0xFFE6E4DF),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFE5E2DC),
    text: Color(0xFF1B1B1B),
    textMuted: Color(0xFF6B6862),
    userBubble: Color(0xFFF8CFBD),
    userBubbleText: Color(0xFF1B1B1B),
    botBubble: Color(0xFFF0EFEC),
    accent: Color(brandColor),
    ink: Color(0xFF141414),
    onInk: Color(0xFFFFFFFF),
    needsInput: Color(0xFFB7791F),
    danger: Color(0xFFC0453A),
    done: Color(0xFF3F7F4A),
    progress: Color(0xFF3C6FB0),
    shadow: Color(0x14000000),
    circle: Color(0xFFFFFFFF),
    inputFill: Color(0xFFF0EEEA),
    tabSelected: Color(0xFFEAE7E2),
    tabSelectedBorder: Color(0xFFD6D2CB),
    send: Color(0xFF141414),
    onSend: Color(0xFFFFFFFF),
  );

  static const dark = Palette(
    background: Color(0xFF0B0B0B),
    sidebar: Color(0xFF111111),
    selected: Color(0xFF343434),
    card: Color(0xFF151515),
    line: Color(0xFF292929),
    text: Color(0xFFF0EFEC),
    textMuted: Color(0xFF96958D),
    userBubble: Color(0xFF502717),
    userBubbleText: Color(0xFFF0EFEC),
    botBubble: Color(0xFF242424),
    accent: Color(brandColor),
    ink: Color(0xFFF0EFEC),
    onInk: Color(0xFF0B0B0B),
    needsInput: Color(0xFFE0A84A),
    danger: Color(0xFFE57367),
    done: Color(0xFF73B57E),
    progress: Color(0xFF7CA6DE),
    shadow: Color(0x00000000),
    circle: Color(0xFF151515),
    inputFill: Color(0xFF20201F),
    tabSelected: Color(0xFF2D2D2D),
    tabSelectedBorder: Color(0xFF404040),
    send: Color(0xFFFFFFFF),
    onSend: Color(0xFF0B0B0B),
  );

  @override
  Palette copyWith({Color? accent}) => accent == null ? this : Palette(background:background,sidebar:sidebar,selected:selected,card:card,line:line,text:text,textMuted:textMuted,userBubble:userBubble,userBubbleText:userBubbleText,botBubble:botBubble,accent:accent,ink:ink,onInk:onInk,needsInput:needsInput,danger:danger,done:done,progress:progress,shadow:shadow,circle:circle,inputFill:inputFill,tabSelected:tabSelected,tabSelectedBorder:tabSelectedBorder,send:send,onSend:onSend);

  @override
  Palette lerp(Palette? other, double t) => t < 0.5 || other == null ? this : other;

  bool get _light => text.computeLuminance() < 0.5;

  /// A status or accent colour dark enough to read as small text on a light surface (≥4.5:1).
  Color readable(Color c) => _light ? Color.lerp(c, const Color(0xFF000000), 0.32)! : c;

  Color get link => readable(accent);
}

extension PaletteOf on BuildContext {
  Palette get palette => Theme.of(this).extension<Palette>()!;
}

const fontFamily = 'Pretendard';
const logoFamily = 'Lora';

ThemeData buildTheme(Brightness brightness,{Color? accent}) {
  final mac = defaultTargetPlatform == TargetPlatform.macOS;
  final p = (mac
      ? _macPalette(brightness)
      : brightness == Brightness.light
      ? Palette.light
      : Palette.dark).copyWith(accent:accent);
  final scheme = ColorScheme.fromSeed(seedColor: p.accent, brightness: brightness).copyWith(
    primary: p.accent,
    surface: p.background,
    onSurface: p.text,
    onSurfaceVariant: p.textMuted,
    outline: p.line,
    outlineVariant: p.line,
    error: p.danger,
  );
  TextStyle s(double size, double height, FontWeight w) =>
      TextStyle(fontFamily: fontFamily, fontSize: size, height: height / size, fontWeight: w, color: p.text, letterSpacing: -0.1);
  final text = TextTheme(
    titleLarge: s(20, 28, FontWeight.w600),
    titleMedium: s(17, 24, FontWeight.w600),
    bodyLarge: s(16, 24, FontWeight.w400),
    bodyMedium: s(15, 22, FontWeight.w400),
    bodySmall: s(13, 18, FontWeight.w400).copyWith(color: p.textMuted),
    labelLarge: s(15, 22, FontWeight.w500),
    labelMedium: s(14, 20, FontWeight.w400).copyWith(color: p.textMuted),
    labelSmall: s(12, 16, FontWeight.w500),
  );
  final dark = brightness == Brightness.dark;
  final dialogShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(mac ? 14 : 28),
    side: dark ? BorderSide(color: p.line) : BorderSide.none,
  );
  final cancel = TextButton.styleFrom(foregroundColor: p.textMuted);
  final confirm = TextButton.styleFrom(
    backgroundColor: p.ink,
    foregroundColor: p.onInk,
    shape: mac ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)) : const StadiumBorder(),
    minimumSize: Size(64, mac ? 36 : 44),
  );
  final pickerFill = WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected) ? p.selected : p.inputFill);
  final theme = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: fontFamily,
    textTheme: mac ? _macText(text) : text,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.background,
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: p.text, size: 22, weight: 300),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      elevation: dark ? 0 : 6,
      shadowColor: p.shadow,
      shape: dialogShape,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(mac ? 8 : 12), side: dialogShape.side),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      shape: dialogShape,
      headerBackgroundColor: p.card,
      headerForegroundColor: p.text,
      cancelButtonStyle: cancel,
      confirmButtonStyle: confirm,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: p.card,
      shape: dialogShape,
      dialBackgroundColor: p.inputFill,
      dialHandColor: p.ink,
      dialTextColor: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected) ? p.onInk : p.text),
      hourMinuteColor: pickerFill,
      hourMinuteTextColor: p.text,
      dayPeriodColor: pickerFill,
      dayPeriodTextColor: p.text,
      cancelButtonStyle: cancel,
      confirmButtonStyle: confirm,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.sidebar,
      modalBackgroundColor: p.sidebar,
      dragHandleColor: p.textMuted,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: p.sidebar, width: 300, shape: const RoundedRectangleBorder()),
    extensions: [p],
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(backgroundColor: p.ink, foregroundColor: p.onInk, minimumSize: const Size(44, 44), shape: const StadiumBorder()),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        minimumSize: const Size(44, 44),
        side: BorderSide(color: p.text.withValues(alpha: 0.6)),
        shape: const StadiumBorder(),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? p.onInk : p.textMuted),
      trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? p.accent : p.selected),
    ),
  );
  return mac ? _macTheme(theme, p) : theme;
}

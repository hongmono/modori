import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';

bool get isDesktop => isMac || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux;
String shortcutHint(String label, String key) => !isDesktop ? label : '$label  ${isMac ? "⌘" : "Ctrl+"}$key';
bool get isMac => defaultTargetPlatform == TargetPlatform.macOS;

Future<String?> macMenu(BuildContext context, Offset at, List<(String, String, IconData)> items, {Widget? header, Set<String> danger = const {}}) {
  final bounds = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return showMenu<String>(
    context: context,
    position: RelativeRect.fromSize(bounds.globalToLocal(at) & Size.zero, bounds.size),
    requestFocus: true,
    items: [
      if (header != null) PopupMenuItem(enabled: false, child: header),
      for (final (value, label, icon) in items)
        PopupMenuItem(
          value: value,
          height: 34,
          child: Row(
            children: [
              Icon(icon, size: 17, color: value == 'archive' || danger.contains(value) ? context.palette.danger : null),
              const SizedBox(width: 10),
              Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: danger.contains(value) ? context.palette.danger : null),
              ),
            ],
          ),
        ),
    ],
  );
}

Future<void> macSheet(BuildContext context, WidgetBuilder builder, {double width = 550}) => openDialog<void>(
  context: context,
  builder: (context) => ValueListenableBuilder<bool>(
    valueListenable: MacWindow.fullScreen,
    builder: (context, fullScreen, child) => Dialog(
      insetPadding: MacWindow.dialogInset(fullScreen),
      // In the dark a sheet goes below its cards, not beside them.
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? context.palette.background : context.palette.sidebar,
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width, maxHeight: 680),
      child: builder(context),
    ),
  ),
);

class MacRow extends StatefulWidget {
  const MacRow({super.key, required this.child, this.secondary});
  final Widget child;
  final ValueChanged<Offset>? secondary;

  @override
  State<MacRow> createState() => _MacRowState();
}

class _MacRowState extends State<MacRow> {
  bool focused = false;
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: (value) => setState(() => focused = value),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onSecondaryTapUp: widget.secondary == null ? null : (event) => widget.secondary!(event.globalPosition),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: focused ? Border.all(color: context.palette.link, width: 2) : null,
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

class MacTraversal extends StatelessWidget {
  const MacTraversal({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => FocusManager.instance.primaryFocus?.unfocus()},
    child: FocusTraversalGroup(policy: WidgetOrderTraversalPolicy(), child: child),
  );
}

// Only empty chrome participates in window dragging. Buttons above it keep
// their normal hit targets, and AppKit owns the real window controls.
class MacWindow {
  static final ValueNotifier<bool> fullScreen = ValueNotifier(false);
  static const double titleBarHeight = 50;
  static const double trafficLightsWidth = 80;
  static const Rect trafficLightsZone = Rect.fromLTWH(0, 0, trafficLightsWidth, titleBarHeight);

  static double topInset(bool fullScreen) => isMac && !fullScreen ? titleBarHeight : 0;
  static double leadingInset(bool fullScreen) => isMac && !fullScreen ? trafficLightsWidth : 0;

  static EdgeInsets dialogInset(bool fullScreen, {double horizontal = 20, double bottom = 20}) => EdgeInsets.fromLTRB(
    horizontal,
    isMac && !fullScreen ? titleBarHeight : bottom,
    horizontal,
    bottom,
  );
}

class MacTitleRow extends StatelessWidget {
  const MacTitleRow({super.key, required this.child});
  final Widget child;
  static const channel = OptionalMethodChannel('modori/window');

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MacWindow.titleBarHeight,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.buttons == 1) channel.invokeMethod<void>('drag');
          },
        ),
        child,
      ],
    ),
  );
}

/// Window buttons over the content: small white circles that float, like the
/// round buttons on the phone.
class MacFloatButtons extends StatelessWidget {
  const MacFloatButtons({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), p = context.palette;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: theme.iconButtonTheme.style!.copyWith(
          fixedSize: const WidgetStatePropertyAll(Size.square(34)),
          minimumSize: const WidgetStatePropertyAll(Size.zero),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          visualDensity: VisualDensity.standard,
          backgroundColor: WidgetStatePropertyAll(p.circle),
          shape: const WidgetStatePropertyAll(CircleBorder()),
          elevation: WidgetStatePropertyAll(theme.brightness == Brightness.dark ? 0 : 5),
          shadowColor: WidgetStatePropertyAll(p.shadow),
        ),
      ),
      child: child,
    );
  }
}

/// Compact single-row header for full-window media overlays on macOS so photos
/// fill the viewport directly below the controls instead of wasting a separate
/// black titlebar band. Leading controls shift right of the traffic lights when
/// windowed and reclaim the space in fullscreen; phones render a plain Row.
class MacOverlayHeader extends StatelessWidget {
  const MacOverlayHeader({super.key, this.leading, this.middle, this.trailing = const []});
  final Widget? leading, middle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    if (!isMac) {
      return Row(
        children: [
          ?leading,
          if (middle != null) Expanded(child: middle!),
          ...trailing,
        ],
      );
    }
    return ValueListenableBuilder<bool>(
      valueListenable: MacWindow.fullScreen,
      builder: (_, fullScreen, _) => MacTitleRow(
        key: const ValueKey('mac-overlay-header'),
        child: Row(
          children: [
            SizedBox(width: MacWindow.leadingInset(fullScreen)),
            ?leading,
            if (middle != null) Expanded(child: IgnorePointer(child: middle!)),
            ...trailing,
          ],
        ),
      ),
    );
  }
}

/// Reserves the macOS traffic-light titlebar band on full-window pages and
/// keeps the empty space beside the window controls draggable. Collapses in
/// fullscreen and is a no-op on non-macOS platforms.
class MacWindowPage extends StatelessWidget {
  const MacWindowPage({super.key, required this.child, this.color});
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (!isMac) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: MacWindow.fullScreen,
      builder: (context, fullScreen, content) {
        final bar = color ?? Theme.of(context).scaffoldBackgroundColor;
        return Column(
          children: [
            if (!fullScreen)
              ColoredBox(
                key: const ValueKey('mac-window-titlebar'),
                color: bar,
                child: const MacTitleRow(child: SizedBox.shrink()),
              ),
            Expanded(key: const ValueKey('mac-window-body'), child: content!),
          ],
        );
      },
      child: child,
    );
  }
}

class MacPageTransitionsBuilder extends PageTransitionsBuilder {
  const MacPageTransitionsBuilder();
  static const _axis = AxisPageTransitionsBuilder();

  @override
  Duration get transitionDuration => _axis.transitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Pages inside a sheet have their own navigator and no window buttons above them.
    final sheet = route.navigator != Navigator.of(context, rootNavigator: true);
    final page = route.isFirst || sheet ? child : MacWindowPage(child: child);
    return _axis.buildTransitions(route, context, animation, secondaryAnimation, page);
  }
}

// EditableText explicitly re-enables scrollbars on multiline fields when
// copying the inherited behavior. Suppress them at the builder instead.
class MacScrollBehavior extends MaterialScrollBehavior {
  const MacScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;
}

InputDecoration macSearch(BuildContext context, String hint, {Widget? clear}) {
  final p = context.palette;
  const iconBox = BoxConstraints(minWidth: 32, minHeight: 32);
  return floatField(context, InputDecoration(
    isDense: true,
    counterText: '',
    hintText: hint,
    hintStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(color: p.textMuted),
    prefixIcon: Icon(Icons.search, size: 17, color: p.textMuted),
    prefixIconConstraints: iconBox,
    suffixIcon: clear,
    suffixIconConstraints: iconBox,
    contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
  ));
}

class MacEmpty extends StatelessWidget {
  const MacEmpty({super.key, required this.icon, required this.title, this.detail});
  final IconData icon;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 34, color: context.palette.textMuted),
              const SizedBox(height: 10),
              Text(title, textAlign: TextAlign.center, style: t.titleMedium),
              if (detail != null) ...[const SizedBox(height: 5), Text(detail!, textAlign: TextAlign.center, style: t.labelMedium)],
            ],
          ),
        ),
      ),
    );
  }
}

/// Secondary filters below the window's main segmented control.
class MacFilter extends StatelessWidget {
  const MacFilter({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? p.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge!
                  .copyWith(color: selected ? p.text : p.textMuted, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
            ),
          ),
        ),
      ),
    );
  }
}

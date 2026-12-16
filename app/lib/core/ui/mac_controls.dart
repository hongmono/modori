import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/theme.dart';

bool get isDesktop => isMac || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux;
String shortcutHint(String label, String key) => !isDesktop ? label : '$label  ${isMac ? "⌘" : "Ctrl+"}$key';
bool get isMac => defaultTargetPlatform == TargetPlatform.macOS;

Future<String?> macMenu(BuildContext context, Offset at, List<(String, String, IconData)> items, {Widget? header}) {
  final bounds = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return showMenu<String>(
    context: context,
    position: RelativeRect.fromSize(bounds.globalToLocal(at) & Size.zero, bounds.size),
    color: context.palette.card,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    elevation: 6,
    requestFocus: true,
    items: [
      if (header != null) PopupMenuItem(enabled: false, child: header),
      for (final (value, label, icon) in items)
        PopupMenuItem(
          value: value,
          height: 34,
          child: Row(
            children: [
              Icon(icon, size: 17, color: value == 'archive' ? context.palette.danger : null),
              const SizedBox(width: 10),
              Text(label, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
    ],
  );
}

Future<void> macSheet(BuildContext context, WidgetBuilder builder, {double width = 550}) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    insetPadding: const EdgeInsets.fromLTRB(20, 50, 20, 20),
    backgroundColor: context.palette.sidebar,
    clipBehavior: Clip.antiAlias,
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
class MacTitleRow extends StatelessWidget {
  const MacTitleRow({super.key, required this.child});
  final Widget child;
  static const channel = OptionalMethodChannel('modori/window');

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50,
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

// EditableText explicitly re-enables scrollbars on multiline fields when
// copying the inherited behavior. Suppress them at the builder instead.
class MacScrollBehavior extends MaterialScrollBehavior {
  const MacScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;
}

InputDecoration macSearch(BuildContext context, String hint, {Widget? clear}) {
  final p = context.palette;
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: p.tabSelectedBorder),
  );
  const iconBox = BoxConstraints(minWidth: 32, minHeight: 32);
  return InputDecoration(
    isDense: true,
    counterText: '',
    hintText: hint,
    hintStyle: Theme.of(context).textTheme.bodyMedium!.copyWith(color: p.textMuted),
    prefixIcon: Icon(Icons.search, size: 17, color: p.textMuted),
    prefixIconConstraints: iconBox,
    suffixIcon: clear,
    suffixIconConstraints: iconBox,
    contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
    filled: true,
    fillColor: p.card,
    border: outline,
    enabledBorder: outline,
    focusedBorder: outline.copyWith(borderSide: BorderSide(color: p.link, width: 2)),
  );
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

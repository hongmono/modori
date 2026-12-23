import 'package:flutter/material.dart';
import 'package:modori/core/ui/haptics.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/theme.dart';

/// Holding a row lifts it. Releasing in place opens its menu. Dragging saves the new order.
/// While [arranging], every row also has a handle that moves at once.
class ArrangeList extends StatefulWidget {
  const ArrangeList({super.key, required this.ids, required this.save, required this.item, required this.menu, this.arranging = false});
  final List<String> ids;
  final bool arranging;
  final Future<String?> Function(List<String> ids) save;
  final Widget Function(String id, Widget? handle) item;
  final void Function(String, Offset?) menu;
  @override
  State<ArrangeList> createState() => _ArrangeListState();
}

class _ArrangeListState extends State<ArrangeList> {
  int? start;
  List<String>? saving;

  Future<void> _move(int from, int to) async {
    if (saving != null) return;
    final ids = widget.ids.toList();
    ids.insert(to, ids.removeAt(from));
    setState(() => saving = ids);
    final error = await widget.save(ids);
    if (!mounted) return;
    setState(() => saving = null);
    if (error != null) showNotice(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final ids = saving == null ? widget.ids : [...saving!.where(widget.ids.contains), ...widget.ids.where((id) => !saving!.contains(id))];
    Widget? handle(int i) => !widget.arranging
        ? null
        : ReorderableDragStartListener(
            index: i,
            enabled: saving == null,
            child: SizedBox.square(
              dimension: isMac ? 30 : 44,
              child: Icon(Symbols.drag_indicator, size: 20, color: context.palette.textMuted, semanticLabel: '끌어서 순서 바꾸기'),
            ),
          );
    return ReorderableListView.builder(
      // Keep the scroll offset separate from the enclosing ExpansionTile's bool.
      key: const PageStorageKey('unified-list'),
      primary: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      buildDefaultDragHandles: false,
      itemCount: ids.length,
      itemBuilder: (context, i) {
        final key = ValueKey('move-${ids[i]}');
        final child = widget.item(ids[i], handle(i));
        if (isMac) {
          return MacRow(
            key: key,
            secondary: (at) => widget.menu(ids[i], at),
            child: ReorderableDragStartListener(index: i, enabled: saving == null, child: child),
          );
        }
        return ReorderableDelayedDragStartListener(key: key, index: i, enabled: saving == null, child: child);
      },
      onReorderStart: (i) {
        Haptics.play(Touch.sort, Impact.selection);
        start = i;
      },
      onReorderEnd: (end) {
        final from = start;
        start = null;
        if (!isMac && !widget.arranging && from != null && end == from && from < ids.length) widget.menu(ids[from], null);
      },
      onReorderItem: _move,
      proxyDecorator: (child, _, animation) =>
          Material(elevation: 5, color: Theme.of(context).colorScheme.surface, shape: const StadiumBorder(), child: child),
    );
  }
}

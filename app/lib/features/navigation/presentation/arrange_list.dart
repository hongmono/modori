import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';

/// Holding a row lifts it. Releasing in place opens its menu. Dragging saves the new order.
class ArrangeList extends StatefulWidget {
  const ArrangeList({super.key, required this.ids, this.save, required this.spaces, required this.item, required this.menu});
  final List<String> ids;
  final bool spaces;
  final Future<String?> Function(List<String> ids)? save;
  final Widget Function(String) item;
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
    final s = readApp(context);
    setState(() => saving = ids);
    final error = await (widget.save?.call(ids) ?? s.chat.saveNavigation({'kind': widget.spaces ? 'space' : 'chat', 'order': ids}));
    if (!mounted) return;
    setState(() => saving = null);
    if (error != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    final ids = saving == null ? widget.ids : [...saving!.where(widget.ids.contains), ...widget.ids.where((id) => !saving!.contains(id))];
    return ReorderableListView.builder(
      // Keep the scroll offset separate from the enclosing ExpansionTile's bool.
      key: PageStorageKey(
        widget.save != null
            ? 'unified-list'
            : widget.spaces
            ? 'space-list'
            : 'channel-list',
      ),
      primary: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      buildDefaultDragHandles: false,
      itemCount: ids.length,
      itemBuilder: (context, i) {
        final key = ValueKey('move-${ids[i]}');
        if (isMac) {
          return MacRow(
            key: key,
            secondary: (at) => widget.menu(ids[i], at),
            child: ReorderableDragStartListener(index: i, enabled: saving == null, child: widget.item(ids[i])),
          );
        }
        return ReorderableDelayedDragStartListener(key: key, index: i, enabled: saving == null, child: widget.item(ids[i]));
      },
      onReorderStart: (i) {
        HapticFeedback.selectionClick();
        start = i;
      },
      onReorderEnd: (end) {
        final from = start;
        start = null;
        if (!isMac && from != null && end == from && from < ids.length) widget.menu(ids[from], null);
      },
      onReorderItem: _move,
      proxyDecorator: (child, _, animation) =>
          Material(elevation: 5, color: Theme.of(context).colorScheme.surface, shape: const StadiumBorder(), child: child),
    );
  }
}

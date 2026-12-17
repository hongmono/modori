import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/tasks/presentation/work_row.dart';

/// The line takes this much above the composer.
const handoffLineHeight = 40.0;

/// "맡긴 일 2개 · 답 필요 1" above the composer. Pressing it opens the list right
/// there, upwards, so the line stays under the finger. Nothing handed over, no line.
///
/// It is part of the composer's height and not a layer over the conversation: at
/// the newest message the conversation moves up with it, further back it stands still.
class HandoffStrip extends ConsumerStatefulWidget {
  const HandoffStrip({super.key, required this.shown, required this.listHeight, required this.edge});

  /// False where the same work is already listed, or where there is no room for it.
  final bool shown;

  /// The most the open list may take. It scrolls inside.
  final double listHeight, edge;

  @override
  ConsumerState<HandoffStrip> createState() => _HandoffStripState();
}

class _HandoffStripState extends ConsumerState<HandoffStrip> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    // Only the times move on. Never a network request.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (readApp(context).active) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final work = ref.watch(taskProvider);
    final app = readApp(context);
    final now = app.now();
    final items = widget.shown ? work.handoffs(now) : const <BoardItem>[];
    final open = work.handoffsOpen;
    if (open && widget.shown && items.isEmpty) {
      // The next work starts with a closed line again.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) app.work.openHandoffList(false);
      });
    }
    return Unfold(
      child: items.isEmpty
          ? null
          : Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.edge),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Full width from the start, so opening the list never moves the line.
                      const SizedBox(width: double.infinity),
                      Unfold(child: open ? _list(app, items, now) : null),
                      _line(app, items, open),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _list(AppState app, List<BoardItem> items, DateTime now) => Padding(
    // Room for the shadow.
    padding: const EdgeInsets.only(top: 4),
    child: SoftCard(
      key: const ValueKey('handoff-list'),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.listHeight),
        child: ScrollEdge(
          bottom: true,
          color: context.palette.card,
          child: ListView(
            primary: false,
            shrinkWrap: true,
            padding: const EdgeInsets.all(4),
            children: [
              for (final item in items)
                WorkRow(item, key: ValueKey('handoff-${item.id}'), now: now, onTap: () => app.work.openHandoff(item)),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _line(AppState app, List<BoardItem> items, bool open) {
    final p = context.palette;
    final text = handoffSummary(items);
    final asks = items.first.lane == Lane.review;
    return Semantics(
      button: true,
      expanded: open,
      label: text,
      excludeSemantics: true,
      onTap: () => app.work.openHandoffList(!open),
      child: InkWell(
        key: const ValueKey('handoff-line'),
        borderRadius: BorderRadius.circular(handoffLineHeight / 2),
        onTap: () => app.work.openHandoffList(!open),
        child: SizedBox(
          height: handoffLineHeight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 8),
              if (asks) ...[CircleAvatar(radius: 4, backgroundColor: workTone(context, items.first.session!)), const SizedBox(width: 7)],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(color: p.text, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: 2),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: Motion.of(context, Motion.standard),
                curve: Motion.move,
                child: Icon(Symbols.keyboard_arrow_up, size: 18, color: p.textMuted),
              ),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/tasks/presentation/work_row.dart';

const workPanelWidth = 276.0;

/// Open work beside the conversation, the answers the owner owes first.
/// What the assistant does itself is already said above it.
class WorkPanel extends ConsumerStatefulWidget {
  const WorkPanel({super.key});

  @override
  ConsumerState<WorkPanel> createState() => _WorkPanelState();
}

class _WorkPanelState extends ConsumerState<WorkPanel> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    // Elapsed times only; never a network request.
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
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final work = ref.watch(taskProvider);
    final app = readApp(context);
    final now = app.now();
    final items = work.besides(now);
    return ListView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Semantics(
            header: true,
            child: Text('맡긴 일', style: t.bodySmall!.copyWith(color: p.textMuted)),
          ),
        ),
        for (final item in items) WorkRow(item, key: ValueKey('panel-work-${item.id}'), now: now, onTap: () => app.work.openHandoff(item)),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text('지금은 없어요', style: t.bodyMedium!.copyWith(color: p.textMuted)),
          ),
      ],
    );
  }
}

/// Puts [WorkPanel] beside the conversation on an unfolded phone or a tablet. It
/// comes and goes with the work, so it needs no button.
class WorkDock extends StatefulWidget {
  const WorkDock({super.key, required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  State<WorkDock> createState() => _WorkDockState();
}

class _WorkDockState extends State<WorkDock> {
  @override
  void initState() {
    super.initState();
    if (widget.open) _watch();
  }

  @override
  void didUpdateWidget(WorkDock old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) _watch();
  }

  void _watch() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) readApp(context).work.showPanel(widget.open);
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: widget.open ? 1 : 0),
    duration: Motion.of(context, Motion.standard),
    curve: Motion.move,
    child: widget.child,
    builder: (context, t, child) => Row(
      children: [
        Expanded(key: const ValueKey('work-dock-body'), child: child!),
        if (t > 0)
          ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: t,
              child: ExcludeFocus(
                excluding: !widget.open,
                child: ExcludeSemantics(
                  excluding: !widget.open,
                  child: SizedBox(
                    key: const ValueKey('work-dock'),
                    width: workPanelWidth,
                    child: SafeArea(left: false, child: const RepaintBoundary(child: WorkPanel())),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

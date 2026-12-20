import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/overview_controller.dart';
import 'package:modori/core/ui/theme.dart';

/// Tasks waiting for the owner. Zero while the tasks extension is off.
int waitingTasks(BuildContext context, WidgetRef ref) {
  final waiting = ref.watch(overviewProvider.select((o) => o.dashboard?.counts['needsInput'] ?? 0));
  return context.assistant.tasks ? waiting : 0;
}

String waitingTasksLabel(int count) => '확인이 필요한 작업 $count개';

/// Whether the sidebar stands beside the screen. Its rows already carry the
/// dot, so the menu button leaves it out.
class SidebarShown extends InheritedWidget {
  const SidebarShown({super.key, required this.shown, required super.child});
  final bool shown;
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SidebarShown>()?.shown ?? false;
  @override
  bool updateShouldNotify(SidebarShown oldWidget) => shown != oldWidget.shown;
}

/// Marks the button that leads to a hidden sidebar. Unread messages use a
/// numbered accent badge; this is a plain dot in the "needs input" colour.
class TaskAttention extends ConsumerWidget {
  const TaskAttention({super.key, this.visible = true, this.inset = 0, required this.child});
  final bool visible;

  /// How far the dot sits in from the child's top right corner.
  final double inset;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = waitingTasks(context, ref);
    final shown = visible && count > 0;
    return MergeSemantics(
      child: Semantics(
        value: shown ? waitingTasksLabel(count) : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            if (shown)
              Positioned(
                top: inset,
                right: inset,
                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey('menu-task-dot'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: context.palette.needsInput, shape: BoxShape.circle),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

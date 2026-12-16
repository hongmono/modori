import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/assistant_face.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';

const profilePanelWidth = 276.0;

/// The conversation keeps its full 760pt column beside the panel. At the
/// default 1280pt window this still fits with the sidebar open.
const profilePanelMinSurface = 760 + profilePanelWidth;

const _panelFace = 132.0;
const _panelFaceTop = 30.0;

/// Pushes the conversation aside for the panel with the sidebar's spring. One
/// face travels between the top of the conversation and the panel.
class MacProfileDock extends StatefulWidget {
  const MacProfileDock({
    super.key,
    required this.available,
    required this.open,
    required this.home,
    required this.onToggle,
    required this.toolbar,
    required this.child,
  });

  /// The window is wide enough and the current room is a conversation.
  final bool available;
  final bool open, home;
  final VoidCallback onToggle;

  /// Builds the toolbar from the space to leave for the toggle.
  final Widget Function(double reserve) toolbar;
  final Widget child;

  @override
  State<MacProfileDock> createState() => _MacProfileDockState();
}

class _MacProfileDockState extends State<MacProfileDock> with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this, value: widget.open ? 1 : 0);

  // Only a toggle inside the assistant's own conversation has a place at the
  // top for the face to travel to. Elsewhere it slides in with the panel.
  bool _travels = true;

  @override
  void initState() {
    super.initState();
    if (widget.open) _watch();
  }

  // The session list is otherwise only read while the tasks screen is open.
  void _watch() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) readApp(context).work.showPanel(widget.open);
  });

  @override
  void didUpdateWidget(MacProfileDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    _travels = widget.home && oldWidget.home;
    _watch();
    final end = widget.open ? 1.0 : 0.0;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _progress.value = end;
      return;
    }
    final spring = SpringSimulation(
      macSpring,
      _progress.value,
      end,
      _progress.velocity,
      tolerance: const Tolerance(distance: .002, velocity: .002),
    );
    _progress.animateWith(spring).whenComplete(() {
      if (mounted && !_progress.isAnimating) _progress.value = widget.open ? 1 : 0;
    });
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final face = FaceScope.maybeOf(context)!;
    return LayoutBuilder(
      builder: (context, bounds) => AnimatedBuilder(
        animation: Listenable.merge([_progress, face.motion]),
        child: widget.child,
        builder: (context, child) {
          final t = _progress.value.clamp(0.0, 1.0);
          final width = bounds.maxWidth;
          final collapse = face.value;
          final top = Rect.fromCenter(center: Offset(width / 2, 42 - 22 * collapse), width: faceSize(collapse), height: faceSize(collapse));
          final docked = Rect.fromLTWH(width - (profilePanelWidth + _panelFace) / 2, _panelFaceTop, _panelFace, _panelFace);
          final at = _travels || t == 0 ? Rect.lerp(top, docked, t)! : docked.translate(profilePanelWidth * (1 - t), 0);
          final box = AssistantFace.box(at.width);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                // A window dragged narrow closes the panel over the conversation
                // instead of squeezing it while the spring settles.
                width: math.max(width - profilePanelWidth * t, math.min(width, 760)),
                child: Column(
                  children: [
                    widget.toolbar(widget.available ? 40 * (1 - t) : 0),
                    Expanded(key: const ValueKey('mac-workspace'), child: child!),
                  ],
                ),
              ),
              if (t > 0)
                Positioned(
                  right: -profilePanelWidth * (1 - t),
                  top: 0,
                  bottom: 0,
                  width: profilePanelWidth,
                  child: ExcludeFocus(
                    excluding: !widget.open,
                    child: ExcludeSemantics(
                      excluding: !widget.open,
                      child: const RepaintBoundary(child: ProfilePanel()),
                    ),
                  ),
                ),
              Positioned.fromRect(
                rect: Rect.fromCenter(center: at.center, width: box, height: box),
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.quick),
                  child: widget.home || widget.open ? AssistantFace(size: at.width) : null,
                ),
              ),
              if (widget.available)
                Positioned(
                  right: 10,
                  top: 0,
                  width: 40,
                  height: 40,
                  child: MacFloatButtons(child: Center(child: IconButton(
                    key: const ValueKey('profile-panel-toggle'),
                    tooltip: widget.open ? '오른쪽 칸 숨기기  ⌥⌘B' : '오른쪽 칸 보기  ⌥⌘B',
                    onPressed: widget.onToggle,
                    icon: const Icon(Symbols.dock_to_left, size: 18),
                  ))),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// What the assistant is doing now, under its face. The face itself is drawn
/// by [MacProfileDock] so it can travel.
class ProfilePanel extends ConsumerStatefulWidget {
  const ProfilePanel({super.key});

  @override
  ConsumerState<ProfilePanel> createState() => _ProfilePanelState();
}

class _ProfilePanelState extends ConsumerState<ProfilePanel> {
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
    final status = ref.watch(chatProvider.select((s) => s.directory.rooms.where((r) => r.id == 'chat').firstOrNull?.status));
    final work = ref.watch(taskProvider);
    final s = readApp(context);
    final now = s.now();
    final lanes = buildBoard(
      tasks: work.tasks ?? const [],
      sessions: work.sessions,
      archivedIds: work.archivedIds,
      now: now,
      query: '',
      today: false,
    );
    final items = [...lanes[Lane.review]!, ...lanes[Lane.running]!].take(4);
    return ColoredBox(
      key: const ValueKey('profile-panel'),
      color: p.background,
      // A low window puts the panel away; on its way out it is cut, not squeezed.
      child: ClipRect(
        child: LayoutBuilder(
          builder: (_, box) => OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: math.max(box.maxHeight, 480),
            maxHeight: math.max(box.maxHeight, 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const MacTitleRow(child: SizedBox.shrink()),
                const SizedBox(height: _panelFaceTop + _panelFace + 4 - MacWindow.titleBarHeight),
                // Reserved while idle, so the list below never jumps.
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: MediaQuery.textScalerOf(context).scale(18) + 18),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: ProgressCapsule(status, centered: true)),
                ),
                if (context.assistant.tasks && !work.waitingForWork)
                  Expanded(
                    child: ListView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                          child: Semantics(
                            header: true,
                            child: Text('진행 중인 작업', style: t.bodySmall!.copyWith(color: p.textMuted)),
                          ),
                        ),
                        for (final item in items) _WorkRow(item, now: now),
                        if (items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            child: Text('지금은 없어요', style: t.bodyMedium!.copyWith(color: p.textMuted)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkRow extends StatelessWidget {
  const _WorkRow(this.item, {required this.now});
  final BoardItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final waiting = item.lane == Lane.review;
    return MergeSemantics(
      child: InkWell(
        key: ValueKey('panel-work-${item.id}'),
        borderRadius: BorderRadius.circular(9),
        onTap: () => readApp(context).work.openItem(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                    const SizedBox(height: 2),
                    Text(waiting ? Lane.review.label : item.ongoing(now), style: t.bodySmall!.copyWith(color: p.textMuted)),
                  ],
                ),
              ),
              if (waiting)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: CircleAvatar(radius: 4, backgroundColor: p.needsInput),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

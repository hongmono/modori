import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/call/presentation/call_entry.dart';
import 'package:modori/features/chat/presentation/assistant_face.dart';
import 'package:modori/features/tasks/presentation/tasks_panel.dart';
import 'package:modori/features/today/presentation/today_view.dart';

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
    this.away = false,
    this.tasks = false,
    required this.onToggle,
    this.call = false,
    required this.toolbar,
    required this.child,
  });

  /// The window is wide enough and the current room is a conversation.
  final bool available;
  final bool open, home;

  /// The assistant is out on the desktop, so no face travels here.
  final bool away;

  /// The panel lists handed-over work, so its button says when some waits or runs.
  final bool tasks;
  final VoidCallback onToggle;

  /// The assistant can be called from here.
  final bool call;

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
  void didUpdateWidget(MacProfileDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    _travels = widget.home && oldWidget.home;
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
                    widget.toolbar(((widget.available ? 40 : 0) + (widget.call ? 40 : 0)) * (widget.available ? 1 - t : 1)),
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
                      child: RepaintBoundary(child: ProfilePanel(away: widget.away)),
                    ),
                  ),
                ),
              Positioned.fromRect(
                rect: Rect.fromCenter(center: at.center, width: box, height: box),
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.quick),
                  child: !widget.away && (widget.home || widget.open) ? AssistantFace(size: at.width) : null,
                ),
              ),
              if (widget.call)
                Positioned(
                  right: widget.available ? 50 : 10,
                  top: 0,
                  width: 40,
                  height: 40,
                  child: const MacFloatButtons(child: Center(child: CallButton())),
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
                    icon: TasksMark(visible: widget.tasks && !widget.open, child: const Icon(Symbols.dock_to_left, size: 18)),
                  ))),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Below the assistant's face: the work it handed over, what is ahead today and
/// what was missed. The face itself is drawn by
/// [MacProfileDock] so it can travel.
class ProfilePanel extends StatelessWidget {
  const ProfilePanel({super.key, this.away = false});

  /// Without the face the heading stands beside the buttons at the top, and all else below them.
  final bool away;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const ValueKey('profile-panel'),
    color: context.palette.background,
    // A low window puts the panel away; on its way out it is cut, not squeezed.
    child: ClipRect(
      child: LayoutBuilder(
        builder: (_, box) => OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: math.max(box.maxHeight, 480),
          maxHeight: math.max(box.maxHeight, 480),
          child: Padding(
            padding: EdgeInsets.only(top: !away ? _panelFaceTop + _panelFace + 10 : context.assistant.tasks ? 0 : 44),
            child: context.assistant.tasks
                ? const TasksPanel(underFace: true)
                : ListView(
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                    children: const [TodaySections()],
                  ),
          ),
        ),
      ),
    ),
  );
}

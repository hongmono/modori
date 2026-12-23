import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/settings/presentation/profile.dart';

const faceLarge = 76.0, faceSmall = 34.0;

/// The distance read back into the conversation over which the face shrinks.
const faceTravel = 120.0;

/// Drives the face above the conversation: 0 is large, 1 is small.
/// Lives above the conversation so the Mac window can draw the same face over
/// its toolbar or in its right panel.
class FaceScope extends StatefulWidget {
  const FaceScope({super.key, required this.compact, required this.panel, required this.child});

  /// The keyboard or a short window leaves no room for the large face.
  final bool compact;

  /// The face and the current activity sit in the Mac panel instead.
  final bool panel;
  final Widget child;

  static FaceScopeState? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_FaceData>()?.state;

  @override
  State<FaceScope> createState() => FaceScopeState();
}

class FaceScopeState extends State<FaceScope> with TickerProviderStateMixin {
  bool get _small => widget.compact || widget.panel;
  bool get panel => widget.panel;
  late final _compact = AnimationController(vsync: this, duration: Motion.paced(Motion.standard), value: _small ? 1 : 0);
  late final _scrolled = AnimationController(vsync: this, duration: Motion.paced(Motion.standard));
  late final Listenable motion = Listenable.merge([_compact, _scrolled]);

  /// Without the part that follows the finger, for anything that resizes the list.
  Animation<double> get compact => _compact;
  double get value => 1 - (1 - _compact.value) * (1 - _scrolled.value);

  @override
  void didUpdateWidget(FaceScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.compact || oldWidget.panel) == _small) return;
    _move(_compact, _small ? 1 : 0);
  }

  /// Follows the finger exactly, but eases over jumps such as "go to latest".
  void scrolled(double value) {
    if (_scrolled.isAnimating || (value - _scrolled.value).abs() > .4) {
      _move(_scrolled, value);
    } else if (_scrolled.value != value) {
      _scrolled.value = value;
    }
  }

  void _move(AnimationController controller, double target) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      controller.value = target;
    } else {
      controller.animateTo(target, curve: Motion.move);
    }
  }

  @override
  void dispose() {
    _compact.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FaceData(state: this, panel: widget.panel, child: widget.child);
}

class _FaceData extends InheritedWidget {
  const _FaceData({required this.state, required this.panel, required super.child});
  final FaceScopeState state;
  final bool panel;

  @override
  bool updateShouldNotify(_FaceData oldWidget) => panel != oldWidget.panel || state != oldWidget.state;
}

double faceSize(double collapse) => lerpDouble(faceLarge, faceSmall, collapse)!;

/// The assistant's live face. It has no visible name, so it carries the name
/// for assistive technology, and opens the profile editor.
class AssistantFace extends StatelessWidget {
  const AssistantFace({super.key, required this.size});
  final double size;

  /// Keeps the touch target comfortable around the small face.
  static double box(double size) => size < 48 ? 48 : size;

  @override
  Widget build(BuildContext context) {
    final editable = readApp(context).repository is ProfileApi;
    return Semantics(
      container: true,
      button: editable,
      image: !editable,
      label: context.assistant.name,
      onTapHint: editable ? '프로필 편집' : null,
      child: InkWell(
        key: const ValueKey('assistant-face'),
        customBorder: const CircleBorder(),
        onTap: editable ? () => showProfile(context) : null,
        child: SizedBox.square(
          dimension: box(size),
          child: Center(child: CharacterHeader(size: size)),
        ),
      ),
    );
  }
}

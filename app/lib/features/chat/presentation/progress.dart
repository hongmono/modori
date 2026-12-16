import 'package:modori/features/chat/presentation/character.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';

Widget _pop(Widget child, Animation<double> animation) => FadeTransition(
  opacity: animation,
  child: ScaleTransition(
    scale: Tween(begin: 0.55, end: 1.0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn)),
    child: child,
  ),
);

const receiptStyles = {'paw': '발바닥', 'check': '체크', 'heart': '하트', 'spark': '반짝임', 'avatar': '비서 캐릭터'};
Widget receiptGlyph(BuildContext context, String style) {
  if (style == 'avatar') return const Character.profile(size: 20);
  final icon = switch (style) {
    'check' => Icons.done_rounded,
    'heart' => Icons.favorite_rounded,
    'spark' => Icons.auto_awesome_rounded,
    _ => Icons.pets_rounded,
  };
  return Transform.rotate(
    angle: style == 'paw' ? -0.24 : 0,
    child: Icon(icon, color: context.palette.accent, size: 16),
  );
}

/// Anchor the paw to the actual bubble, independent of pane or text width.
class DeliveryBadge extends StatelessWidget {
  const DeliveryBadge({super.key, this.inline = false, required this.visible, required this.child});
  final bool inline, visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final paw = AnimatedSwitcher(
      duration: Motion.of(context, Motion.standard),
      reverseDuration: Motion.of(context, Motion.quick),
      transitionBuilder: _pop,
      child: !visible
          ? null
          : Semantics(
              label: '${context.assistant.name}에게 전송됐어요',
              child: Container(
                key: const ValueKey('delivery-paw'),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: p.circle,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.background, width: 2),
                  boxShadow: [BoxShadow(color: p.shadow, offset: const Offset(0, 1), blurRadius: 4)],
                ),
                child: receiptGlyph(context, context.assistant.receiptIcon),
              ),
            ),
    );
    // Answer rows start on the leading edge of the animated list item.
    // Keep their badge in flow so it cannot cover the check or be clipped.
    if (inline) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          paw,
          if (visible) const SizedBox(width: 5),
          Flexible(child: child),
        ],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(left: -14, bottom: -3, child: paw),
      ],
    );
  }
}

class ProgressCapsule extends StatelessWidget {
  const ProgressCapsule(this.status, {super.key, this.anchor, this.character = false});
  final bool character;
  final GlobalKey? anchor;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final duration = Motion.of(context, Motion.standard);
    final content = AnimatedSwitcher(
      duration: duration,
      reverseDuration: Motion.of(context, Motion.quick),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(
          sizeFactor: animation.drive(CurveTween(curve: Motion.enter)),
          child: child,
        ),
      ),
      child: status == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4, right: 16),
              child: KeyedSubtree(
                key: anchor,
                child: Container(
                  key: const ValueKey('progress-pill'),
                  padding: character ? const EdgeInsets.fromLTRB(6, 4, 14, 4) : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: p.botBubble, borderRadius: BorderRadius.circular(22)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (character) const Character(CharacterMood.thinking, size: 36) else const _Dots(),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Semantics(
                          liveRegion: true,
                          child: AnimatedSwitcher(
                            duration: Motion.of(context, Motion.quick),
                            layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                            child: Text(
                              status!,
                              key: ValueKey(status),
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.text),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: duration == Duration.zero
          ? content
          : AnimatedSize(duration: duration, curve: Motion.move, alignment: Alignment.centerLeft, child: content),
    );
  }
}

class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> {
  Timer? _timer;
  int _current = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.valuesOf(context).enabled) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 480), (_) => setState(() => _current = (_current + 1) % 3));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 3; i++)
        AnimatedOpacity(
          duration: Motion.of(context, Motion.standard),
          opacity: _timer == null || _current == i ? 1 : 0.35,
          child: Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(color: context.palette.accent, shape: BoxShape.circle),
          ),
        ),
    ],
  );
}

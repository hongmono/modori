import 'package:modori/features/chat/presentation/character.dart';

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
  if (style == 'avatar') return const Character.profile(size: 20, still: true);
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
                  boxShadow: p.cardShadow,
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

/// One line at the default text size is 26 high.
const progressInsets = EdgeInsets.symmetric(horizontal: 11, vertical: 4);

/// Shared with the reply morph, which starts from this exact capsule.
TextStyle progressStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 12, height: 18 / 12, color: context.palette.textMuted);

/// A small white capsule, so work in progress never reads as another message.
class ProgressCapsule extends StatelessWidget {
  const ProgressCapsule(this.status, {super.key, this.anchor, this.character = false, this.centered = false});
  final bool character, centered;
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
              padding: EdgeInsets.only(top: 6, bottom: 4, right: centered ? 0 : 16),
              child: Row(
                mainAxisSize: centered ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  if (character) ...[const Character(CharacterMood.thinking, size: 30, still: true), const SizedBox(width: 6)],
                  Flexible(
                    child: KeyedSubtree(
                      key: anchor,
                      child: Container(
                        key: const ValueKey('progress-pill'),
                        padding: progressInsets,
                        decoration: ShapeDecoration(color: p.circle, shape: const StadiumBorder(), shadows: p.cardShadow),
                        child: Semantics(
                          liveRegion: true,
                          child: AnimatedSwitcher(
                            duration: Motion.of(context, Motion.quick),
                            layoutBuilder: (current, previous) => Stack(alignment: centered ? Alignment.center : Alignment.centerLeft, children: [...previous, ?current]),
                            child: Text(
                              status!,
                              key: ValueKey(status),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: progressStyle(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
    final alignment = centered ? Alignment.topCenter : Alignment.centerLeft;
    return Align(
      alignment: alignment,
      heightFactor: centered ? 1 : null,
      child: duration == Duration.zero
          ? content
          : AnimatedSize(duration: duration, curve: Motion.move, alignment: alignment, child: content),
    );
  }
}

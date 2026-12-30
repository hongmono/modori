import 'package:modori/features/chat/presentation/character.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/ui/dots.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';

Widget _pop(Widget child, Animation<double> animation) => FadeTransition(
  opacity: animation,
  child: ScaleTransition(
    scale: Tween(begin: 0.55, end: 1.0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn)),
    child: child,
  ),
);

const receiptStyles = {'paw': '발바닥', 'check': '체크', 'heart': '하트', 'spark': '반짝임', 'avatar': '비서 캐릭터'};
Widget receiptGlyph(BuildContext context, String style) {
  if (style == 'avatar') return const _ReceiptFace();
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

class _ReceiptFace extends ConsumerWidget {
  const _ReceiptFace();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(petOutProvider) ? Icon(Icons.face_rounded, color: context.palette.accent, size: 16) : const Character.profile(size: 20, still: true);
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
                decoration: BoxDecoration(color: p.circle, shape: BoxShape.circle, boxShadow: p.cardShadow),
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

/// A small white capsule above the composer, so work in progress never reads as another message.
/// It says what the assistant itself does now, or else the name of the work it handed over.
/// Dots show that a reply will come.
class ProgressCapsule extends StatelessWidget {
  const ProgressCapsule(this.status, {super.key, this.anchor, this.character = false, this.thinking = false, this.onTap});
  final bool character, thinking;
  final GlobalKey? anchor;

  /// Opens the work it is about.
  final VoidCallback? onTap;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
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
      child: status == null && !thinking
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (character)
                    Consumer(
                      builder: (_, ref, child) => ref.watch(petOutProvider) ? const SizedBox.shrink() : child!,
                      child: const Padding(padding: EdgeInsets.only(right: 6), child: Character(CharacterMood.thinking, size: 30, still: true)),
                    ),
                  Flexible(
                    child: KeyedSubtree(
                      key: anchor,
                      child: GestureDetector(
                        onTap: onTap,
                        child: Container(
                          key: const ValueKey('progress-pill'),
                          padding: progressInsets,
                          decoration: ShapeDecoration(color: p.circle, shape: const StadiumBorder(), shadows: p.cardShadow),
                          child: Semantics(
                            liveRegion: true,
                            label: thinking ? '${context.assistant.subject} 답을 쓰고 있어요' : null,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // As high as a line of text.
                                if (thinking) SizedBox(height: MediaQuery.textScalerOf(context).scale(18), child: const Dots(size: 5)),
                                if (thinking && status != null) const SizedBox(width: 5),
                                if (status != null)
                                  Flexible(
                                    child: AnimatedSwitcher(
                                      duration: Motion.of(context, Motion.quick),
                                      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                                      child: Text(
                                        status,
                                        key: ValueKey(status),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: progressStyle(context),
                                      ),
                                    ),
                                  ),
                                if (onTap != null) Icon(Symbols.chevron_right, size: 14, color: p.textMuted),
                              ],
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
    return Align(
      alignment: Alignment.centerLeft,
      heightFactor: 1,
      child: duration == Duration.zero
          ? content
          : AnimatedSize(duration: duration, curve: Motion.move, alignment: Alignment.centerLeft, child: content),
    );
  }
}

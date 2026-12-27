import 'package:modori/features/chat/presentation/character.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/domain/tasks.dart';
import 'package:modori/features/tasks/presentation/tasks_panel.dart' show MinuteTicker;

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
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(petOutProvider)
      ? Icon(Icons.face_rounded, color: context.palette.accent, size: 16)
      : const Character.profile(size: 20, still: true);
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

/// A small white capsule above the composer, so work in progress never reads as another message.
/// It says what the assistant does now and, while its background helpers run, what they do.
class ProgressCapsule extends StatefulWidget {
  const ProgressCapsule(this.status, {super.key, this.helpers = const [], this.onHelpers, this.anchor, this.character = false});
  final bool character;
  final GlobalKey? anchor;
  final String? status;

  /// The helpers that run now, the longest running first.
  final List<WorkSession> helpers;

  /// Opens the list of the work, while there are helpers.
  final VoidCallback? onHelpers;

  @override
  State<ProgressCapsule> createState() => _ProgressCapsuleState();
}

class _ProgressCapsuleState extends State<ProgressCapsule> with MinuteTicker {
  /// How long the longest helper has run and how many there are. It is never cut off.
  String? _helped(DateTime now) {
    final first = widget.helpers.firstOrNull;
    if (first == null) return null;
    final time = BoardItem(null, first).ongoing(now), count = widget.helpers.length;
    if (widget.status != null) return ' · 뒤에서 $count개 · $time';
    return count == 1 ? ' · $time' : ' · $time 외 ${count - 1}개';
  }

  @override
  Widget build(BuildContext context) {
    final ProgressCapsule(:character, :anchor, :helpers, :onHelpers) = widget;
    final status = widget.status ?? helpers.firstOrNull?.step;
    final helped = _helped(readApp(context).now());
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
          : GestureDetector(
              // With helpers the room around the capsule belongs to it, so that a finger finds it.
              behavior: helpers.isEmpty ? HitTestBehavior.deferToChild : HitTestBehavior.opaque,
              onTap: helpers.isEmpty ? null : onHelpers,
              child: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (character)
                      Consumer(
                        builder: (_, ref, child) => ref.watch(petOutProvider) ? const SizedBox.shrink() : child!,
                        child: const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: Character(CharacterMood.thinking, size: 30, still: true),
                        ),
                      ),
                    Flexible(
                      child: KeyedSubtree(
                        key: anchor,
                        child: Container(
                          key: const ValueKey('progress-pill'),
                          padding: progressInsets,
                          decoration: ShapeDecoration(color: p.circle, shape: const StadiumBorder(), shadows: p.cardShadow),
                          child: Semantics(
                            // Helpers change their step every few seconds. Only the assistant's own state is read out.
                            liveRegion: widget.status != null,
                            button: helpers.isNotEmpty && onHelpers != null,
                            child: LayoutBuilder(
                              builder: (context, box) => Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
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
                                  if (helped != null)
                                    ConstrainedBox(
                                      // Only very large text on a narrow screen reaches this.
                                      constraints: BoxConstraints(maxWidth: box.maxWidth * .8),
                                      child: Text(
                                        helped,
                                        key: const ValueKey('progress-helpers'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: progressStyle(context),
                                      ),
                                    ),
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

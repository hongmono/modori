import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/speech.dart';

const _reactions = ['❤️', '👍', '👎', '😂', '‼️', '❓'];

Future<String?> showMessageMenu(BuildContext context, ChatMessage message, Object heroTag, Widget preview, {Offset? at, bool listen = false}) {
  final box = context.findRenderObject()! as RenderBox;
  final anchor = box.localToGlobal(Offset.zero);
  final writable = message.room != 'alerts';
  final actions = [
    if (writable) ('reply', '답장', Symbols.reply),
    if (message.text.isNotEmpty) ('copy', '복사', Symbols.content_copy),
    if (message.text.isNotEmpty) ('select', '텍스트 선택', Symbols.text_select_start),
    if (listen) speech.message == message.id ? ('listen', '멈추기', Symbols.stop_circle) : ('listen', '듣기', Symbols.volume_up),
    ('share', '공유', Symbols.ios_share),
    if (message.mine) ('edit', '메시지 수정', Symbols.edit),
  ];
  if (at != null) {
    return macMenu(context, at, actions, header: !writable ? null : Builder(builder: (context) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final emoji in _reactions)
          IconButton(
            tooltip: emoji,
            isSelected: message.ownerReactions.contains(emoji),
            onPressed: () => Navigator.pop(context, emoji),
            icon: Text(emoji, style: const TextStyle(fontSize: 16)),
          ),
      ],
    )));
  }
  FocusScope.of(context).unfocus();
  final duration = Motion.of(context, Motion.standard);
  // PageRoute participates in the Navigator's shared-element transition.
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<String>(
    opaque: false,
    allowSnapshotting: false,
    barrierDismissible: true,
    barrierLabel: '메뉴 닫기',
    barrierColor: Colors.transparent,
    transitionDuration: duration,
    reverseTransitionDuration: Motion.of(context, Motion.quick),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation.drive(CurveTween(curve: Motion.enter)), child: child),
    pageBuilder: (context, _, _) {
      void choose(String action) => Navigator.pop(context, action);
      final p = context.palette;
      // A light page stays light behind the menu; a dark one needs more dimming.
      final scrim = Theme.of(context).brightness == Brightness.dark ? const Color(0x99000000) : const Color(0x3d000000);
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('dismiss-menu'),
              onTap: () => Navigator.pop(context),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                child: ColoredBox(color: scrim),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: MacWindow.fullScreen,
            builder: (context, fullScreen, _) {
              final topInset = math.max(10.0, MacWindow.topInset(fullScreen));
              return SafeArea(
                minimum: EdgeInsets.fromLTRB(10, topInset, 10, 10),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final w = math.min(284.0, constraints.maxWidth);
                    final compact = constraints.maxHeight < 370;
                    final bar = writable ? (compact ? 46.0 : 56.0) : 0.0;
                    final row = compact ? 40.0 : 48.0;
                    final remaining = constraints.maxHeight - bar - actions.length * row - 32;
                    final shadow = BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: p.floatShadow);
                    return CustomSingleChildLayout(
                      delegate: _NearMessage(
                        anchor - Offset(10, bar + 10 + math.max(topInset, MediaQuery.paddingOf(context).top)),
                      ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: SingleChildScrollView(
                      hitTestBehavior: HitTestBehavior.deferToChild,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (writable) ...[
                            Material(
                              color: p.raised,
                              shape: const StadiumBorder(),
                              child: SizedBox(
                                width: w,
                                height: bar,
                                child: Row(
                                  children: [
                                    for (final emoji in _reactions)
                                      Expanded(
                                        child: Semantics(
                                          button: true,
                                          selected: message.ownerReactions.contains(emoji),
                                          child: InkWell(
                                            key: ValueKey('react-$emoji'),
                                            customBorder: const CircleBorder(),
                                            onTap: () => choose(emoji),
                                            child: Center(
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: message.ownerReactions.contains(emoji) ? p.selected : Colors.transparent,
                                                ),
                                                child: Padding(
                                                  padding: const EdgeInsets.all(5),
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(emoji, style: const TextStyle(fontSize: 27)),
                                                  ),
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
                            const SizedBox(height: 10),
                          ],
                          HeroMode(
                            enabled: duration != Duration.zero,
                            child: Hero(
                              tag: heroTag,
                              createRectTween: (a,b) => RectTween(begin:a,end:b),
                              flightShuttleBuilder: (_, _, _, _, _) => Material(type: MaterialType.transparency,
                                child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(),child: IgnorePointer(child:preview))),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxHeight: math.max(52.0, remaining)),
                                child: SingleChildScrollView(child: IgnorePointer(child: preview)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          DecoratedBox(
                            decoration: shadow,
                            child: Material(
                            color: p.raised,
                            borderRadius: shadow.borderRadius,
                            clipBehavior: Clip.antiAlias,
                            child: SizedBox(
                              width: w,
                              child: Column(
                                children: [
                                  for (final (action, label, icon) in actions)
                                    InkWell(
                                      onTap: () => choose(action),
                                      child: SizedBox(
                                        height: row,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 16),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  label,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(color: p.text, fontWeight: FontWeight.w500, fontSize: 17),
                                                ),
                                              ),
                                              Icon(icon, color: p.text, size: 22),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
            },
          ),
        ],
      );
    },
  ));
}

class _NearMessage extends SingleChildLayoutDelegate {
  const _NearMessage(this.anchor);
  final Offset anchor;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(maxWidth: math.min(c.maxWidth, 550), maxHeight: c.maxHeight);
  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(anchor.dx.clamp(0, math.max(0.0, size.width - childSize.width)), anchor.dy.clamp(0, math.max(0.0, size.height - childSize.height)));
  @override
  bool shouldRelayout(_NearMessage oldDelegate) => oldDelegate.anchor != anchor;
}

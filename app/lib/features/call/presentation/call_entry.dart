import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/call/presentation/call_controller.dart';
import 'package:modori/features/call/presentation/call_screen.dart';
import 'package:modori/features/chat/domain/conversations.dart';

/// Starts a call, or goes back to the one that runs.
class CallButton extends StatelessWidget {
  const CallButton({super.key});

  @override
  Widget build(BuildContext context) {
    final call = readApp(context).call;
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final hint = call.active ? '통화로 돌아가기' : '${context.assistant.name}에게 전화 걸기';
        const icon = Icon(Symbols.call);
        if (isMac) {
          return IconButton(key: const ValueKey('call-button'), tooltip: hint, onPressed: call.start, icon: const Icon(Symbols.call, size: 18));
        }
        return FloatCircle(key: const ValueKey('call-button'), size: 44, tooltip: hint, onTap: call.start, child: icon);
      },
    );
  }
}

/// The running call right above the composer: how long it goes, and the way to end it.
class CallCapsule extends StatelessWidget {
  const CallCapsule({super.key});

  /// With its distance to what lies above.
  static double height(BuildContext context) => _line(context) + 6;
  static double _line(BuildContext context) => (MediaQuery.textScalerOf(context).scale(22) + 12).clamp(isMac ? 38.0 : 46.0, 72.0);

  @override
  Widget build(BuildContext context) {
    final call = readApp(context).call;
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final duration = Motion.of(context, Motion.standard);
        final height = _line(context), end = height - 10;
        final style = Theme.of(context).textTheme.bodyMedium!.copyWith(color: Colors.white, fontWeight: FontWeight.w500);
        final name = context.assistant.name;
        final code = name.runes.last;
        final last = code >= 0xac00 && code <= 0xd7a3 ? (code - 0xac00) % 28 : 0;
        final capsule = !call.active
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 2),
                child: Material(
                  key: const ValueKey('call-capsule'),
                  color: callGreen,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: call.show,
                    child: SizedBox(
                      height: height,
                      child: Row(
                        children: [
                          const SizedBox(width: 16),
                          const Icon(Symbols.call, fill: 1, size: 18, color: Colors.white),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Row(
                              spacing: 6,
                              children: [
                                Flexible(
                                  child: Text(
                                    switch (call.phase) {
                                      CallPhase.connecting => '$name에게 거는 중',
                                      CallPhase.reconnecting => '다시 연결하는 중',
                                      _ => '$name${last == 0 ? '와' : '과'} 통화 중',
                                    },
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style,
                                  ),
                                ),
                                if (call.phase != CallPhase.connecting) CallClock(call, style: style),
                              ],
                            ),
                          ),
                          Tooltip(
                            message: '끊기',
                            child: Material(
                              color: Colors.white,
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: MetaData(
                                metaData: TapImpact.confirm,
                                child: InkWell(
                                  key: const ValueKey('capsule-end'),
                                  onTap: call.hangUp,
                                  child: SizedBox.square(
                                    dimension: end,
                                    child: const Icon(Symbols.call_end, fill: 1, size: 20, color: callRed),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                      ),
                    ),
                  ),
                ),
              );
        return duration == Duration.zero
            ? capsule
            : AnimatedSize(duration: duration, curve: Motion.move, alignment: Alignment.bottomCenter, child: capsule);
      },
    );
  }
}

/// Under what was said in a call.
class CallNote extends StatelessWidget {
  const CallNote(this.mark, {super.key});
  final CallMark mark;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Symbols.phone_in_talk, size: 14, color: context.palette.textMuted),
        const SizedBox(width: 4),
        Text(mark.interrupted ? '통화 · 끊김' : '통화', style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

/// "통화 시작 · 오후 9:03", "통화 종료 · 4분 12초"
String callEdge(ChatMessage message) => switch (message.spoken!) {
  CallMark(kind: CallKind.end, :final seconds?) => '통화 종료 · ${callLength(seconds)}',
  CallMark(kind: CallKind.end) => '통화 종료',
  _ => '통화 시작 · ${kstTime(message.at)}',
};

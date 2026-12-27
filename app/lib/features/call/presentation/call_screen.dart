import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/call/domain/call.dart';
import 'package:modori/features/call/presentation/call_controller.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/voice_wave.dart';

/// A running call and its end. White on them reads in both brightnesses (≥ 4.5:1).
const callGreen = Color(0xFF37773F), callRed = Color(0xFFC0453A);

String callClock(int seconds) {
  final (hours, minutes) = (seconds ~/ 3600, seconds ~/ 60 % 60);
  final rest = '${seconds % 60}'.padLeft(2, '0');
  return hours > 0 ? '$hours:${'$minutes'.padLeft(2, '0')}:$rest' : '$minutes:$rest';
}

/// "4분 12초" on the line that ends a call.
String callLength(int seconds) => [
  if (seconds >= 3600) '${seconds ~/ 3600}시간',
  if (seconds >= 60 && seconds ~/ 60 % 60 > 0) '${seconds ~/ 60 % 60}분',
  if (seconds % 60 > 0 || seconds < 60) '${seconds % 60}초',
].join(' ');

class CallClock extends StatelessWidget {
  const CallClock(this.call, {super.key, required this.style});
  final CallController call;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: call.seconds,
    builder: (_, seconds, _) => Text(
      callClock(seconds),
      key: const ValueKey('call-clock'),
      maxLines: 1,
      style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
  );
}

/// The call on the whole phone screen, or in the place of the conversation on the Mac.
class CallScreen extends StatelessWidget {
  const CallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final call = readApp(context).call;
    return ColoredBox(
      key: const ValueKey('call-screen'),
      color: context.palette.background,
      child: ListenableBuilder(
        listenable: call,
        builder: (context, _) => Column(
          children: [
            if (isMac) const MacTitleRow(child: SizedBox.shrink()),
            Expanded(
              child: SafeArea(
                child: LayoutBuilder(builder: (context, box) => _layout(context, call, box.biggest)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, CallController call, Size size) {
    final low = size.height < 520;
    final text = MediaQuery.textScalerOf(context);
    final face = low ? math.min(96.0, size.height * .3) : (size.height * .22).clamp(112.0, 176.0);
    final mood = [
      Character(_mood(call), size: face),
      SizedBox(height: low ? 6 : 16),
      _State(call),
    ];
    final words = _Words(call);
    final buttons = _Buttons(call);
    final header = _Header(call);
    if (low) {
      return Column(
        children: [
          header,
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(child: Column(children: mood)),
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: words)),
                      Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 8), child: buttons),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    // On the large window the parts stay together in the middle instead of spreading over its height.
    final rest = isMac ? math.min(size.height, 620.0) : size.height;
    return Center(
      child: SizedBox(
        height: rest,
        child: Column(
          children: [
            header,
            const Spacer(flex: 2),
            ...mood,
            const SizedBox(height: 20),
            Expanded(
              flex: 7,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 480, minHeight: text.scale(48)),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 28), child: words),
              ),
            ),
            Padding(padding: EdgeInsets.fromLTRB(12, 12, 12, isMac ? 28 : 24), child: buttons),
          ],
        ),
      ),
    );
  }

  static CharacterMood _mood(CallController call) => switch (call.phase) {
    CallPhase.failed || CallPhase.off => CharacterMood.sleeping,
    CallPhase.connecting || CallPhase.reconnecting => CharacterMood.waiting,
    CallPhase.talking => switch (call.talk) {
      Talk.listening => call.muted ? CharacterMood.idle : CharacterMood.listening,
      Talk.thinking => CharacterMood.thinking,
      Talk.speaking => CharacterMood.answering,
    },
  };
}

class _Header extends StatelessWidget {
  const _Header(this.call);
  final CallController call;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isMac)
            FloatCircle(size: 44, onTap: call.hide, tooltip: '채팅으로', child: const Icon(Symbols.keyboard_arrow_down)),
          Expanded(
            child: Column(
              children: [
                Text(context.assistant.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                if (call.phase == CallPhase.talking || call.phase == CallPhase.reconnecting) CallClock(call, style: t.bodySmall!),
              ],
            ),
          ),
          if (!isMac) const SizedBox(width: 44),
        ],
      ),
    );
  }
}

/// What the call does now, in words and as a wave or three dots.
class _State extends StatelessWidget {
  const _State(this.call);
  final CallController call;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (words, sign) = switch (call.phase) {
      CallPhase.failed => (CallController.message(call.failure!), null),
      CallPhase.off => ('', null),
      CallPhase.connecting => ('연결하고 있어요', const _Dots()),
      CallPhase.reconnecting => ('연결이 끊겨 다시 잇고 있어요', const _Dots()),
      CallPhase.talking => switch (call.talk) {
        Talk.listening => (
          call.muted ? '음소거했어요' : '듣고 있어요',
          VoiceWave(key: const ValueKey('call-mine'), levels: call.mine),
        ),
        Talk.thinking => ('생각하고 있어요', const _Dots()),
        Talk.speaking => ('말하고 있어요', VoiceWave(key: const ValueKey('call-theirs'), levels: call.theirs, color: p.accent)),
      },
    };
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            words,
            key: const ValueKey('call-state'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: p.textMuted),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: 240,
          height: 36,
          child: AnimatedSwitcher(duration: Motion.of(context, Motion.quick), child: sign),
        ),
      ],
    );
  }
}

class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.still(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _turn,
        builder: (_, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.lerp(p.textMuted.withValues(alpha: .45), p.text, math.max(0, math.sin((_turn.value - i / 5) * 2 * math.pi))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The last thing that was said, while it is said. Of a long answer the end stays in sight.
class _Words extends StatelessWidget {
  const _Words(this.call);
  final CallController call;

  @override
  Widget build(BuildContext context) {
    final hint = switch (call.phase) {
      CallPhase.failed => switch (call.failure!) {
        CallFailure.denied => '통화하려면 설정에서 마이크를 허용해 주세요.',
        CallFailure.devices => '시스템 설정의 사운드에서 다른 마이크나 스피커를 고르고 다시 걸어 주세요.',
        CallFailure.unavailable => '네트워크를 확인하고 잠시 뒤 다시 걸어 주세요.',
        CallFailure.lost => '여기까지 나눈 말은 채팅에 남아 있어요.',
      },
      _ => null,
    };
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        reverse: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight, minWidth: box.maxWidth),
          child: Align(
            alignment: Alignment.topCenter,
            child: Text(
              hint ?? call.caption?.text ?? '',
              key: const ValueKey('call-words'),
              textAlign: TextAlign.center,
              style: hint == null ? t.bodyLarge!.copyWith(fontSize: 18, height: 28 / 18) : t.bodyMedium!.copyWith(color: context.palette.textMuted),
            ),
          ),
        ),
      ),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons(this.call);
  final CallController call;

  @override
  Widget build(BuildContext context) {
    final buttons = call.phase == CallPhase.failed
        ? [
            if (call.failure == CallFailure.denied)
              _Round(icon: Symbols.settings, label: '설정 열기', onTap: call.openSettings)
            else
              _Round(key: const ValueKey('call-again'), icon: Symbols.call, label: '다시 걸기', color: callGreen, onTap: call.start),
            _Round(icon: Symbols.close, label: '닫기', onTap: call.hide),
          ]
        : [
            _Round(
              key: const ValueKey('call-mute'),
              icon: call.muted ? Symbols.mic_off : Symbols.mic,
              label: '음소거',
              on: call.muted,
              onTap: call.mute,
            ),
            if (CallController.hasEarpiece)
              _Round(key: const ValueKey('call-speaker'), icon: Symbols.volume_up, label: '스피커', on: call.speaker, onTap: call.toggleSpeaker),
            _Round(key: const ValueKey('call-end'), icon: Symbols.call_end, label: '끊기', color: callRed, onTap: call.hangUp),
            _Round(key: const ValueKey('call-chat'), icon: Symbols.chat_bubble, label: '채팅 보기', onTap: call.hide),
          ];
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: buttons.length * (isMac ? 84.0 : 96.0)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final button in buttons) Expanded(child: button)],
        ),
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({super.key, required this.icon, required this.label, required this.onTap, this.on, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Whether a switch is on. Null for a plain button.
  final bool? on;

  /// Fills the button. Its icon is white then.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final size = isMac ? 48.0 : 60.0;
    final fill = color ?? (on == true ? p.ink : null);
    return Semantics(
      container: true,
      button: true,
      toggled: on,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatSurface(
            shape: const CircleBorder(),
            color: fill,
            child: MetaData(
              metaData: TapImpact.confirm,
              child: InkWell(
                onTap: onTap,
                child: SizedBox.square(
                  dimension: size,
                  child: Icon(
                    icon,
                    size: isMac ? 22 : 26,
                    fill: color == null ? 0 : 1,
                    color: color != null ? Colors.white : on == true ? p.onInk : p.text,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

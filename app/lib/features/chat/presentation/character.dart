import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rive/rive.dart' as rive;

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/quiet.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';

import 'package:modori/features/character/character_session.dart';

import 'character_gesture.dart';
import 'character_mood.dart';
import 'desktop_pet.dart';

export 'package:modori/features/character/character_session.dart' show CharacterMood;

/// All profile surfaces share the same decoded file.
class CharacterRuntime {
  static final file = ValueNotifier<rive.File?>(null);
  static final powerSaving = ValueNotifier(false);
  static Future<void>? _loading;

  static Future<void> refreshPower() async {
    if (!Platform.isAndroid && !Platform.isMacOS && !Platform.isIOS) return;
    try {
      powerSaving.value = await Battery().isInBatterySaveMode;
    } catch (_) {
      // A desktop without battery reporting still follows Reduce Motion.
    }
  }

  static bool _resting = false, _requested = false;
  static int _generation = 0;

  static void rest(bool value) {
    if (_resting == value) return;
    _resting = value;
    CharacterRig.rest(value);
    if (!value) {
      if (_requested) unawaited(load());
      return;
    }
    _generation++;
    _loading = null;
    final old = file.value;
    file.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  static Future<void> load() {
    _requested = true;
    if (_resting) return Future.value();
    return _loading ??= _load(_generation);
  }

  static Future<void> _load(int generation) async {
    await refreshPower();
    try {
      await rive.RiveNative.init();
      final decoded = await rive.File.asset('assets/character/mochi.riv', riveFactory: rive.Factory.flutter);
      if (generation == _generation) {
        file.value = decoded;
      } else {
        decoded?.dispose();
      }
    } catch (_) {
      // Use the still from the same character if native playback is unavailable.
      debugPrint('Mochi character unavailable');
    }
  }
}

// Used for reduced motion, loading and inactive views. Never mix a character
// with the old uploaded profile photo, even for a single frame.
class AssistantPortrait extends StatelessWidget {
  const AssistantPortrait({super.key, required this.size, this.rig});
  final double size;
  final CharacterRig? rig;

  @override
  Widget build(BuildContext context) => Image(
    image: rig?.portrait ?? const AssetImage('assets/character/idle.png'),
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}

class Character extends ConsumerWidget {
  const Character(this.mood, {super.key, required this.size, this.preview, this.still = false}) : sample = false;
  const Character.profile({super.key, required this.size, this.still = false})
    : mood = CharacterMood.idle,
      preview = null,
      sample = false;

  /// Shows a look to choose, not the assistant itself.
  const Character.sample(this.mood, {super.key, required this.size, this.preview}) : still = false, sample = true;

  /// Stays while the assistant is out on the desktop. Every other face leaves.
  final bool sample;

  /// Small repeats of the face stay still, so only one moves at a time.
  final bool still;
  final CharacterRig? preview;
  final CharacterMood mood;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!sample && ref.watch(petOutProvider)) return const SizedBox.shrink();
    if (!TickerMode.valuesOf(context).enabled) return SizedBox.square(dimension: size);
    final preference = ref.watch(settingsProvider.select((s) => s.characterMotion));
    final visible =
        ref.watch(foregroundProvider) &&
        !MediaQuery.disableAnimationsOf(context) &&
        ModalRoute.isCurrentOf(context) != false;
    final moving = visible && preference != false && !still;
    final session = ref.read(appProvider).character;
    return ValueListenableBuilder(
      valueListenable: session.active,
      builder: (_, active, _) {
        final rig = preview ?? active;
        final portrait = AssistantPortrait(size: size, rig: rig);
        if (!moving) return portrait;
        return ValueListenableBuilder(
          valueListenable: CharacterRuntime.powerSaving,
          builder: (_, saving, _) {
            if (saving && preference == null) return portrait;
            if (rig != null) {
              return ValueListenableBuilder(
                valueListenable: rig.decoded,
                builder: (_, file, _) => file == null ? portrait : CharacterPlayer(file, mood, size: size),
              );
            }
            return ValueListenableBuilder(
              valueListenable: CharacterRuntime.file,
              builder: (_, file, _) => file == null ? portrait : CharacterPlayer(file, mood, size: size),
            );
          },
        );
      },
    );
  }
}

class CharacterPlayer extends StatelessWidget {
  const CharacterPlayer(this.file, this.mood, {super.key, required this.size});
  final rive.File file;
  final CharacterMood mood;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: IgnorePointer(
      child: RepaintBoundary(
        child: ValueListenableBuilder(
          valueListenable: Quiet.value,
          builder: (_, quiet, child) => TickerMode(enabled: !quiet, child: child!),
          child: CharacterGesture(mood, _LiveCharacter(file, mood, key: ObjectKey(file))),
        ),
      ),
    ),
  );
}

class _LiveCharacter extends StatefulWidget {
  const _LiveCharacter(this.file, this.mood, {super.key});
  final rive.File file;
  final CharacterMood mood;
  @override
  State<_LiveCharacter> createState() => _LiveCharacterState();
}

class _LiveCharacterState extends State<_LiveCharacter> {
  // How long this track has been playing.
  final _played = Stopwatch()..start();
  Timer? _stop;

  late final controller = characterController(widget.file);
  // The supplied state machine is authored with a legacy Number input.
  // ignore: deprecated_member_use
  late final input = controller.stateMachine.number('state')!;

  @override
  void initState() {
    super.initState();
    input.value = widget.mood.track.toDouble();
    Quiet.value.addListener(_rest);
    _rest();
  }

  /// Stands still once nothing happens, in the pose its round begins with and
  /// not in the middle of a blink. What it does for an answer goes on.
  void _rest() {
    _stop?.cancel();
    final busy = const {CharacterMood.thinking, CharacterMood.answering, CharacterMood.listening}.contains(widget.mood);
    if (busy || !Quiet.value.value) {
      _played.start();
      if (!controller.active) controller.active = true;
      return;
    }
    if (!controller.active) return;
    final animation = controller.artboard.animationNamed(widget.mood == CharacterMood.sleeping ? 'sleep' : 'idle');
    final round = ((animation?.duration ?? 0) * 1000).round();
    animation?.dispose();
    final left = round == 0 ? 0 : round - _played.elapsedMilliseconds % round;
    _stop = Timer(Duration(milliseconds: left), () {
      _played.stop();
      controller.active = false;
    });
  }

  @override
  void didUpdateWidget(_LiveCharacter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood == widget.mood) return;
    input.value = widget.mood.track.toDouble();
    if (oldWidget.mood.track != widget.mood.track) _played.reset();
    _rest();
  }

  @override
  void dispose() {
    _stop?.cancel();
    Quiet.value.removeListener(_rest);
    input.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => rive.RiveWidget(controller: controller);
}

class CharacterHeader extends ConsumerStatefulWidget {
  const CharacterHeader({super.key, required this.size});
  final double size;
  @override
  ConsumerState<CharacterHeader> createState() => _CharacterHeaderState();
}

class _CharacterHeaderState extends ConsumerState<CharacterHeader> {
  late final session = ref.read(appProvider).character;
  late final mood = MoodTracker(ProviderScope.containerOf(context, listen: false), quiet: const Duration(minutes: 5));
  void _greet() {
    if (!mounted || session.greeted || CharacterRuntime.file.value == null && session.active.value == null) return;
    session.greeted = true;
    if (session.pulse.value == null) session.signal(CharacterMood.greeting);
  }

  @override
  void initState() {
    super.initState();
    CharacterRuntime.file.addListener(_greet);
    session.active.addListener(_greet);
    WidgetsBinding.instance.addPostFrameCallback((_) => _greet());
  }

  @override
  void dispose() {
    CharacterRuntime.file.removeListener(_greet);
    session.active.removeListener(_greet);
    mood.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: mood,
    builder: (_, mood, _) => IgnorePointer(child: Character(mood, size: widget.size)),
  );
}

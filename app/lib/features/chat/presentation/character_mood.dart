import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/overview_controller.dart';
import 'package:modori/core/ui/quiet.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';

typedef _Signal = ({bool? delivered, bool engine, bool failed, String? id, bool loaded, bool question, String? status, String? text});

/// What the assistant is doing now. The face in the app and the character on the
/// desktop read the same rules, each through its own tracker.
class MoodTracker extends ChangeNotifier implements ValueListenable<CharacterMood> {
  /// Without [quiet] the character never falls asleep on its own, only when the hub is out of reach.
  MoodTracker(ProviderContainer container, {this.quiet}) : session = container.read(appProvider).character {
    _subscriptions = [
      container.listen<bool>(
        overviewProvider.select(
          (s) => s.error != null || (s.dashboard?.services.any((service) => service.id == 'engine' && !service.ok) ?? false),
        ),
        (_, offline) {
          _offline = offline;
          _update();
        },
        fireImmediately: true,
      ),
      container.listen<_Signal>(_signal, _changed, fireImmediately: true),
    ];
    _session.addListener(_update);
    _wake();
    _update();
  }

  static final _signal = chatProvider.select((s) {
    final m = s.messages.firstOrNull;
    final status = s.directory.rooms.where((r) => r.id == 'chat').firstOrNull?.status;
    return (
      loaded: s.version != null,
      id: m?.id,
      text: m?.text,
      question: m?.question != null && m?.answer == null && m?.closed == false,
      engine: m?.author == 'engine',
      delivered: m?.delivered,
      status: status,
      failed: s.error != null,
    );
  });

  final Duration? quiet;
  final CharacterSession session;
  late final _session = Listenable.merge([session.pulse, session.work, session.listening]);
  late final List<ProviderSubscription<Object?>> _subscriptions;
  Timer? _quiet, _answer;
  bool _offline = false, _failed = false, _question = false, _asleep = false;
  String? _status;
  CharacterMood _mood = CharacterMood.idle;

  @override
  CharacterMood get value => _mood;

  void _changed(_Signal? before, _Signal next) {
    _failed = next.failed;
    _question = next.question;
    _status = next.status;
    if (before != null) {
      _wake();
      _answer?.cancel();
      _answer = null;
      if (next.engine && (before.loaded || before.status != null) && (before.id != next.id || before.text != next.text)) {
        if (next.question && before.id != next.id) session.signal(CharacterMood.surprised);
        _answer = Timer(const Duration(milliseconds: 2400), () {
          _answer = null;
          _update();
        });
      }
    }
    _update();
  }

  void _wake() {
    _asleep = false;
    _quiet?.cancel();
    if (quiet case final quiet?) {
      _quiet = Timer(quiet, () {
        _asleep = true;
        _update();
      });
    }
  }

  void _update() {
    final pulse = session.pulse.value;
    final work = session.work.value;
    final mood = _offline || _failed
        ? CharacterMood.sleeping
        : pulse != null && pulse != CharacterMood.greeting
        ? pulse
        : _status != null
        ? CharacterMood.thinking
        : _answer != null && !_question
        ? CharacterMood.answering
        : session.listening.value
        ? CharacterMood.listening
        : work != null && work.running > work.waiting
        ? CharacterMood.supervising
        : _question || (work?.waiting ?? 0) > 0
        ? CharacterMood.waiting
        : _asleep
        ? CharacterMood.sleeping
        : pulse ?? CharacterMood.idle;
    if (mood == _mood) return;
    _mood = mood;
    // The first mood comes while the face is built.
    scheduleMicrotask(Quiet.wake);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _session.removeListener(_update);
    _quiet?.cancel();
    _answer?.cancel();
    super.dispose();
  }
}

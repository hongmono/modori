import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show AccessibilityFeatures;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;

import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/settings/presentation/app_settings.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';

import 'character.dart' show CharacterRuntime;
import 'character_mood.dart';
import 'chat_controller.dart';
import 'pet_frames.dart';

/// [supported] is false wherever the desktop cannot hold a character, and its switch is not shown.
/// [out] is true only while the window is really there. [size] is in percent.
typedef PetState = ({bool supported, bool out, bool failed, int size});

final petProvider = NotifierProvider<PetController, PetState>(PetController.new);

/// The assistant is in one place at a time: while this is true, no face stands in the app.
final petOutProvider = petProvider.select((s) => s.out);

/// Puts the assistant on the Mac desktop. The window, its walk and its clicks are native;
/// this side draws the frames it asks for and tells it what happens in the conversation.
class PetController extends Notifier<PetState> with WidgetsBindingObserver {
  static const _channel = MethodChannel('modori/pet');

  /// Sixty pictures a second. A method call copies each a few times, and clearing the copies away
  /// costs more than the drawing. Plain bytes go as they are.
  static const _frames = BasicMessageChannel<ByteData>('modori/pet/frame', BinaryCodec());

  static const sizes = [50, 75, 100, 125, 150];

  /// Pixels of a frame before the window has said how dense its screen is.
  static const _firstSide = 330;

  @visibleForTesting
  static Future<PetArtist> Function(Uint8List? animation) openArtist = PetFrames.open;

  late final AppState app = ref.read(appProvider);
  PetArtist? _artist;
  MoodTracker? _mood;
  Future<void> _turn = Future.value();
  final _subscriptions = <ProviderSubscription<Object?>>[];
  Map<String, int>? _replies;
  String? _replyRoom;
  int _drawing = 0;
  final _retired = <PetArtist>[];

  @override
  PetState build() {
    ref.onDispose(_close);
    return (supported: false, out: false, failed: false, size: _savedSize);
  }

  /// Once per launch. Brings the character out again where the owner left it out.
  Future<void> start() async {
    if (defaultTargetPlatform != TargetPlatform.macOS) return;
    bool supported;
    try {
      supported = await _channel.invokeMethod<bool>('supported') ?? false;
    } on MissingPluginException {
      supported = false;
    }
    if (!ref.mounted || !supported) return;
    _channel.setMethodCallHandler(_handle);
    _frames.setMessageHandler(_draw);
    _set(supported: true);
    if (app.prefs.getBool('desktopPet') ?? false) await _serial(_show);
  }

  bool get supported => state.supported;
  int get size => state.size;

  /// Where the owner wants it, also while its window is still opening.
  bool get wanted => app.prefs.getBool('desktopPet') ?? false;

  Future<void> setOut(bool out) async {
    unawaited(app.prefs.setBool('desktopPet', out));
    await _serial(out ? _show : _hide);
  }

  void setSize(int size) {
    if (!sizes.contains(size) || size == state.size) return;
    unawaited(app.prefs.setInt('desktopPetSize', size));
    _set(size: size);
    if (state.out) _send('size', {'size': size / 100});
  }

  int get _savedSize {
    final saved = app.prefs.getInt('desktopPetSize');
    return sizes.contains(saved) ? saved! : 100;
  }

  void _set({bool? supported, bool? out, bool failed = false, int? size}) =>
      state = (supported: supported ?? state.supported, out: out ?? state.out, failed: failed, size: size ?? state.size);

  /// A quick on and off must end the way it was pressed last.
  Future<void> _serial(Future<void> Function() step) => _turn = _turn.then((_) => ref.mounted ? step() : null);

  Future<void> _show() async {
    if (state.out || !state.supported) return;
    PetArtist? artist;
    final size = state.size;
    try {
      artist = await _open();
      final frame = await artist.draw(CharacterMood.greeting, 0, _firstSide);
      if (frame == null) throw const FormatException();
      final shown = await _channel.invokeMethod<bool>('show', {
        'frame': frame.buffer.asUint8List(),
        'still': _still,
        'size': size / 100,
        'rounds': artist.rounds,
      });
      if (shown != true) throw const FormatException();
    } catch (error) {
      debugPrint('Desktop character unavailable: $error');
      artist?.dispose();
      if (ref.mounted) _set(failed: true);
      return;
    }
    if (!ref.mounted) {
      artist.dispose();
      unawaited(_channel.invokeMethod<void>('hide'));
      return;
    }
    _artist = artist;
    // The character in the app no longer greets.
    app.character.greeted = true;
    _set(out: true);
    // Chosen while the window was opening.
    if (state.size != size) _send('size', {'size': state.size / 100});
    _watch();
  }

  /// A character that cannot be read must not keep the assistant from coming out.
  Future<PetArtist> _open() async {
    final chosen = app.character.active.value;
    if (chosen != null) {
      try {
        return await openArtist(chosen.animation);
      } catch (_) {
        // The bundled one below.
      }
    }
    return openArtist(null);
  }

  void _watch() {
    final mood = _mood = MoodTracker(ref.container);
    mood.addListener(_tell);
    app.character.active.addListener(_changeLook);
    CharacterRuntime.powerSaving.addListener(_tell);
    WidgetsBinding.instance.addObserver(this);
    _replies = null;
    _subscriptions
      ..add(ref.container.listen<bool?>(settingsProvider.select((s) => s.characterMotion), (_, _) => _tell()))
      ..add(
        ref.container.listen<(RoomDirectory, List<ChatMessage>)>(
          chatProvider.select((s) => (s.directory, s.messages)),
          (_, next) => _hear(next.$1, next.$2),
          fireImmediately: true,
        ),
      );
    _tell();
  }

  void _unwatch() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _subscriptions.clear();
    app.character.active.removeListener(_changeLook);
    CharacterRuntime.powerSaving.removeListener(_tell);
    WidgetsBinding.instance.removeObserver(this);
    _mood?.dispose();
    _mood = null;
    _retire();
  }

  Future<void> _hide() async {
    if (!state.out) {
      if (state.failed) _set();
      return;
    }
    _unwatch();
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (error) {
      debugPrint('Desktop character did not close: $error');
    }
    if (ref.mounted) _set(out: false);
  }

  void _close() {
    if (_artist == null) return;
    _unwatch();
    _channel.setMethodCallHandler(null);
    _frames.setMessageHandler(null);
    unawaited(_channel.invokeMethod<void>('hide').catchError((Object _) {}));
  }

  bool get _still {
    final preference = ref.read(settingsProvider).characterMotion;
    return WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.reducesMotion ||
        preference == false ||
        preference == null && CharacterRuntime.powerSaving.value;
  }

  @override
  void didChangeAccessibilityFeatures() => _tell();

  void _send(String method, Object? arguments) =>
      unawaited(_channel.invokeMethod<void>(method, arguments).catchError((Object error) => debugPrint('Desktop character: $error')));

  void _tell() {
    final mood = _mood;
    if (mood != null) _send('mood', {'mood': mood.value.name, 'still': _still});
  }

  Future<void> _changeLook() async {
    final chosen = app.character.active.value;
    final PetArtist next;
    try {
      next = await _open();
    } catch (_) {
      return; // Keep the last valid character.
    }
    if (!ref.mounted || !state.out || !identical(chosen, app.character.active.value)) return next.dispose();
    _retire();
    _artist = next;
    _send('look', {'rounds': next.rounds});
  }

  /// A frame may still be on its way to the window.
  void _retire() {
    if (_artist case final artist?) _retired.add(artist);
    _artist = null;
    _dropRetired();
  }

  void _dropRetired() {
    if (_drawing > 0) return;
    for (final artist in _retired) {
      artist.dispose();
    }
    _retired.clear();
  }

  /// A room whose newest answer has a higher number than before has something new to read.
  void _hear(RoomDirectory directory, List<ChatMessage> messages) {
    final before = _replies;
    // Another hub counts from the start.
    if (directory.rooms.isEmpty) {
      _replies = null;
      return;
    }
    final now = <String, int>{};
    for (final room in directory.rooms) {
      // Hubs before read marks do not number answers.
      if (room.readOnly || room.id == 'alerts' || room.lastReply == 0) continue;
      final page = messages.where((m) => m.room == room.id && !m.mine);
      final last = before?[room.id];
      // The open room's page follows its entry in the directory: wait for the words.
      final newest = page.isEmpty ? room.lastReply : page.first.seq;
      now[room.id] = last == null ? room.lastReply : math.max(last, newest);
      if (last == null || newest <= last) continue;
      _replyRoom = room.id;
      _send('say', {
        'text': app.settings.preview && page.isNotEmpty
            ? petLine(page.first.preview)
            : app.settings.preview && room.id != 'chat'
            ? '${room.title}에 답이 왔어요'
            : '답이 왔어요',
      });
    }
    _replies = now;
  }

  /// Asked with the seconds since the last frame (8 bytes), its side in pixels, the left, top, width and
  /// height of the part that is wanted (4 each) and the name of the mood.
  Future<ByteData> _draw(ByteData? ask) async {
    final artist = _artist;
    if (artist == null || ask == null) return ByteData(0);
    _drawing++;
    try {
      int number(int i) => ask.getInt32(8 + 4 * i, Endian.little);
      final mood = CharacterMood.values.byName(utf8.decode(Uint8List.sublistView(ask, 28)));
      final part = (x: number(1), y: number(2), width: number(3), height: number(4));
      return await artist.draw(mood, ask.getFloat64(0, Endian.little), number(0), part: part) ?? ByteData(0);
    } finally {
      _drawing--;
      _dropRetired();
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'open':
        // The answer in the bubble may be in another room than the one left open.
        app.revealRoom?.call();
        app.chat.openRoom(call.arguments == true ? _replyRoom ?? 'chat' : 'chat', conversation: true);
      case 'home':
        ref.read(settingsSyncProvider).chosen('desktopPet', false);
        await setOut(false);
    }
    return null;
  }
}

extension on AccessibilityFeatures {
  bool get reducesMotion => disableAnimations || reduceMotion;
}

/// The first words of an answer without its markup, short enough for a bubble.
String petLine(String text, {int limit = 60}) {
  final out = StringBuffer();
  void read(List<md.Node>? nodes) {
    for (final node in nodes ?? const <md.Node>[]) {
      if (out.length > limit * 4) return;
      if (node is md.Text) {
        out.write(node.text);
      } else if (node is md.Element) {
        if (const {'pre', 'table', 'hr'}.contains(node.tag)) continue;
        if (node.tag == 'br') out.write(' ');
        read(node.children);
        if (const {'p', 'li', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote'}.contains(node.tag)) out.write(' ');
      }
    }
  }

  read(md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false).parse(text));
  final line = out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (line.isEmpty) return '답이 왔어요';
  final letters = line.characters;
  return letters.length <= limit ? line : '${letters.take(limit).toString().trimRight()}…';
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:modori/core/runtime.dart';
import 'package:modori/features/chat/domain/commands.dart';

/// The commands of the connected hub, shared by the list over the composer and
/// by the tags in the composer and the bubbles.
class CommandList extends ChangeNotifier {
  CommandList(this._prefs);
  final PreferencesStore _prefs;
  static const _recentKey = 'recentSkills', shownRecent = 5;

  CommandApi? _api;
  List<ChatCommand>? _all;
  Future<List<ChatCommand>>? _reading;
  DateTime? _asked;

  /// Null until it has been read once.
  List<ChatCommand>? get all => _all;

  /// Names such as `/frontend`, exactly as they are written in a message.
  Set<String> skills = const {};

  Future<List<ChatCommand>> load(CommandApi api) {
    if (_api != api) reset();
    _api = api;
    return _reading ??= _read(api).whenComplete(() {
      if (_api == api) _reading = null;
    });
  }

  Future<List<ChatCommand>> _read(CommandApi api) async {
    final result = await api.commands();
    if (_api != api) return result;
    _all = result;
    final names = {
      for (final c in result)
        if (c.skill) c.command,
    };
    if (!setEquals(names, skills)) {
      skills = names;
      notifyListeners();
    }
    return result;
  }

  /// Reads the list once when [text] may name a skill and nothing has needed the list yet.
  void expect(String text, Object api) {
    if (_all != null && _api == api || api is! CommandApi || !mayNameSkill(text)) return;
    final asked = _asked, now = DateTime.now();
    if (_api == api && asked != null && now.difference(asked) < const Duration(minutes: 1)) return;
    // The text stays readable without its tag.
    unawaited(load(api).then((_) {}, onError: (_) {}));
    _asked = now;
  }

  void reset() {
    _api = null;
    _all = null;
    _reading = null;
    _asked = null;
    skills = const {};
  }

  /// Names, latest first. Only on this device.
  List<String> get _recent {
    try {
      return List<String>.from(jsonDecode(_prefs.getString(_recentKey) ?? '[]'));
    } catch (_) {
      return [];
    }
  }

  List<ChatCommand> recent(Iterable<ChatCommand> from) {
    final byName = {
      for (final c in from)
        if (c.skill) c.command: c,
    };
    return _recent.map((name) => byName[name]).nonNulls.take(shownRecent).toList();
  }

  // Remembers more than it shows, so that a deleted skill leaves no gap.
  void used(ChatCommand command) {
    if (!command.skill) return;
    final names = [command.command, ..._recent.where((name) => name != command.command)];
    unawaited(_prefs.setString(_recentKey, jsonEncode(names.take(4 * shownRecent).toList())));
  }
}

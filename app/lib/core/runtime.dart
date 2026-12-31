import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show ExternalLibrary;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant.dart';
import 'generated/api.dart';
import 'generated/frb_generated.dart';
import 'network/attachments.dart';

/// Each application isolate owns one SQLite store. SharedPreferences is read
/// only for the transactional import from installations predating Modori.
late Store coreStore;

Future<void> initializeCore({String? testLibrary}) async {
  Assistant.installation = Assistant.fromHub('', jsonDecode(await rootBundle.loadString('assets/installation.json')), null);
  final library =
      testLibrary ?? (Platform.isMacOS ? '${File(Platform.resolvedExecutable).parent.parent.path}/Frameworks/libmodori_core.dylib' : null);
  // The iOS runner statically links our sole flutter_rust_bridge library.
  final external = library != null
      ? ExternalLibrary.open(library)
      : Platform.isIOS
      ? ExternalLibrary.process(iKnowHowToUseIt: true)
      : null;
  await RustLib.init(externalLibrary: external);
  if (testLibrary != null) {
    coreStore = await Store.open(path: ':memory:', legacy: '{}');
    return;
  }
  final dir = await getApplicationSupportDirectory();
  final file = File('${dir.path}/modori.sqlite3');
  KeptIcons.folder = Directory('${dir.path}/icons');
  final legacy = await SharedPreferences.getInstance();
  final values = {for (final key in legacy.getKeys()) key: legacy.get(key)};
  coreStore = await Store.open(path: file.path, legacy: jsonEncode(values));
}

/// Synchronous reads keep build() free of I/O. Serialize commits so an older
/// keystroke cannot replace a newer draft on the worker pool.
class PreferencesStore {
  PreferencesStore._(this._store, this._values);
  final Store _store;
  final Map<String, dynamic> _values;
  final _io = Zone.current;
  Future<void> _pending = Future.value();

  static Future<PreferencesStore> load([Store? store]) async {
    final db = store ?? coreStore;
    return PreferencesStore._(db, jsonDecode(await db.snapshot()));
  }

  Future<PreferencesStore> reload() async {
    await _pending;
    return load(_store);
  }

  String? getString(String key) => _values[key] as String?;
  int? getInt(String key) => _values[key] as int?;
  bool? getBool(String key) => _values[key] as bool?;
  Object? get(String key) => _values[key];
  bool containsKey(String key) => _values.containsKey(key);
  Future<void> setInt(String key, int value) => _set(key, value);
  Future<void> setBool(String key, bool value) => _set(key, value);
  Future<void> setString(String key, String value) => _set(key, value);
  Future<void> set(String key, Object value) => _set(key, value);
  Future<void> _set(String key, Object value) {
    _values[key] = value;
    return _io.run(() {
      final write = _pending.then((_) => _store.put(key: key, value: jsonEncode(value)));
      _pending = write.catchError((Object _) {});
      return write;
    });
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';

import '../domain/settings_api.dart';
import 'profile.dart' show accents;

/// Something the owner can choose, here or by asking the assistant. The hub knows
/// only what this list tells it, so a new setting is added here and nowhere else.
class AppSetting {
  const AppSetting(
    this.id,
    this.group,
    this.name,
    this.icon,
    this.options,
    this.read,
    this.write, {
    this.about,
    this.words = '',
    this.each = false,
    this.more = false,
  });

  /// Also the key it is saved under on this device.
  final String id;
  final String group, name;
  final IconData icon;

  /// Each value with its name. A switch has true and false.
  final Map<Object, String> options;
  final Object Function() read;

  /// Shows and saves a value, wherever it was chosen.
  final FutureOr<void> Function(Object value) write;

  /// Tells the assistant what the name leaves open.
  final String? about;

  /// More words that find it in the search.
  final String words;

  /// Belongs to one device, such as the size of its letters.
  final bool each;

  /// Seldom needed, so it stays folded in the settings.
  final bool more;
  bool get toggle => options.keys.first is bool;
}

const _switch = <Object, String>{true: '켬', false: '끔'};

/// What this device can be set to.
List<AppSetting> appSettings(AppState app) {
  final s = app.settings;
  final pet = app.pet;
  AppSetting kept(String id, String group, String name, IconData icon, {Map<Object, String> options = _switch, String? about, String words = '', bool more = false}) =>
      AppSetting(id, group, name, icon, options, () => s.value(id), (v) => s.keep(id, v), about: about, words: words, more: more);
  return [
    AppSetting(
      'themeMode',
      '모양',
      '화면 모드',
      Symbols.contrast,
      const {'system': '시스템', 'light': '라이트', 'dark': '다크'},
      () => s.themeMode.name,
      (v) => s.setThemeMode(ThemeMode.values.byName(v as String)),
      each: true,
      words: '라이트 다크',
    ),
    AppSetting(
      'accent',
      '모양',
      '강조색',
      Symbols.palette,
      {...accents, 0: '비서 색상'},
      () => s.accent,
      (v) => s.setAccent(v as int),
      each: true,
    ),
    AppSetting(
      'fontPercent',
      '모양',
      '글자 크기',
      Symbols.format_size,
      const {90: '90%', 100: '100%', 110: '110%', 120: '120%', 130: '130%'},
      () => s.fontPercent,
      (v) => s.setFont(v as int),
      each: true,
    ),
    // A Mac has nothing to vibrate with.
    if (!isMac) ...[
      kept('haptics', '진동', '진동', Symbols.vibration, about: '앱 안의 모든 진동. 알림이 올 때의 진동은 휴대폰 설정이 정해요.', words: '햅틱 떨림'),
      kept(
        'hapticStrength',
        '진동',
        '진동 세기',
        Symbols.graphic_eq,
        options: const {'weak': '약하게', 'normal': '보통', 'strong': '세게'},
        words: '햅틱',
      ),
      kept('hapticTap', '진동', '버튼을 누를 때', Symbols.touch_app, more: true),
      kept('hapticHold', '진동', '길게 누를 때', Symbols.pan_tool_alt, more: true),
      kept('hapticSend', '진동', '메시지를 주고받을 때', Symbols.send, about: '보낼 때와, 앱을 보고 있는데 새 메시지가 올 때', more: true),
      kept('hapticMenu', '진동', '메뉴를 밀어 열 때', Symbols.menu_open, more: true),
      kept('hapticSort', '진동', '순서를 바꿀 때', Symbols.swap_vert, more: true),
      kept('hapticTimer', '진동', '타이머가 끝날 때', Symbols.timer, more: true),
    ],
    kept(
      'motionSpeed',
      '움직임',
      '화면이 바뀌는 속도',
      Symbols.speed,
      options: const {'fast': '빠르게', 'normal': '보통', 'slow': '느리게', 'off': '움직임 없이'},
      about: '화면 전환, 메뉴, 창이 열리고 닫히는 움직임. 캐릭터는 따로 정해요.',
      words: '애니메이션 전환 모션',
    ),
    AppSetting(
      'characterMotion',
      '움직임',
      '캐릭터 애니메이션',
      Symbols.pets,
      _switch,
      () => s.characterMotion ?? !CharacterRuntime.powerSaving.value,
      (v) => s.setCharacterMotion(v as bool),
    ),
    AppSetting('sendMotion', '움직임', '보내기 애니메이션', Symbols.animation, _switch, () => s.sendMotion, (v) => s.setMotion(v as bool)),
    if (pet.supported) ...[
      AppSetting(
        'desktopPet',
        '대화',
        '바탕화면에 $_product 꺼내기',
        Symbols.desktop_mac,
        _switch,
        () => pet.wanted,
        (v) => pet.setOut(v as bool),
        each: true,
        words: '모도리 데스크톱 펫 캐릭터',
      ),
      AppSetting(
        'desktopPetSize',
        '대화',
        '바탕화면 $_product 크기',
        Symbols.aspect_ratio,
        {for (final v in PetController.sizes) v: '$v%'},
        () => pet.size,
        (v) => pet.setSize(v as int),
        each: true,
      ),
    ],
    if (isMac)
      AppSetting('enterSends', '대화', 'Enter 동작', Symbols.keyboard_return, const {true: '전송', false: '줄바꿈'}, () => s.enterSends, (v) => s.setEnter(v as bool)),
    AppSetting('preview', '알림', '알림 미리보기', Symbols.visibility, _switch, () => s.preview, (v) => s.setPreview(v as bool), about: '새 알림에 메시지 내용을 표시해요.', words: '내용'),
  ];
}

String get _product => productName(PlatformDispatcher.instance.locale);

final settingsSyncProvider = Provider<SettingsSync>(SettingsSync.new);

/// Keeps this device and the hub the same. The app works from its own copy, so
/// everything can also be chosen while the hub cannot be reached.
class SettingsSync {
  SettingsSync(this._ref);
  final Ref _ref;
  late final AppState _app = _ref.read(appProvider);

  static const _kDevice = 'settingsDevice', _kName = 'settingsDeviceName', _kPending = 'settingsPending';

  /// The hub that last answered, and what it had then.
  Object? _hub;
  int? _seen;
  Future<void>? _running;
  bool _again = false;

  /// What was chosen here and the hub has not got yet.
  Map<String, dynamic> get _pending => jsonDecode(_app.prefs.getString(_kPending) ?? '{}');
  void _keepPending(Map<String, dynamic> pending) => unawaited(_app.prefs.setString(_kPending, jsonEncode(pending)));

  /// Chosen by hand on this device.
  Future<void> choose(AppSetting setting, Object value) async {
    final done = setting.write(value);
    chosen(setting.id, value);
    await done;
  }

  /// The same for what has been written already.
  void chosen(String id, Object value) {
    _keepPending({..._pending, id: value});
    if (_app.assistant.value.settings != null) unawaited(_send());
  }

  /// [revision] is what the hub has now, or null where it keeps no settings.
  Future<void> check(int? revision) async {
    if (revision == null) return;
    if (_running != null) {
      _again = true;
    } else if (identical(_hub, _app.repository) && _seen == revision && _pending.isEmpty) {
      return;
    }
    await _send();
  }

  Future<void> _send() => _running ??= _run().whenComplete(() => _running = null);

  Future<void> _run() async {
    do {
      _again = false;
      final api = _app.repository;
      if (api is! SettingsApi) return;
      final list = [
        for (final s in appSettings(_app))
          if (s.options.containsKey(s.read())) s,
      ];
      final sent = _pending;
      final SettingsAnswer answer;
      try {
        answer = await (api as SettingsApi).settings({
          'device': _device,
          'name': _name,
          'list': [
            for (final s in list)
              {
                'id': s.id,
                'name': s.name,
                'group': s.group,
                'about': ?s.about,
                'options': [
                  for (final o in s.options.entries) {'value': o.key, 'label': o.value},
                ],
                'value': s.read(),
                if (s.each) 'each': true,
                // Chosen on this device before the hub kept it.
                if (_app.prefs.containsKey(s.id)) 'own': true,
              },
          ],
          'set': {
            for (final s in list)
              if (s.options.containsKey(sent[s.id])) s.id: sent[s.id],
          },
        });
      } on Object {
        // Everything stays as it is here, and the next connection tries again.
        return;
      }
      if (!_ref.mounted || !identical(api, _app.repository)) return;
      final left = {
        for (final e in _pending.entries)
          if (sent[e.key] != e.value) e.key: e.value,
      };
      _keepPending(left);
      _hub = api;
      _seen = answer.revision;
      for (final s in list) {
        final value = answer.values[s.id];
        if (value == null || left.containsKey(s.id) || !s.options.containsKey(value) || value == s.read()) continue;
        try {
          await s.write(value);
        } on Object {
          // One that the system refuses must not keep the others away.
        }
        if (!_ref.mounted) return;
      }
      if (left.isNotEmpty) _again = true;
    } while (_again);
  }

  String get _device {
    final saved = _app.prefs.getString(_kDevice);
    if (saved != null) return saved;
    final random = Random.secure();
    final hex = [for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16)].join();
    final id = [for (final (a, b) in const [(0, 8), (8, 12), (12, 16), (16, 20), (20, 32)]) hex.substring(a, b)].join('-');
    unawaited(_app.prefs.setString(_kDevice, id));
    return id;
  }

  /// Kept, because a phone that folds is not a tablet when it is open.
  String get _name {
    final saved = _app.prefs.getString(_kName);
    if (saved != null) return saved;
    final view = PlatformDispatcher.instance.views.first;
    final tablet = view.physicalSize.shortestSide / view.devicePixelRatio >= 700;
    final name = switch (defaultTargetPlatform) {
      TargetPlatform.iOS => tablet ? 'iPad' : 'iPhone',
      TargetPlatform.android => tablet ? 'Android 태블릿' : 'Android 폰',
      TargetPlatform.macOS => 'Mac',
      _ => 'PC',
    };
    unawaited(_app.prefs.setString(_kName, name));
    return name;
  }
}

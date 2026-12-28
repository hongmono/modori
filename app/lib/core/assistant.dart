import 'package:flutter/material.dart';

import 'network/attachments.dart';

/// Absence of the capabilities endpoint denotes a pre-extension hub. An
/// explicit empty registry offers only the assistant's chat.
@immutable
class Assistant {
  const Assistant({
    required this.id,
    required this.name,
    required this.address,
    required this.tone,
    this.receiptIcon = 'paw',
    this.avatar,
    this.color,
    this.extensions,
    this.registry = const [],
    this.hiddenCommands = const {},
    this.hiddenSpaces = const {},
    this.channels = const {},
    this.spaces = const {},
    this.deletes = false,
    this.waiting,
    this.today,
    this.settings,
    this.voice = false,
    this.call = false,
    this.phone = false,
  });

  // Bundled settings are only used before discovery or by legacy hubs.
  static late final Assistant installation;

  final String id, name, tone, address, receiptIcon;
  final String? avatar;
  final Color? color;
  final Set<String>? extensions;
  final List<Map<String, dynamic>> registry;

  /// The hub can delete any channel and bring it back, and its order holds every channel.
  final bool deletes;

  /// Guesses about the owner that wait for a yes. Null where the hub keeps no knowledge.
  final int? waiting;

  /// Appointments and things to do for today, or late. Null where the hub keeps none.
  final int? today;

  /// Counts the changes of the settings the hub keeps. Null where it keeps none.
  final int? settings;

  /// The hub has a key for live speech recognition.
  final bool voice;

  /// The hub can start a voice call.
  final bool call;

  /// In a voice call the assistant may operate this Android phone.
  final bool phone;
  final Set<String> hiddenSpaces, hiddenCommands;
  bool hasSpace(String? id) => id != null && !hiddenSpaces.contains(id) && (supports('spaces') || spaces.contains(id));
  final Set<String> channels, spaces;
  bool get legacy => extensions == null;
  bool supports(String feature) => legacy || extensions!.contains(feature);
  bool get unified => registry.any((e) => e['surfaces'] is List);

  /// The extension that brought this channel. It names the icon and speaker.
  Map<String, dynamic>? extensionFor(String? id) {
    bool holds(Object? values) => values is List && values.any((v) => v == id || v is Map && v['id'] == id);
    for (final e in registry) {
      if (holds(e['surfaces']) || holds(e['channels']) || holds(e['spaces'])) return e;
    }
    return null;
  }

  String? screenTitle(String id) {
    for (final entry in registry) {
      if (entry['enabled'] == false) continue;
      for (final item in entry['surfaces'] as List? ?? const []) {
        if (item is Map && item['kind'] == 'screen' && item['id'] == id) return item['title'] ?? id;
      }
    }
    return null;
  }

  /// Off as soon as its extension is, even though the registry still lists it.
  bool get tasks =>
      registry.any((e) => e['enabled'] != false && (e['surfaces'] as List? ?? const []).any((s) => s is Map && s['kind'] == 'tasks')) ||
      supports('tasks') ||
      supports('t3') ||
      supports('sessions');

  Map? _surface(bool Function(Map) test) {
    for (final entry in registry) {
      for (final item in entry['surfaces'] as List? ?? const []) {
        if (item is Map && test(item)) return item;
      }
    }
    return null;
  }

  Map? get _tasks => _surface((s) => s['kind'] == 'tasks');
  String get tasksId => _tasks?['id'] ?? 'tasks';

  /// What the owner called it. Earlier hubs send a longer name that no row ever showed.
  String get tasksTitle => deletes ? (_tasks?['title'] ?? '작업') : '작업';

  bool get alerts => hasChannel('alerts');
  String get alertsTitle => _surface((s) => s['id'] == 'alerts')?['title'] ?? '알림';

  /// What can be turned on and off without being a channel. Settings lists these.
  List<({String id, String name, bool on})> get features => [
    for (final e in registry)
      if (!const {'spaces', 'approvals', 'watchers'}.contains(e['id']) &&
          e['enabled'] is bool &&
          [for (final key in e['surfaces'] is List ? const ['surfaces'] : const ['channels', 'spaces']) ...e[key] as List? ?? const []].isEmpty)
        (
          id: e['id'],
          name: switch (e['id']) {
            'usage' => 'AI 사용량',
            'library' => '자동으로 하는 일과 기억',
            _ => e['name']?.toString() ?? e['id'],
          },
          on: e['enabled'],
        ),
  ];

  bool get library => supports('library');
  bool get hasSpaces => supports('spaces') || spaces.isNotEmpty;
  bool hasChannel(String id) => legacy || id == 'chat' || channels.contains(id) || spaces.contains(id);
  String get subject {
    final code = name.runes.last;
    final consonant = code >= 0xac00 && code <= 0xd7a3 && (code - 0xac00) % 28 != 0;
    return '$name${consonant ? "이" : "가"}';
  }

  ImageProvider? get image {
    final value = avatar;
    if (value == null || value.isEmpty) return null;
    if (value.startsWith('assets/')) return AssetImage(value);
    return HubImage(value);
  }

  factory Assistant.fromHub(String base, Map<String, dynamic> profile, List<dynamic>? registry, {bool deletes = false, int? waiting, int? today, int? settings, bool voice = false, bool call = false, bool phone = false}) {
    Set<String> ids(Object? values) => {
      if (values is List)
        for (final item in values)
          if (item is String) item else if (item is Map && item['id'] is String) item['id'] as String,
    };
    final channels = <String>{}, spaces = <String>{}, extensions = <String>{};
    final hiddenSpaces = <String>{}, hiddenCommands = <String>{};
    for (final entry in registry ?? const []) {
      if (entry is! Map) continue;
      for (final surface in (entry['surfaces'] as List? ?? const [])) {
        if (surface is! Map || surface['id'] is! String) continue;
        final String id = surface['id'];
        if (entry['enabled'] == false) {
          hiddenSpaces.add(id);
          continue;
        }
        if (surface['kind'] == 'forum' || surface['kind'] == 'space') spaces.add(id);
        if (surface['kind'] != 'watchers' && surface['kind'] != 'tasks') channels.add(id);
      }
      if (entry['enabled'] == false) {
        hiddenSpaces.addAll(ids(entry['spaces']));
        hiddenSpaces.addAll(ids(entry['managedSpaces']));
        hiddenCommands.addAll(ids(entry['commands']));
        continue;
      }
      extensions.addAll(ids([entry]));
      extensions.addAll(ids(entry['features']));
      channels.addAll(ids(entry['channels']));
      spaces.addAll(ids(entry['spaces']));
      spaces.addAll(ids(entry['managedSpaces']));
    }
    final raw = profile['avatar'] as String?;
    final ref = raw == null || raw.isEmpty ? null : Uri.tryParse(raw);
    final avatar = base.isEmpty || ref == null ? null : Uri.parse(base).resolveUri(ref);
    final color = profile['color'] as String?;
    final name = (profile['name'] as String).trim();
    return Assistant(
      id: profile['assistantId'],
      name: name.isEmpty ? 'Assistant' : name,
      address: profile['address'] == '' ? '사용자님' : profile['address'],
      tone: profile['tone'],
      receiptIcon: profile['receiptIcon'] ?? 'paw',
      avatar: base.isEmpty && raw != null && raw.startsWith('assets/')
          ? raw
          : avatar != null &&
                avatar.hasAuthority &&
                avatar.scheme == 'https' &&
                avatar.userInfo.isEmpty &&
                avatar.origin == Uri.parse(base).origin &&
                avatar.path.startsWith('/v1/files/')
          ? avatar.toString()
          : base.isNotEmpty && raw == null && name == installation.name
          ? installation.avatar
          : null,
      color: color != null && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(color)
          ? Color(0xff000000 | int.parse(color.substring(1), radix: 16))
          : null,
      registry: [
        for (final e in registry ?? const [])
          if (e is Map<String, dynamic> && e['id'] is String) e,
      ],
      hiddenSpaces: hiddenSpaces,
      hiddenCommands: hiddenCommands,
      extensions: registry == null ? null : extensions,
      channels: channels,
      spaces: spaces,
      deletes: deletes,
      waiting: waiting,
      today: today,
      settings: settings,
      voice: voice,
      call: call,
      phone: phone,
    );
  }
}

class AssistantScope extends InheritedWidget {
  const AssistantScope({super.key, required this.assistant, required super.child});
  final Assistant assistant;
  @override
  bool updateShouldNotify(AssistantScope oldWidget) => oldWidget.assistant != assistant;
}

extension AssistantContext on BuildContext {
  Assistant get assistant => dependOnInheritedWidgetOfExactType<AssistantScope>()?.assistant ?? Assistant.installation;
}

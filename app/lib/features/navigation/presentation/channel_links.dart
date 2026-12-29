import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';

/// The extension id owns order, visibility and deletion. Only the surface id
/// addresses chats, unread counters, and the original documents.
typedef ChannelLink = ({String id, String owner, String kind, String title});

/// One row of the full list. Most channels have one link. [on] is null when this
/// hub cannot turn the channel off.
typedef ChannelEntry = ({String owner, List<ChannelLink> links, bool? on, bool deleted});

extension ChannelEntryName on ChannelEntry {
  String get title => links.map((link) => link.title).join(', ');
}

const _kinds = {'tasks', 'alerts', 'chat', 'screen', 'forum', 'space'};

/// Every channel the hub knows, in its order, with those that are off or deleted.
List<ChannelEntry> channelEntries(AppState app) {
  final profile = app.assistant.value;
  final channels = {for (final c in app.chat.channels) c.id: c};
  final spaces = {for (final s in app.boards.spaces) s.id: s};
  final entries = <ChannelEntry>[];
  // A screen with a button of its own is not a channel too.
  final buttons = {for (final b in profile.buttons) if (b.title != null) b.id};
  ChannelLink link(String owner, String id, String kind, String label) =>
      (id: id, owner: owner, kind: kind, title: spaces[id]?.title ?? channels[id]?.title ?? label);
  if (profile.unified) {
    for (final extension in profile.registry) {
      final String owner = extension['id'];
      final links = [
        for (final row in extension['surfaces'] as List? ?? const [])
          if (row case {'id': String id, 'kind': String kind} when id != 'chat' && _kinds.contains(kind) && !(kind == 'screen' && buttons.contains(id)))
            if (kind == 'tasks')
              (id: id, owner: owner, kind: kind, title: profile.tasksTitle)
            else if (id == 'alerts')
              (id: id, owner: owner, kind: id, title: profile.alertsTitle)
            else
              link(owner, id, kind, row['title'] ?? extension['name'] ?? id),
      ];
      if (links.isEmpty) continue;
      entries.add((owner: owner, links: links, on: extension['enabled'] != false, deleted: extension['deleted'] == true));
    }
  } else {
    // A hub predating mixed navigation keeps the relative position of each group.
    for (final s in spaces.values) {
      entries.add((owner: s.id, links: [link(s.id, s.id, s.forum ? 'forum' : 'space', s.title)], on: null, deleted: false));
    }
    for (final c in channels.values) {
      if (c.id == 'chat' || c.id == 'alerts' || spaces.containsKey(c.id)) continue;
      entries.add((owner: c.id, links: [link(c.id, c.id, c.isForum ? 'forum' : 'chat', c.title)], on: null, deleted: false));
    }
  }
  // Earlier hubs always drew these two first, and some do not list them at all.
  ChannelEntry? top(String kind, bool shown, String id, String title) {
    final at = entries.indexWhere((e) => e.links.any((l) => l.kind == kind));
    if (at >= 0) return profile.deletes ? null : entries.removeAt(at);
    return shown ? (owner: '', links: [(id: id, owner: '', kind: kind, title: title)], on: null, deleted: false) : null;
  }

  final tasks = top('tasks', profile.tasks, profile.tasksId, profile.tasksTitle);
  final alerts = top('alerts', profile.alerts, 'alerts', profile.alertsTitle);
  return [?tasks, ?alerts, ...entries];
}

/// The channels that are on, in sidebar order.
List<ChannelLink> channelLinks(AppState app) {
  final spaces = {for (final s in app.boards.spaces) s.id};
  return [
    for (final entry in channelEntries(app))
      if (entry.on != false && !entry.deleted)
        for (final link in entry.links)
          // A document that has not arrived yet has nothing to open.
          if (link.kind != 'space' || spaces.contains(link.id)) link,
  ];
}

/// A new hub has only the conversation. Its own alerts, which start turned off,
/// are not yet a reason for a channel list.
bool hasChannels(AppState app) => channelEntries(app).any((e) => e.on != false || e.links.first.kind != 'alerts');

/// Saves the order of the given extension ids. Those left out keep their places.
Future<String?> saveChannelOrder(AppState app, List<String> order) async {
  final owners = [for (final id in order) if (id.isNotEmpty) id];
  final api = app.repository;
  if (app.assistant.value.unified && api is OwnerManagement) {
    try {
      await (api as OwnerManagement).orderExtensions(owners);
      await app.refreshChannels();
      return null;
    } catch (_) {
      return '채널 순서를 저장하지 못했어요.';
    }
  }
  final kinds = {for (final e in channelEntries(app)) e.owner: e.links.first.kind};
  for (final space in [false, true]) {
    bool belongs(String id) => kinds.containsKey(id) && space == const {'space', 'forum'}.contains(kinds[id]);
    final list = owners.where(belongs).toList();
    if (list.join('/') == kinds.keys.where((id) => id.isNotEmpty && belongs(id)).join('/')) continue;
    final error = await app.chat.saveNavigation({'kind': space ? 'space' : 'chat', 'order': list});
    if (error != null) return error;
  }
  return null;
}

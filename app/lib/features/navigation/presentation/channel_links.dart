import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';

/// The extension id owns order and visibility. Only the surface id addresses
/// chats, unread counters, and the original documents.
/// Tasks and alerts have their own rows above the channels, so they are not listed here.
typedef ChannelLink = ({String id, String owner, String kind, String title});
List<ChannelLink> channelLinks(AppState app) {
  final profile = app.assistant.value;
  final channels = {for (final c in app.chat.channels) c.id: c};
  final spaces = {for (final s in app.boards.spaces) s.id: s};
  final links = <String, ChannelLink>{};
  void add(String owner, String id, String kind, String label) {
    if (id == 'chat' || id == 'alerts' || spaces[id]?.visible == false) return;
    if (kind == 'space' && !spaces.containsKey(id)) return;
    if (!const {'chat', 'screen', 'forum', 'space'}.contains(kind)) return;
    final title = spaces[id]?.title ?? channels[id]?.title ?? label;
    links[id] = (id: id, owner: owner, kind: kind, title: title);
  }

  if (profile.unified) {
    for (final extension in profile.registry) {
      if (extension['enabled'] == false) continue;
      for (final row in extension['surfaces'] as List? ?? const []) {
        if (row case {'id': String id, 'kind': String kind}) {
          add(extension['id'], id, kind, row['title'] ?? extension['name'] ?? id);
        }
      }
    }
  } else {
    // A hub predating mixed navigation keeps the relative position of each group.
    for (final s in spaces.values) {
      add(s.id, s.id, s.forum ? 'forum' : 'space', s.title);
    }
    for (final c in channels.values) {
      if (!spaces.containsKey(c.id)) add(c.id, c.id, c.isForum ? 'forum' : 'chat', c.title);
    }
  }
  final pinned = {for (final s in app.boards.pins) s.id};
  return [
    for (final top in [true, false])
      for (final link in links.values)
        if (pinned.contains(link.id) == top) link,
  ];
}

Future<String?> saveLinks(AppState app, List<String> order, List<ChannelLink> links) async {
  final byId = {for (final link in links) link.id: link};
  final api = app.repository;
  if (app.assistant.value.unified && api is OwnerManagement) {
    try {
      await (api as OwnerManagement).orderExtensions({for (final id in order) byId[id]!.owner}.toList());
      await app.refreshChannels();
      return null;
    } catch (_) {
      return '채널 순서를 저장하지 못했어요.';
    }
  }
  for (final space in [false, true]) {
    bool belongs(String id) => space == const {'space', 'forum'}.contains(byId[id]?.kind);
    final list = order.where(belongs).toList();
    if (list.join('/') == byId.keys.where(belongs).join('/')) continue;
    final error = await app.chat.saveNavigation({'kind': space ? 'space' : 'chat', 'order': list});
    if (error != null) return error;
  }
  return null;
}

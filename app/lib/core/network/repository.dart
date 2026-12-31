import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/generated/api.dart' show Feed, Upload;
import 'package:modori/core/domain/models.dart';
import 'package:modori/features/call/data/call_remote.dart';
import 'package:modori/features/chat/data/chat_remote.dart';
import 'package:modori/features/chat/data/voice_remote.dart';
import 'package:modori/features/chat/data/widget_feed.dart';
import 'package:modori/features/knowledge/data/knowledge_remote.dart';
import 'package:modori/features/plans/data/plans_remote.dart';
import 'package:modori/features/settings/data/settings_remote.dart';
import 'package:modori/features/settings/domain/settings_api.dart';
import 'package:modori/features/spaces/data/spaces_remote.dart';
import 'package:modori/features/tasks/data/tasks_remote.dart';
import 'package:modori/features/tasks/domain/tasks_api.dart';
import 'package:modori/features/today/data/today_remote.dart';

import 'hub_client.dart';

export 'package:modori/features/knowledge/domain/knowledge.dart';
export 'package:modori/features/plans/domain/plans.dart';
export 'package:modori/features/settings/domain/settings_api.dart';
export 'package:modori/features/tasks/domain/tasks_api.dart';
export 'package:modori/features/today/domain/today.dart';

export 'hub_client.dart' show HubUnreachable;

enum ScreenChange { spaces, chat, tasks, requests, sessions }

abstract interface class ScreenEvents {
  Stream<ScreenChange> screenChanges();
}

/// Replies while they are written: `room`, the whole `text` so far or none at the
/// end, and the `message` that takes its place. Without a room all of them are over.
/// They come while [ScreenEvents.screenChanges] is listened to.
abstract interface class WritingEvents {
  Stream<Map<String, dynamic>> get writing;
}

abstract class HubRepository implements TasksApi, UpdatesApi {
  Future<Dashboard> dashboard();
  Future<List<AssistantRequest>> requests();
  Future<bool> health();

  /// Puts the owner's words in the assistant's queue and returns the request as the list will show it.
  Future<AssistantRequest> sendRequest(String text);
}

abstract interface class ServerUpdates {
  Future<Map<String, dynamic>?> serverUpdate({String? version});
}

abstract interface class CharacterApi {
  Future<Map<String, dynamic>?> character([Map<String, dynamic>? change]);
}

abstract interface class ProfileApi {
  Future<String> avatar(String name, String? path, Uint8List? bytes);
  Future<void> updateProfile(Map<String, dynamic> profile);
}

/// Sidebar names and pictures, shared by every device on the hub.
abstract interface class LooksApi {
  Future<Map<String, dynamic>> uploadIcon(String name, String? path, Uint8List? bytes);
  Future<void> saveLook(String id, Map<String, dynamic> change);

  /// The owner's own icons, newest first. Null on a hub that does not list them.
  Future<List<dynamic>?> icons();

  /// Refused when a channel that is not in [usedBy] shows it by now.
  Future<void> deleteIcon(String id, List<String> usedBy);
}

abstract interface class ScreensApi {
  Future<Map<String, dynamic>> screen(String id, {String? cursor});
  Future<void> screenAction(String id, String action, Map<String, dynamic> values);
}

abstract interface class OwnerManagement {
  Future<Assistant> assistant();
  Future<void> setExtension(String id, bool enabled);
  Future<void> orderExtensions(List<String> order);

  /// Off the list with its messages kept, or back on it.
  Future<void> deleteExtension(String id, bool deleted);
}

class HttpHubRepository
    with KnowledgeRemote, PlansRemote, TasksRemote, SettingsRemote, SpacesRemote, ChatRemote, VoiceRemote, CallRemote, WidgetsRemote, TodayRemote
    implements HubRepository, ScreenEvents, WritingEvents, OwnerManagement, ScreensApi, ProfileApi, LooksApi, CharacterApi, ServerUpdates {
  HttpHubRepository(this.baseUrl, {this.mac = false}) : client = HubClient(baseUrl, mac: mac);
  final String baseUrl;
  final bool mac;
  @override
  final HubClient client;
  void close() => client.close();
  @override
  Future<Map<String, dynamic>?> serverUpdate({String? version}) async => await client.decode(client.core.hubUpdate(version: version));
  @override
  Future<Map<String, dynamic>?> character([Map<String, dynamic>? change]) async =>
      await client.decode(client.core.character(body: change == null ? null : jsonEncode(change)));
  @override
  Future<String> avatar(String name, String? path, Uint8List? bytes) => client.call(
    client.core.uploadAvatar(
      file: Upload(name: name, path: path, bytes: bytes),
    ),
  );
  @override
  Future<Map<String, dynamic>> uploadIcon(String name, String? path, Uint8List? bytes) async => await client.decode(
    client.core.uploadIcon(
      file: Upload(name: name, path: path, bytes: bytes),
    ),
  );
  @override
  Future<void> saveLook(String id, Map<String, dynamic> change) => client.call(client.core.updateChannel(id: id, body: jsonEncode(change)));
  @override
  Future<List<dynamic>?> icons() async => (await client.decode(client.core.channelIcons()))?['icons'];
  @override
  Future<void> deleteIcon(String id, List<String> usedBy) => client.call(client.core.deleteIcon(id: id, usedBy: usedBy));
  @override
  Future<void> updateProfile(Map<String, dynamic> profile) => client.call(client.core.updateProfile(body: jsonEncode(profile)));

  @override
  Future<Map<String, dynamic>> screen(String id, {String? cursor}) async => await client.decode(client.core.screen(id: id, cursor: cursor));
  @override
  Future<void> screenAction(String id, String action, Map<String, dynamic> values) =>
      client.call(client.core.screenAction(id: id, action: action, values: jsonEncode(values)));
  @override
  Future<void> orderExtensions(List<String> order) => client.call(client.core.orderExtensions(order: order));
  @override
  Future<void> deleteExtension(String id, bool deleted) => client.call(client.core.deleteExtension(id: id, deleted: deleted));
  @override
  Future<void> setExtension(String id, bool enabled) => client.call(client.core.setExtension(id: id, enabled: enabled));
  @override
  Future<Assistant> assistant() async {
    final caps = await client.fetch(Resource.capabilities);
    final profile = caps?['profile'] ?? await client.fetch(Resource.profile);
    if (profile == null) return Assistant.installation;
    return Assistant.fromHub(
      baseUrl,
      profile,
      caps?['extensions'],
      deletes: caps?['channelDelete'] == true,
      buttons: caps?['buttons'],
      waiting: caps?['knowledge']?['waiting'],
      today: caps?['commitments']?['today'],
      settings: caps?['settings']?['revision'],
      voice: caps?['voice'] == true,
      call: caps?['call'] == true,
      phone: caps?['phone'] == true,
    );
  }

  final _writing = StreamController<Map<String, dynamic>>.broadcast(sync: true);
  @override
  Stream<Map<String, dynamic>> get writing => _writing.stream;

  @override
  Stream<ScreenChange> screenChanges() => Stream.multi((output) {
    Feed? feed;
    var closed = false;
    output.onCancel = () {
      closed = true;
      feed?.stop();
    };
    Future<void> listen() async {
      try {
        final source = feed = await client.core.subscribe(alerts: false);
        if (closed) return;
        while (!closed) {
          final event = await source.nextEvent();
          if (event == null) break;
          if (closed) break;
          if (event.startsWith('writing ')) {
            _writing.add(jsonDecode(event.substring(8)));
          } else {
            output.add(ScreenChange.values.byName(event));
          }
        }
      } catch (error, stack) {
        if (!closed) output.addError(error, stack);
      } finally {
        feed?.stop();
        if (!closed) output.close();
      }
    }

    unawaited(listen());
  });

  @override
  Future<Dashboard> dashboard() async => Dashboard.fromJson(await client.fetch(Resource.dashboard));
  @override
  Future<List<AssistantRequest>> requests() async => [
    for (final row in await client.fetch(Resource.requests)) AssistantRequest.fromJson(row),
  ];
  @override
  Future<bool> health() async => await client.fetch(Resource.health);
  @override
  Future<AssistantRequest> sendRequest(String text) async =>
      AssistantRequest.fromJson(await client.decode(client.core.sendRequest(text: text)));
}

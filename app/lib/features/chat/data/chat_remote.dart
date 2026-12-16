import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/domain/conversations.dart';

mixin ChatRemote implements Conversations, OwnerReads, CommandApi, RecentRooms {
  HubClient get client;

  @override
  Future<List<ChatCommand>> commands() async {
    final data = await client.fetch(Resource.commands);
    if (data == null || data.isEmpty) return const [];
    return (data['commands'] as List).whereType<Json>().map(ChatCommand.parse).nonNulls.toList();
  }

  @override
  Future<EngineStatus> engine() async {
    final data = await client.fetch(Resource.engine);
    return EngineStatus(provider: data['provider'], model: data['model'], thinking: data['thinking'], actualModel: data['actualModel']);
  }

  @override
  Future<void> markRead(String room, int seq) => client.call(client.core.markRead(room: room, seq: seq));

  @override
  Future<RoomDirectory> directory() async => RoomDirectory.fromJson(await client.fetch(Resource.directory));

  MessagePage _page(Json result) => (messages: [for (final m in result['messages']) ChatMessage.fromJson(m)], more: result['more'] as int?);

  @override
  MessagePage? cachedMessages(String room, String version) {
    final raw = client.core.cachedMessages(room: room, version: version);
    return raw == null ? null : _page(jsonDecode(raw));
  }

  @override
  Future<MessagePage> latestMessages(String room, String version) async =>
      _page(await client.decode(client.core.messages(room: room, version: version)));
  @override
  Future<MessagePage> messages(String room, {int? before}) async =>
      _page(await client.decode(client.core.messages(room: room, before: before)));

  @override
  Future<void> action(String room, String command, Json data, {List<PlatformFile> files = const []}) async {
    final uploads = <Upload>[];
    var total = 0;
    for (final file in files) {
      final size = await file.length();
      if (size == null) throw const HubUnreachable('파일 크기를 읽을 수 없어요.');
      total += size;
      if (total > 110 * 1024 * 1024) throw const HubUnreachable('첨부는 한 번에 110 MB까지 가능해요.');
      uploads.add(Upload(name: file.name, path: file.path, bytes: file.path == null ? await file.readAsBytes() : null));
    }
    await client.call(client.core.action(room: room, command: command, body: jsonEncode(data), files: uploads));
  }
}

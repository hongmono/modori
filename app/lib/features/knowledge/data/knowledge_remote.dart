import 'dart:convert';

import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/conversations.dart' show Json;
import 'package:modori/features/knowledge/domain/knowledge.dart';

mixin KnowledgeRemote implements KnowledgeApi {
  HubClient get client;

  @override
  Future<Knowledge> knowledge({String query = ''}) async =>
      Knowledge(await client.decode(client.core.knowledge(params: {if (query.isNotEmpty) 'q': query})));

  @override
  Future<({List<Known> items, int? more})> memoriesOf(String kind, {int skip = 0}) async {
    final v = await client.decode(client.core.knowledge(params: {'kind': kind, 'skip': '$skip'}));
    return (items: [for (final m in v['memories']) Known(m)], more: v['more'] as int?);
  }

  @override
  Future<void> changeKnowledge(Json change) => client.call(client.core.knowledge(change: jsonEncode(change), params: const {}));
}

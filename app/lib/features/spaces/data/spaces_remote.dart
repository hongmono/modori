import 'dart:convert';

import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

mixin SpacesRemote implements SpaceApi, HtmlApi, NavigationApi, PagedSpaces {
  HubClient get client;

  @override
  Future<String> html(String id, int version) => client.call(client.core.html(id: id, version: version));

  @override
  Future<List<Space>> spaces() async => [for (final item in await client.fetch(Resource.spaces)) Space.fromJson(item)];

  @override
  Future<Space> space(String id) => spacePage(id);

  @override
  Future<Space> spacePage(String id, {String query = '', String? tag, int offset = 0, String? focus}) =>
      _space(id, params: {'paged': '1', if (query.isNotEmpty) 'q': query, 'tag': ?tag, 'focus': ?focus, 'offset': '$offset'});

  @override
  Future<void> saveNavigation(Json change) => client.call(client.core.saveNavigation(body: jsonEncode(change)));

  Future<Space> _space(String id, {Map<String, String> params = const {}, String? command, Json? data}) async => Space.fromJson(
    await client.decode(client.core.space(id: id, command: command, body: data == null ? null : jsonEncode(data), params: params)),
  );

  @override
  Future<void> archiveSpace(String id, int revision) async {
    await client.call(
      client.core.space(id: id, command: 'archive', body: jsonEncode({'revision': revision}), params: const {'paged': '1'}),
    );
  }

  @override
  Future<Space> updateSpace(String id, String command, Json data) =>
      _space(id, command: command, data: data, params: const {'paged': '1'});
}

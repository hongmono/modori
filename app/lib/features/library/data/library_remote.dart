import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/library/domain/library_api.dart';

mixin LibraryRemote implements LibraryApi {
  HubClient get client;

  @override
  Future<List<Json>> schedules() async => List<Json>.from(await client.fetch(Resource.schedules));

  @override
  Future<List<Json>> memories(String query) async =>
      List<Json>.from(await client.decode(client.core.library_(query: query, document: false)));

  @override
  Future<String> memory(String file) async => await client.decode(client.core.library_(query: file, document: true));
}

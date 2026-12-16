import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/tasks/domain/tasks.dart';
import 'package:modori/features/tasks/domain/tasks_api.dart';

mixin TasksRemote implements SessionApi, TasksApi {
  HubClient get client;

  @override
  Future<SessionSnapshot> sessions() async {
    final json = await client.fetch(Resource.sessions);
    return (
      rows: [for (final item in json['sessions']) WorkSession.fromJson(item)],
      disconnected: Set<String>.from(json['disconnected'] ?? const []),
      archivedIds: Set<String>.from(json['archivedIds'] ?? const []),
    );
  }

  @override
  Future<List<Task>> tasks() async => [for (final t in await client.fetch(Resource.tasks)) Task.fromJson(t as Map<String, dynamic>)];

  @override
  Future<TaskDetail> task(String id) async => TaskDetail.fromJson(await client.decode(client.core.task(id: id)));
}

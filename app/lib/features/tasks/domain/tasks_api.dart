import 'tasks.dart';

typedef SessionSnapshot = ({List<WorkSession> rows, Set<String> disconnected, Set<String> archivedIds});

abstract interface class SessionApi {
  Future<SessionSnapshot> sessions();
}

abstract interface class TasksApi {
  Future<List<Task>> tasks();
  Future<TaskDetail> task(String id);
}

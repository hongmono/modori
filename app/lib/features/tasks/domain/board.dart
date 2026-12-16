import 'tasks.dart';

enum Lane {
  review('확인 필요'),
  running('진행 중'),
  pending('대기'),
  done('끝남');

  const Lane(this.label);
  final String label;
}

class BoardItem {
  const BoardItem(this.task, this.session) : assert(task != null || session != null);
  final Task? task;
  final WorkSession? session;

  String get id => session?.id ?? task!.id;
  String get title => session?.title ?? task!.title;
  DateTime? get updated => session?.updatedAt ?? task?.lastActivityAt;
  Uri? get link => session?.link ?? WorkSession.officialLink(task?.link, id);

  Lane get lane {
    final row = session;
    if (row != null) {
      if (row.state == SessionState.needsInput) return Lane.review;
      if (row.pending) return Lane.pending;
      return row.state == SessionState.done ? Lane.done : Lane.running;
    }
    if (task!.needsInput) return Lane.review;
    if (task!.state == TaskState.done) return Lane.done;
    if (task!.state == TaskState.later || updated == null) return Lane.pending;
    return Lane.running;
  }

  bool matches(String query) =>
      query.isEmpty ||
      [
        title,
        task?.title,
        session?.sessionTitle,
        session?.progress,
        session?.model,
        ...?session?.requests.map((r) => r.text),
      ].any((text) => text?.toLowerCase().contains(query) ?? false);

  String elapsed(DateTime now) {
    final start = session?.startedAt ?? updated;
    if (start == null) return '기록 없음';
    final end = lane == Lane.done && session != null ? updated! : now;
    final mins = end.difference(start).inMinutes;
    final value = switch (mins) {
      < 1 => '방금',
      < 60 => '$mins분',
      < 1440 => '${mins ~/ 60}시간 ${mins % 60}분',
      _ => '${mins ~/ 1440}일 ${(mins ~/ 60) % 24}시간',
    };
    return session == null && mins > 0 ? '$value 전' : value;
  }

  /// For work in progress. Only a session knows when it started; a plain task
  /// only has its last activity.
  String ongoing(DateTime now) {
    final value = elapsed(now);
    if (session == null || updated == null) return value;
    return value == '방금' ? '방금 시작' : '$value째';
  }
}

Map<Lane, List<BoardItem>> buildBoard({
  required Iterable<Task> tasks,
  required Iterable<WorkSession> sessions,
  required Set<String> archivedIds,
  required DateTime now,
  required String query,
  required bool today,
}) {
  final result = {for (final lane in Lane.values) lane: <BoardItem>[]};
  final byId = {for (final task in tasks) task.id: task};
  final items = <String, BoardItem>{};
  for (final session in sessions) {
    items[session.id] = BoardItem(byId.remove(session.id), session);
  }
  for (final task in byId.values) {
    items.putIfAbsent(task.id, () => BoardItem(task, null));
  }
  final cutoff = now.subtract(const Duration(hours: 24));
  final local = now.toLocal();
  final search = query.trim().toLowerCase();
  for (final item in items.values) {
    if (archivedIds.contains(item.id) || !item.matches(search)) continue;
    final lane = item.lane;
    final at = item.updated?.toLocal();
    if (lane == Lane.done && (at == null || at.isBefore(cutoff))) continue;
    if (today &&
        search.isEmpty &&
        lane != Lane.review &&
        item.session == null &&
        (at == null || at.year != local.year || at.month != local.month || at.day != local.day)) {
      continue;
    }
    result[lane]!.add(item);
  }
  return result;
}

import 'package:modori/core/ui/format.dart';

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
  Uri? get link => session?.link ?? WorkSession.openable(task?.link);

  Lane get lane {
    final row = session;
    if (row != null) {
      if (row.state == SessionState.needsInput || row.state == SessionState.stopped) return Lane.review;
      if (row.pending || row.state == SessionState.waiting) return Lane.pending;
      if (row.state == SessionState.done) return Lane.done;
      // Nobody knows whether it still runs.
      return row.stale ? Lane.pending : Lane.running;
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
        session?.source,
        session?.assignee,
        session?.who,
        session?.waitingOn,
        ...?session?.requests.map((r) => r.text),
      ].any((text) => text?.toLowerCase().contains(query) ?? false);

  /// How long this turn took or takes. A session can take many turns, so its own
  /// start is never used. Without the turn only the last news is known.
  String elapsed(DateTime now) {
    final turn = session?.turnStartedAt;
    if (turn == null) {
      if (updated == null) return '기록 없음';
      final value = span(now.difference(updated!));
      return value == '방금' ? value : '$value 전';
    }
    return span((lane == Lane.done ? updated! : now).difference(turn));
  }

  /// For work in progress. Only a turn has a start; anything else has its last news.
  String ongoing(DateTime now) {
    final value = elapsed(now);
    if (session?.turnStartedAt == null) return value;
    return value == '방금' ? '방금 시작' : '$value째';
  }
}

String span(Duration time) => switch (time.inMinutes) {
  < 1 => '방금',
  final mins && < 60 => '$mins분',
  final mins && < 1440 => '${mins ~/ 60}시간 ${mins % 60}분',
  final mins => '${mins ~/ 1440}일 ${(mins ~/ 60) % 24}시간',
};

const _running = '일하는 중';

extension SessionWords on WorkSession {
  /// A helper the assistant runs in the background of the main conversation itself, by the
  /// id its hub gives such work. Sessions in other tools have other ids.
  bool get helper => id.startsWith('omo:');

  /// The step it is at, else the work as a whole.
  String get step => progress.trim().isEmpty ? title : progress.trim();

  /// Who has the work: the name the row gives, else its id as written.
  String? get who => switch ((assigneeName?.trim(), assignee?.trim())) {
    (final name?, _) when name.isNotEmpty => name,
    (_, null || '') => null,
    (_, final id?) => id,
  };

  /// What is worth saying beside the title. Nothing while it simply runs.
  String? get mark {
    if (state == SessionState.needsInput) return '답 필요';
    if (state == SessionState.stopped) return '멈춤';
    if (state == SessionState.done) return null;
    return stale ? '확인 못 함' : null;
  }

  /// What is going on, or null when nobody said.
  String? get doing {
    if (state == SessionState.waiting && waitingOn != null) return '$waitingOn 기다리는 중';
    final said = progress.trim().isNotEmpty ? progress.trim() : steps.firstOrNull?.trim() ?? '';
    if (said.isNotEmpty && said != title) return said;
    return switch (state) {
      SessionState.working when !stale && !pending => _running,
      SessionState.waiting => '기다리는 중',
      _ => null,
    };
  }

  /// Old news never looks like new news: what could not be checked says so.
  String ago(DateTime now) {
    if (stale) return '마지막 확인 ${relative(progressAt ?? updatedAt, now)}';
    final turn = turnStartedAt;
    final runs = doing == _running || helper && state == SessionState.working;
    if (!runs || turn == null) return relative(updatedAt, now);
    // Nobody said what it does, so only how long this turn runs is known. A helper's
    // steps change all the time: how long it runs says more, as in the capsule.
    final value = span(now.difference(turn));
    return value == '방금' ? '방금 시작' : '$value째';
  }

  /// Where, what and nothing else. The time stands beside it so that a long line never cuts it off.
  String get line => [
    mark,
    who,
    if (source != who) source,
    if (!stale || state == SessionState.needsInput) doing,
  ].nonNulls.join(' · ');
}

/// Work that was handed over and is still open, the answers the owner owes first.
/// With [unsure] the hub could not be asked, so nothing still claims to be running.
List<BoardItem> openHandoffs({
  required Iterable<WorkSession> sessions,
  required Set<String> archivedIds,
  required DateTime now,
  bool unsure = false,
}) {
  final lanes = buildBoard(
    tasks: const [],
    sessions: [
      for (final row in sessions)
        if (!row.own) unsure && row.state != SessionState.done ? row.copyWith(stale: true) : row,
    ],
    archivedIds: archivedIds,
    now: now,
    query: '',
    today: false,
  );
  final review = lanes[Lane.review]!;
  bool asks(BoardItem item) => item.session!.state == SessionState.needsInput;
  return [...review.where(asks), ...review.where((item) => !asks(item)), ...lanes[Lane.running]!, ...lanes[Lane.pending]!];
}

/// "맡긴 일 2개 · 답 필요 1"
String handoffSummary(List<BoardItem> items) {
  final marks = [for (final item in items) item.session!.mark];
  return [
    '맡긴 일 ${items.length}개',
    for (final mark in const ['답 필요', '멈춤', '확인 못 함'])
      if (marks.where((m) => m == mark).length case final count when count > 0) '$mark $count',
  ].join(' · ');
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
    // The dot beside the channel list drops work that stopped after the same day.
    final over = lane == Lane.done || item.session?.state == SessionState.stopped;
    if (over && (at == null || at.isBefore(cutoff))) continue;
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

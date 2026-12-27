import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/domain/tasks.dart';

part 'task_controller.freezed.dart';

enum TaskScope {
  today('오늘'),
  all('전체');

  const TaskScope(this.label);
  final String label;
}

@freezed
abstract class WorkState with _$WorkState {
  const WorkState._();
  const factory WorkState({
    @Default(TaskScope.all) TaskScope taskScope,
    String? selectedTaskId,
    @Default(false) bool showingSession,
    @Default({}) Set<String> archivedIds,
    @Default({}) Set<String> disconnected,
    String? taskQuery,
    List<Task>? tasks,
    @Default([]) List<WorkSession> sessions,
    @Default({}) Map<String, TaskDetail> details,
    String? taskError,
    @Default(false) bool sessionError,
    @Default(false) bool loadingTasks,
    @Default(false) bool loadingSessions,

    /// The hub has answered for handed-off work at least once since connecting.
    @Default(false) bool sessionsRead,

    /// The phone's sheet of handed-over work is open.
    @Default(false) bool handoffsOpen,

    /// The open detail was reached from the conversation, so going back leads there.
    @Default(false) bool fromChat,
  }) = _WorkState;
  List<BoardItem> handoffs(DateTime now) =>
      openHandoffs(sessions: sessions, archivedIds: archivedIds, now: now, unsure: sessionError);

  /// The assistant's own helpers that surely run now, the longest running first.
  /// What the hub could not check, or cannot be asked about, is not claimed.
  List<WorkSession> get helpers => sessionError
      ? const []
      : ([
          for (final row in sessions)
            if (row.helper && row.state == SessionState.working && !row.stale && !row.pending) row,
        ]..sort((a, b) => a.startedAt.compareTo(b.startedAt)));

  /// The same beside the conversation, with the plain tasks that are going on.
  List<BoardItem> besides(DateTime now) {
    final board = buildBoard(
      tasks: tasks ?? const [],
      sessions: sessions,
      archivedIds: archivedIds,
      now: now,
      query: '',
      today: false,
    );
    final plain = [for (final lane in const [Lane.review, Lane.running]) ...board[lane]!.where((item) => item.session == null)];
    final open = handoffs(now);
    bool review(BoardItem item) => item.lane == Lane.review;
    return [
      ...open.where(review),
      ...plain.where(review),
      ...open.where((item) => !review(item)),
      ...plain.where((item) => !review(item)),
    ];
  }

  /// The panel's three parts: what needs the owner, what runs or waits, and what
  /// ended today. The assistant's own work is said in the conversation instead.
  ({List<BoardItem> asks, List<BoardItem> running, List<BoardItem> done}) panel(DateTime now) {
    final open = besides(now);
    final ended = buildBoard(
      tasks: tasks ?? const [],
      sessions: [for (final row in sessions) if (!row.own) row],
      archivedIds: archivedIds,
      now: now,
      query: '',
      today: false,
    )[Lane.done]!;
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    ended.sort((a, b) => (b.updated ?? epoch).compareTo(a.updated ?? epoch));
    return (
      asks: [for (final item in open) if (item.lane == Lane.review) item],
      running: [for (final item in open) if (item.lane != Lane.review) item],
      done: ended,
    );
  }

  /// Nothing to show and a first answer still on its way. A list read once,
  /// even an empty one, stays on screen while it is read again.
  bool get waitingForWork =>
      sessions.isEmpty && (tasks?.isEmpty ?? true) && ((loadingTasks && tasks == null) || (loadingSessions && !sessionsRead));
}

/// What is written in a field of the tasks and has not reached the hub yet. It
/// outlives the page, so leaving or a failure loses nothing.
class TaskNote extends ChangeNotifier {
  String text = '';
  bool sending = false;

  void write(String value) {
    if (text == value) return;
    text = value;
    notifyListeners();
  }

  void _sending(bool value) {
    sending = value;
    notifyListeners();
  }
}

final taskProvider = NotifierProvider<TaskController, WorkState>(TaskController.new);

class TaskController extends Notifier<WorkState> {
  late final app = ref.read(appProvider);
  Future<void>? _taskLoad;
  bool _sessionPending = false, _panel = false;
  int _generation = 0;
  Timer? _recheck;
  @override
  WorkState build() {
    ref.onDispose(() => _recheck?.cancel());
    return const WorkState();
  }

  void reset() {
    _generation++;
    _recheck?.cancel();
    for (final note in _notes.values) {
      note.write('');
    }
    _taskLoad = null;
    _sessionPending = false;
    state = WorkState(taskScope: state.taskScope, taskQuery: state.taskQuery);
  }

  // One for each task, and one for a new task.
  final _notes = <String?, TaskNote>{};
  TaskNote note(String? task) => _notes[task] ??= TaskNote();

  /// Sends the note about [task], or the one that asks for a new task, to the
  /// main chat. Returns what to tell the owner. A failed note keeps its text.
  Future<String?> say(Task? task) async {
    final note = this.note(task?.id), text = note.text.trim();
    if (text.isEmpty || note.sending) return null;
    note._sending(true);
    try {
      await app.chat.sendText(taskMessage(task, text));
      note.write('');
      return '보냈어요. 답은 대화에서 볼 수 있어요.';
    } on HubUnreachable catch (e) {
      // The message is kept on this device and goes out by itself.
      if (e.message.startsWith('전송 대기 중')) {
        note.write('');
        return e.message;
      }
      return '보내지 못했어요. 쓴 글은 그대로 있어요. $e';
    } catch (e) {
      return '보내지 못했어요. 쓴 글은 그대로 있어요. $e';
    } finally {
      note._sending(false);
    }
  }

  Future<void> syncTasks() => _taskLoad ??= _readTasks(app.repository);
  Future<void> _readTasks(HubRepository api) async {
    state = state.copyWith(loadingTasks: true);
    try {
      final tasks = await api.tasks();
      if (ref.mounted && api == app.repository) state = state.copyWith(tasks: tasks, taskError: null);
    } catch (e) {
      if (ref.mounted && api == app.repository) state = state.copyWith(taskError: e.toString());
    } finally {
      if (ref.mounted && api == app.repository) {
        _taskLoad = null;
        state = state.copyWith(loadingTasks: false);
      }
    }
  }

  /// The conversation has a badge or a button for them, so they are read wherever the owner is.
  bool get showing => app.tab == AppTab.tasks || _panel || app.assistant.value.tasks;

  /// Rows on screen are read again with every delivery. The line alone only follows changes.
  bool get listed => app.tab == AppTab.tasks || _panel || state.handoffsOpen;

  /// The panel lists the work beside the conversation.
  void showPanel(bool open) {
    if (_panel == open) return;
    _panel = open;
    if (!open) return;
    if (app.assistant.value.tasks && state.tasks == null) unawaited(syncTasks());
    unawaited(syncSessions());
  }

  Future<void> syncSessions({bool quiet = false}) async {
    final api = app.repository;
    if (!app.active || !showing || api is! SessionApi) {
      _generation++;
      _sessionPending = false;
      if (state.loadingSessions) state = state.copyWith(loadingSessions: false);
      return;
    }
    if (!quiet) state = state.copyWith(loadingSessions: true);
    if (_sessionPending) return;
    _sessionPending = true;
    final token = ++_generation;
    try {
      final (:rows, :archivedIds, :disconnected) = await (api as SessionApi).sessions();
      if (!ref.mounted || token != _generation) return;
      final closed = archivedIds.contains(state.selectedTaskId) || (state.showingSession && !rows.any((r) => r.id == state.selectedTaskId));
      state = state.copyWith(
        sessions: rows,
        disconnected: disconnected,
        archivedIds: archivedIds,
        sessionError: false,
        loadingSessions: false,
        sessionsRead: true,
        showingSession: !closed && state.showingSession,
        selectedTaskId: closed ? null : state.selectedTaskId,
        fromChat: !closed && state.fromChat,
      );
    } catch (_) {
      if (!ref.mounted || token != _generation) return;
      state = state.copyWith(sessionError: true, loadingSessions: false, sessionsRead: true);
    }
    _sessionPending = false;
    // The conversation says that helpers run. A hub that is gone cannot tell when they end.
    _recheck?.cancel();
    if (state.sessions.any((row) => row.helper)) _recheck = Timer(const Duration(minutes: 1), () => unawaited(syncSessions(quiet: true)));
  }

  void setTaskScope(TaskScope scope) => state = state.copyWith(taskScope: scope);
  void setTaskQuery(String? query) => state = state.copyWith(taskQuery: query);
  Future<bool> requestArchive(String id) async {
    final api = app.repository;
    try {
      final request = await api.sendRequest('작업 보관 요청 · 작업 ID $id 를 보관해 주세요.');
      if (!ref.mounted || api != app.repository) return false;
      app.overview.addRequest(request);
      return true;
    } catch (_) {
      return false;
    }
  }

  List<Task> tasksIn(TaskState status) => [
    for (final task in state.tasks ?? const <Task>[])
      if (task.state == status) task,
  ];
  bool activeToday(Task task) {
    final at = task.lastActivityAt?.toLocal(), today = app.now().toLocal();
    return at != null && at.year == today.year && at.month == today.month && at.day == today.day;
  }

  void selectSession(String id) => state = state.copyWith(showingSession: true, selectedTaskId: id, fromChat: false);
  void selectTask(String? id) {
    state = state.copyWith(showingSession: false, selectedTaskId: id, fromChat: false);
    if (id != null) unawaited(loadTask(id));
  }

  void openHandoffList(bool open) {
    if (state.handoffsOpen == open) return;
    state = state.copyWith(handoffsOpen: open);
    if (open) unawaited(syncSessions(quiet: true));
  }

  /// From the panel or the sheet. The way back leads to the conversation again.
  void openHandoff(BoardItem item) {
    openItem(item);
    if (app.tab == AppTab.tasks) state = state.copyWith(fromChat: true);
  }

  void closeDetail() => state.fromChat ? app.selectTab(AppTab.chat) : selectTask(null);

  void openItem(BoardItem item) {
    app.selectTab(AppTab.tasks);
    if (item.session != null) {
      selectSession(item.id);
    } else {
      selectTask(item.id);
    }
  }

  void openTask(Task task) {
    app.selectTab(AppTab.tasks);
    if (!activeToday(task)) setTaskScope(TaskScope.all);
    selectTask(task.id);
  }

  Future<void> refreshSelection() async {
    final id = state.selectedTaskId;
    if (!state.showingSession && id != null) await loadTask(id, force: true);
  }

  Future<void> loadTask(String id, {bool force = false}) async {
    if (!force && state.details.containsKey(id)) return;
    final api = app.repository;
    try {
      final detail = await api.task(id);
      if (ref.mounted && app.repository == api) state = state.copyWith(details: {...state.details, id: detail});
    } catch (e) {
      if (ref.mounted && app.repository == api) state = state.copyWith(taskError: e.toString());
    }
  }
}

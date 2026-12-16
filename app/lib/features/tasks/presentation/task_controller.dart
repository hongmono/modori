import 'dart:async';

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
  }) = _WorkState;
  bool get waitingForWork => sessions.isEmpty && (tasks?.isEmpty ?? true) && (loadingTasks || loadingSessions);
}

final taskProvider = NotifierProvider<TaskController, WorkState>(TaskController.new);

class TaskController extends Notifier<WorkState> {
  late final app = ref.read(appProvider);
  Future<void>? _taskLoad;
  bool _sessionPending = false, _panel = false;
  int _generation = 0;
  @override
  WorkState build() => const WorkState();

  void reset() {
    _generation++;
    _taskLoad = null;
    _sessionPending = false;
    state = WorkState(taskScope: state.taskScope, taskQuery: state.taskQuery);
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

  /// Sessions are only read while something on screen lists them.
  bool get showing => app.tab == AppTab.tasks || _panel;

  /// The Mac panel lists current work beside the conversation.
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
        showingSession: !closed && state.showingSession,
        selectedTaskId: closed ? null : state.selectedTaskId,
      );
    } catch (_) {
      if (!ref.mounted || token != _generation) return;
      state = state.copyWith(sessionError: true, loadingSessions: false);
    }
    _sessionPending = false;
  }

  void setTaskScope(TaskScope scope) => state = state.copyWith(taskScope: scope);
  void setTaskQuery(String? query) => state = state.copyWith(taskQuery: query);
  Future<bool> requestArchive(String id) async {
    final api = app.repository;
    try {
      final request = await api.sendRequest('작업 보관 요청 · 작업 ID $id 를 T3에서 보관해 주세요.');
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

  void selectSession(String id) => state = state.copyWith(showingSession: true, selectedTaskId: id);
  void selectTask(String? id) {
    state = state.copyWith(showingSession: false, selectedTaskId: id);
    if (id != null) unawaited(loadTask(id));
  }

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

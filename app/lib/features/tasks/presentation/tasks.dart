import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/attachment_motion.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/presentation/archived_work.dart';
import 'package:modori/features/tasks/presentation/reply_field.dart';
import 'package:modori/features/tasks/presentation/session_row.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/tasks/presentation/task_look.dart';
import 'package:modori/features/tasks/presentation/task_skeleton.dart';

import 'kanban.dart';

typedef TaskSection = (String key, String title, List<Task> tasks);

class TaskWorkspace extends ConsumerStatefulWidget {
  const TaskWorkspace({super.key, required this.edge, required this.onMenu, required this.layout});
  final double edge;
  final VoidCallback? onMenu;
  final WindowLayout layout;
  @override
  ConsumerState<TaskWorkspace> createState() => _TaskWorkspaceState();
}

class _TaskWorkspaceState extends ConsumerState<TaskWorkspace> {
  AttachmentOrigin? origin;
  String? source;
  void open(BuildContext card, BoardItem item, {bool checks = false}) {
    origin = AttachmentOrigin(card);
    source = item.id;
    final app = readApp(context), work = app.work;
    if (!checks && app.chat.workThread(item.id) != null) {
      app.chat.openWork(item.id);
    } else if (!checks && item.session != null) {
      work.selectSession(item.id);
    } else {
      work.selectTask(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(taskProvider.select((w) => w.selectedTaskId));
    final split = widget.layout.splitDetail && id != null;
    final list = isMac
        ? LayoutBuilder(
            builder: (_, box) => TaskList(edge: 16, onMenu: null, onOpen: open, compact: box.maxWidth < 740),
          )
        : TaskList(edge: widget.edge, onMenu: widget.onMenu, onOpen: open, compact: split || widget.layout.phone);
    final detail = id == null
        ? null
        : TaskDetailView(key: ValueKey('task-detail-$id'), id: id, edge: widget.edge, onBack: () => readApp(context).work.closeDetail());
    if (split) {
      return Row(
        children: [
          SizedBox(width: 420, child: list),
          Expanded(child: FadeThroughSwitcher(child: detail!)),
        ],
      );
    }
    return PageTransitionSwitcher(
      duration: Motion.of(context, Motion.page),
      reverse: id == null,
      transitionBuilder: (child, primary, secondary) {
        if (child is TaskDetailView && origin != null && source == child.id) {
          return AttachmentMotion(
            key: ObjectKey(primary),
            origin: origin!,
            animation: primary,
            child: RepaintBoundary(
              child: Material(color: context.palette.background, child: child),
            ),
          );
        }
        return SharedAxisTransition(
          animation: primary,
          secondaryAnimation: secondary,
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: Colors.transparent,
          child: child,
        );
      },
      child: detail ?? KeyedSubtree(key: const ValueKey('task-list'), child: list),
    );
  }
}

/// A phone on its side with the keyboard up: the field needs the room of the heading.
bool _low(BoxConstraints room) => room.maxHeight < 260;

class TaskList extends ConsumerStatefulWidget {
  const TaskList({super.key, required this.edge, required this.onOpen, required this.compact, this.onMenu});
  final OpenCard onOpen;
  final bool compact;
  final double edge;
  final VoidCallback? onMenu;

  @override
  ConsumerState<TaskList> createState() => _TaskListState();
}

class _TaskListState extends ConsumerState<TaskList> {
  Timer? _minute;
  @override
  void initState() {
    super.initState();
    // Local elapsed time and the 24-hour cutoff never trigger a network request.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (readApp(context).active) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TaskList(:edge, :onMenu, :onOpen, :compact) = widget;
    ref.watch(taskProvider);

    final s = readApp(context);
    final p = context.palette;
    final q = s.workState.taskQuery?.trim().toLowerCase() ?? '';
    final work = s.workState;
    final now = s.now();
    final lanes = buildBoard(
      tasks: work.tasks ?? [],
      sessions: work.sessions,
      archivedIds: work.archivedIds,
      now: now,
      query: q,
      today: work.taskScope == TaskScope.today,
    );
    final quiet =
        work.taskError == null &&
        work.tasks != null &&
        !work.sessionError &&
        work.disconnected.isEmpty &&
        lanes.values.every((list) => list.isEmpty) &&
        archivedWork(ref).isEmpty;

    final Widget body;
    if (s.workState.waitingForWork) {
      body = Padding(
        key: const ValueKey('tasks-skeleton'),
        padding: EdgeInsets.fromLTRB(edge - 12, 4, edge - 12, 0),
        child: const TaskSkeleton(),
      );
    } else if (quiet) {
      body = q.isNotEmpty
          ? _Empty(title: '찾는 작업이 없어요', body: "'${s.workState.taskQuery!.trim()}'이 들어간 작업이 없어요.")
          : _Empty(title: '현재 활동 없음', body: work.taskScope == TaskScope.today ? '오늘은 새로운 항목이 없습니다' : '표시할 작업이 없습니다');
    } else {
      body = Column(
        children: [
          if (work.taskError case final message?) Notice(message, color: p.danger),
          if (!work.sessionError && work.disconnected.isNotEmpty)
            Notice(
              '${work.disconnected.join(' · ')} 연결 안 됨',
              color: p.danger,
            ),
          if (work.sessionError) Notice('맡긴 일을 새로 읽지 못했어요. 다시 연결하고 있어요.', color: p.danger),
          Expanded(
            child: Kanban(lanes: lanes, now: now, query: q, onOpen: onOpen, compact: compact),
          ),
        ],
      );
    }

    return LayoutBuilder(builder: (context, room) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onMenu != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: PageHeader(title: context.assistant.tasksTitle, onMenu: onMenu),
          )
        else if (!isMac)
          const SizedBox(height: 16),
        if (_low(room)) const SizedBox.shrink() else Padding(
          padding: EdgeInsets.fromLTRB(edge, 8, isMac ? 16 : 8, isMac ? 8 : 0),
          child: Row(
            children: [
              for (final v in TaskScope.values)
                _ScopeTab(scope: v, selected: s.workState.taskScope == v, onTap: () => s.work.setTaskScope(v)),
              const Spacer(),
              IconButton(
                key: const ValueKey('task-search'),
                onPressed: () => s.work.setTaskQuery(s.workState.taskQuery == null ? '' : null),
                tooltip: s.workState.taskQuery == null ? '검색' : '검색 닫기',
                icon: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.quick),
                  child: Icon(s.workState.taskQuery == null ? Symbols.search : Symbols.close, key: ValueKey(s.workState.taskQuery == null)),
                ),
              ),
            ],
          ),
        ),
        () {
          final duration = Motion.of(context, Motion.standard);
          final search = s.workState.taskQuery == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.fromLTRB(edge, 6, edge, 4),
                  child: _SearchField(state: s),
                );
          return duration == Duration.zero
              ? search
              : AnimatedSize(duration: duration, curve: Motion.move, alignment: Alignment.topCenter, child: search);
        }(),
        Expanded(
          child: FadeThroughSwitcher(
            child: RefreshIndicator(
              key: ValueKey(s.workState.taskScope),
              notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
              onRefresh: () async {
                await Future.wait([s.refresh(), s.work.syncSessions()]);
              },
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.standard),
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                child: s.workState.waitingForWork ? body : KeyedSubtree(key: const ValueKey('tasks-content'), child: body),
              ),
            ),
          ),
        ),
        if (context.assistant.tasksInput) Padding(
          padding: EdgeInsets.fromLTRB(edge, 4, edge, 12),
          child: NoticeAnchor(child: ReplyField(lines: _low(room) ? 1 : 5)),
        ),
      ],
    ));
  }
}

/// The list's sections for the current scope, in order. Empty ones are dropped by the list.
List<TaskSection> taskSections(AppState s) {
  // 오늘 keeps whatever still waits on the owner, however old; search always looks through everything.
  final everything = s.workState.taskScope == TaskScope.all || (s.workState.taskQuery?.trim().isNotEmpty ?? false);
  List<Task> pick(TaskState state) => [
    for (final t in s.work.tasksIn(state))
      if (everything || s.work.activeToday(t) || t.needsInput) t,
  ];
  final active = pick(TaskState.active);
  return [
    (
      'important',
      '확인 필요',
      [
        for (final x in active)
          if (x.needsInput) x,
      ],
    ),
    (
      'working',
      '진행 중',
      [
        for (final x in active)
          if (!x.needsInput) x,
      ],
    ),
    ('later', '대기', pick(TaskState.later)),
    ('done', '끝남', pick(TaskState.done)),
  ];
}

// Big text tabs: the chosen one is bold over a soft marker stroke, the other muted.
class _ScopeTab extends StatelessWidget {
  const _ScopeTab({required this.scope, required this.selected, required this.onTap});
  final TaskScope scope;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (isMac) return MacFilter(key: ValueKey('scope-${scope.name}'), label: scope.label, selected: selected, onTap: onTap);
    final p = context.palette;
    final d = Motion.of(context, Motion.standard);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('scope-${scope.name}'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 14, 6),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -4,
                right: -4,
                bottom: -1,
                height: 11,
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: d,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: p.selected, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              ),
              AnimatedDefaultTextStyle(
                duration: d,
                style: Theme.of(context).textTheme.headlineSmall!.copyWith(
                  fontSize: 26,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? p.text : p.textMuted,
                ),
                child: Text(scope.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Centred empty state: a bold line over a muted one.
class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.body});
  final String title, body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, c) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: c.maxHeight,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: t.titleMedium!.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      body,
                      textAlign: TextAlign.center,
                      style: t.bodyLarge!.copyWith(color: context.palette.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Task detail: back circle, the section name with "n / m", one big card, and a reply field.
class TaskDetailView extends ConsumerWidget {
  const TaskDetailView({super.key, required this.id, required this.edge, this.onBack});
  final String id;
  final double edge;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(taskProvider);

    final s = readApp(context);
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    if (s.workState.showingSession) {
      final session = s.workState.sessions.where((row) => row.id == id).firstOrNull;
      if (session != null) return SessionDetail(session, edge: edge, onBack: onBack);
    }
    final detail = s.workState.details[id];
    final summary = s.workState.tasks?.where((x) => x.id == id).firstOrNull ?? detail?.task;
    final now = s.now();
    final section = taskSections(s).where((x) => x.$3.any((task) => task.id == id)).firstOrNull;
    final at = section == null ? -1 : section.$3.indexWhere((task) => task.id == id);
    final link = summary?.link;
    final thread = WorkSession.openable(link);

    return LayoutBuilder(builder: (context, room) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: PageHeader(
            title: '',
            onBack: onBack,
            trailing: [
              if (thread != null)
                IconButton(tooltip: '열기', icon: const Icon(Symbols.open_in_new), onPressed: () => openThread(context, thread)),
              if (link != null)
                IconButton(
                  tooltip: '주소 복사',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: link));
                    showNotice(context, '주소를 복사했어요');
                  },
                  icon: const Icon(Symbols.link),
                ),
            ],
          ),
        ),
        if (_low(room)) const SizedBox.shrink() else Padding(
          padding: EdgeInsets.fromLTRB(edge + 4, 12, edge, 8),
          child: Row(
            children: [
              Text(
                section?.$2 ?? context.assistant.tasksTitle,
                style: t.headlineSmall!.copyWith(fontSize: isMac ? 17 : 26, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (section != null)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${at + 1}',
                        style: TextStyle(color: p.link),
                      ),
                      TextSpan(text: ' / ${section.$3.length}'),
                    ],
                  ),
                  style: t.headlineSmall!.copyWith(fontSize: isMac ? 14 : 22, fontWeight: FontWeight.w400, color: p.textMuted),
                ),
            ],
          ),
        ),
        Expanded(
          child: PhaseSwitcher(
            phase: summary == null ? LoadPhase.loading : LoadPhase.content,
            child: summary == null
              ? null
              : ScrollEdge(bottom: true, child: ListView(
                  key: PageStorageKey('task-detail-$id'),
                  padding: EdgeInsets.fromLTRB(edge, 4, edge, 16),
                  children: [
                    SoftCard(
                      radius: isMac ? 14 : 28,
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            summary.title,
                            style: t.headlineSmall!.copyWith(fontSize: isMac ? 18 : 23, height: 1.3, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          Text(_lead(context, summary), style: t.bodyLarge!.copyWith(fontSize: isMac ? 14 : 17, height: 1.45)),
                          const SizedBox(height: 6),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: TaskLook.of(summary).label,
                                  style: TextStyle(color: p.readable(TaskLook.of(summary).color(p))),
                                ),
                                TextSpan(text: ' · ${TaskLook.of(summary).detail(context, summary)}'),
                              ],
                            ),
                            style: t.bodyMedium!.copyWith(fontSize: 15, color: p.textMuted),
                          ),
                          PhaseSwitcher(
                            fill: false,
                            phase: detail == null ? LoadPhase.loading : LoadPhase.content,
                            child: detail == null ? null : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _CardSection('완료 검사'),
                                if (detail.checks.isEmpty)
                                  Text('이 작업의 브리프에는 완료 검사가 없어요.', style: t.bodyMedium!.copyWith(color: p.textMuted))
                                else
                                  _CheckTable(checks: detail.checks),
                                if (detail.runIn != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text('실행 위치 ${detail.runIn}', style: t.bodySmall),
                                  ),
                                _CardSection('실행 기록'),
                                if (detail.activity.isEmpty) Text('기록된 실행이 없어요.', style: t.bodyMedium!.copyWith(color: p.textMuted)),
                                for (final a in detail.activity)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: a.needsInput
                                                ? p.needsInput
                                                : a.outcome == 'completed' || a.outcome == null
                                                ? p.done
                                                : p.danger,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(child: Text(a.needsInput ? '입력 요청' : _outcome(a.outcome), style: t.bodyMedium)),
                                        Text('${kstStamp(a.at)} · ${relative(a.at, now)}', style: t.bodySmall),
                                      ],
                                    ),
                                  ),
                                if (thread != null)
                                  IconButton(
                                    tooltip: '열기',
                                    icon: const Icon(Symbols.open_in_new),
                                    onPressed: () => openThread(context, thread),
                                  ),
                                if (link != null) ...[
                                  _CardSection('주소'),
                                  SelectableText(link, style: t.bodySmall!.copyWith(color: p.link)),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                )),
          ),
        ),
        // A task that waits for an answer can always be answered.
        if (context.assistant.tasksInput || summary?.needsInput == true) Padding(
          padding: EdgeInsets.fromLTRB(edge, 4, edge, 12),
          child: NoticeAnchor(child: ReplyField(id: id, task: summary, lines: _low(room) ? 1 : 5)),
        ),
      ],
    ));
  }

  static String _lead(BuildContext context, Task t) => switch (TaskLook.of(t)) {
    TaskLook.needsInput => '이 작업이 ${context.assistant.address} 답을 기다리고 있어요.${WorkSession.openable(t.link) == null ? '' : ' 열어서 답해 주세요.'}',
    TaskLook.failing => '완료 검사 중 통과하지 못한 게 있어요. 아래 표에서 확인해 주세요.',
    TaskLook.working => '${context.assistant.subject} 이 작업을 하고 있어요.',
    TaskLook.later => '나중에 하기로 한 작업이에요.',
    TaskLook.done => '끝난 작업이에요. 완료 검사를 모두 통과했어요.',
  };

  static String _outcome(String? o) => switch (o) {
    'completed' || null => '실행 끝남',
    'failed' => '실행 실패',
    'interrupted' => '중단됨',
    _ => '실행 끝남 ($o)',
  };
}

class _CardSection extends StatelessWidget {
  const _CardSection(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w600)),
  );
}

class _CheckTable extends StatelessWidget {
  const _CheckTable({required this.checks});
  final List<DoneCheck> checks;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    (String, Color, IconData) look(CheckStatus s) => switch (s) {
      CheckStatus.pass => ('통과', p.done, Symbols.check_circle),
      CheckStatus.fail => ('실패', p.danger, Symbols.cancel),
      CheckStatus.unverified => ('수동', p.needsInput, Symbols.visibility),
      CheckStatus.notRun => ('안 돌림', p.textMuted, Symbols.radio_button_unchecked),
    };
    return Container(
      decoration: BoxDecoration(color: p.inputFill, borderRadius: BorderRadius.circular(20)),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (final (i, c) in checks.indexed) ...[
            if (i > 0) const InsetLine(indent: 32),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(look(c.status).$3, size: 20, color: look(c.status).$2),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.what, style: t.bodyMedium),
                        if (c.cmd != null)
                          Text(
                            c.cmd!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall!.copyWith(fontFamily: 'JetBrainsMono', fontFamilyFallback: const [fontFamily], fontSize: 12),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Chip2(look(c.status).$1, look(c.status).$2),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SearchField extends StatefulWidget {
  const _SearchField({required this.state});
  final AppState state;

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final _c = TextEditingController(text: widget.state.workState.taskQuery);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: FloatDecoration(color: p.circle, shape: const StadiumBorder(), shadows: p.cardShadow),
      child: Row(
        children: [
          Icon(Symbols.search, size: 20, color: p.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('task-search-field'),
              controller: _c,
              autofocus: true,
              onChanged: widget.state.work.setTaskQuery,
              textInputAction: TextInputAction.search,
              style: Theme.of(context).textTheme.bodyLarge,
              decoration: const InputDecoration.collapsed(hintText: '작업 이름으로 찾기'),
            ),
          ),
        ],
      ),
    );
  }
}

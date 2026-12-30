import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/domain/tasks.dart';
import 'package:modori/features/tasks/presentation/archived_work.dart';
import 'package:modori/features/tasks/presentation/session_row.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/tasks/presentation/task_look.dart';
import 'package:modori/features/today/presentation/today_view.dart';

/// The panel beside the conversation.
const tasksPanelWidth = 352.0;

/// The sheet that comes in from the right edge of a phone.
const tasksSheetWidth = 348.0;

/// How the conversation reaches its handed-over work: a button beside a panel
/// that has room, or a badge and a sheet where it has none.
@immutable
class TasksEntry {
  const TasksEntry({required this.docked, required this.open, required this.onTap});

  /// The work has a panel of its own beside the conversation.
  final bool docked;

  /// That panel is shown.
  final bool open;
  final VoidCallback onTap;
}

/// Where the work is: who has it, else the place it was handed to. The app
/// knows no tool, so these are the words the hub gave.
String? workPlace(BoardItem item) {
  final row = item.session;
  if (row == null) return null;
  return row.who ?? row.source;
}

/// One line under a title: place, who and when. What is worth saying comes first.
String workMeta(BoardItem item, DateTime now) {
  final row = item.session;
  if (row == null) return item.lane == Lane.review ? Lane.review.label : item.ongoing(now);
  final who = row.who;
  return [if (row.mark case final mark? when mark != '답 필요') mark, ?row.source, if (who != null && who != row.source) who, row.ago(now)].join(' · ');
}

/// Asks for an answer from the owner, as opposed to one that stopped.
bool asksOwner(BoardItem item) => item.session?.state == SessionState.needsInput || (item.session == null && item.task!.needsInput);

/// Reads the elapsed times again once a minute. Never a network request.
mixin MinuteTicker<T extends StatefulWidget> on State<T> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && readApp(context).active) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }
}

/// The work that was handed over, by state: what needs the owner, what runs, what ended.
/// With it what the assistant does now, what is ahead today and what was missed.
/// The same in the panel beside the conversation, under the Mac's face and in the phone's sheet.
class TasksPanel extends ConsumerStatefulWidget {
  const TasksPanel({super.key, this.onClose, this.onOpen, this.underFace = false});

  /// In the Mac's panel, right below the assistant's face.
  final bool underFace;

  /// Shows a close button in the header.
  final VoidCallback? onClose;

  /// Opens the work on its own page. By default the tasks screen with the way back to the conversation.
  final void Function(BoardItem item)? onOpen;

  @override
  ConsumerState<TasksPanel> createState() => _TasksPanelState();
}

class _TasksPanelState extends ConsumerState<TasksPanel> with MinuteTicker {
  String? _place, _expanded;
  bool _showDone = false, _showAll = false;

  /// Below the face there is less height, and the day has to stay in sight.
  static const _fewRunning = 3;

  void _open(BoardItem item) => (widget.onOpen ?? readApp(context).work.openHandoff)(item);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final work = ref.watch(taskProvider);
    final now = readApp(context).now();
    final all = work.panel(now);
    final places = <String>{
      for (final item in [...all.asks, ...all.running, ...all.done]) ?workPlace(item),
    }.toList();
    final place = places.contains(_place) ? _place : null;
    bool shown(BoardItem item) => place == null || workPlace(item) == place;
    final asks = all.asks.where(shown).toList();
    final running = all.running.where(shown).toList();
    final done = all.done.where(shown).toList();
    final waiting = work.waitingForWork;

    Widget section(Lane lane, String label, Color color, List<BoardItem> items, {bool folds = false}) {
      final open = !folds || _showDone;
      final cut = widget.underFace && lane == Lane.running && !_showAll && items.length > _fewRunning + 1;
      final head = Padding(
        padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: t.labelMedium!.copyWith(color: p.readable(color), fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            Text('${items.length}', style: t.labelMedium!.copyWith(color: p.textMuted)),
            const Spacer(),
            if (folds)
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: Motion.of(context, Motion.standard),
                curve: Motion.move,
                child: Icon(Symbols.keyboard_arrow_down, size: 18, color: p.textMuted),
              ),
          ],
        ),
      );
      return Column(
        key: ValueKey('tasks-section-${lane.name}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (folds)
            Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                key: const ValueKey('tasks-done-toggle'),
                borderRadius: BorderRadius.circular(9),
                onTap: () => setState(() => _showDone = !_showDone),
                child: head,
              ),
            )
          else
            Semantics(header: true, child: head),
          Unfold(
            child: open
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in cut ? items.take(_fewRunning) : items)
                        TaskPanelRow(
                          item,
                          key: ValueKey('tasks-row-${item.id}'),
                          now: now,
                          expanded: _expanded == item.id,
                          onTap: () => setState(() => _expanded = _expanded == item.id ? null : item.id),
                          onOpen: () => _open(item),
                        ),
                      if (cut)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 38),
                            child: TextButton(
                              key: const ValueKey('tasks-all'),
                              onPressed: () => setState(() => _showAll = true),
                              child: Text('${items.length - _fewRunning}개 더 보기'),
                            ),
                          ),
                        ),
                    ],
                  )
                : null,
          ),
        ],
      );
    }

    final empty = asks.isEmpty && running.isEmpty && done.isEmpty;
    return Column(
      key: const ValueKey('tasks-panel-body'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.underFace)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: AssistantNow(centered: true),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(18, isMac ? 12 : 14, widget.onClose == null ? 18 : 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('맡긴 일', style: t.titleMedium!.copyWith(fontWeight: FontWeight.w600)),
                ),
              ),
              if (widget.onClose case final close?)
                IconButton(key: const ValueKey('tasks-close'), tooltip: '닫기', onPressed: close, icon: const Icon(Symbols.close)),
            ],
          ),
        ),
        if (!widget.underFace) const Padding(padding: EdgeInsets.fromLTRB(18, 2, 18, 6), child: AssistantNow()),
        if (places.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              key: const ValueKey('tasks-places'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              children: [
                for (final (key, label) in [(null, '전체'), for (final name in places) (name, name)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _PlaceChip(label: label, selected: place == key, onTap: () => setState(() => _place = key)),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ScrollEdge(
            color: widget.underFace ? p.background : p.sidebar,
            child: ListView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
              children: [
                if (asks.isNotEmpty) section(Lane.review, Lane.review.label, p.needsInput, asks),
                if (running.isNotEmpty) section(Lane.running, Lane.running.label, p.progress, running),
                if (done.isNotEmpty) section(Lane.done, '완료', p.done, done, folds: true),
                if (empty && !waiting)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 18, 8, 0),
                    child: Text('지금은 없어요', style: t.bodyMedium!.copyWith(color: p.textMuted)),
                  ),
                ArchivedWork(onOpen: widget.onClose),
                const TodaySections(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PlaceChip extends StatelessWidget {
  const _PlaceChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: Material(
        color: selected ? p.ink : p.card,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium!.copyWith(color: selected ? p.onInk : p.text, fontWeight: FontWeight.w500),
            ),
          ),
        ),
      ),
    );
  }
}

/// The machine or the one who has the work. Only words that name a kind of
/// computer choose a computer; anyone else is drawn with their first letter.
class WorkIcon extends StatelessWidget {
  const WorkIcon(this.item, {super.key, this.size = 32});
  final BoardItem item;
  final double size;

  static IconData? _machine(String? place) {
    final name = place?.toLowerCase().replaceAll(' ', '') ?? '';
    if (name.isEmpty) return null;
    if (['mini', '미니', 'studio', '스튜디오', 'desktop', '데스크톱', 'imac'].any(name.contains)) return Symbols.desktop_mac;
    if (['book', '북', 'laptop', '노트북'].any(name.contains)) return Symbols.laptop_mac;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final row = item.session;
    final machine = _machine(row?.source);
    final who = row?.who ?? row?.source;
    final Widget mark = row == null
        ? Icon(Symbols.task_alt, size: size * .56, color: p.textMuted)
        : machine != null
        ? Icon(machine, size: size * .56, color: p.text)
        : who == null || who.isEmpty
        ? Icon(Symbols.smart_toy, size: size * .56, color: p.text)
        : Text(
            String.fromCharCodes(who.runes.take(1)).toUpperCase(),
            style: Theme.of(context).textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w600, height: 1),
          );
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: p.selected, borderRadius: BorderRadius.circular(size * .32)),
        child: mark,
      ),
    );
  }
}

/// One piece of work. Pressed, it opens into a card right where it is.
class TaskPanelRow extends StatelessWidget {
  const TaskPanelRow(this.item, {super.key, required this.now, required this.expanded, required this.onTap, required this.onOpen});
  final BoardItem item;
  final DateTime now;
  final bool expanded;
  final VoidCallback onTap, onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final asks = asksOwner(item);
    final head = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          WorkIcon(item),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: expanded ? 3 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyMedium!.copyWith(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  workMeta(item, now),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall!.copyWith(color: p.textMuted),
                ),
              ],
            ),
          ),
          if (asks)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                '답 필요',
                key: const ValueKey('tasks-asks'),
                style: t.labelSmall!.copyWith(color: p.readable(p.needsInput), fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
    final shape = BorderRadius.circular(SoftCard.cardRadius - 4);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.quick),
        decoration: BoxDecoration(color: expanded ? p.card : p.card.withValues(alpha: 0), borderRadius: shape, boxShadow: expanded ? p.cardShadow : null),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: shape,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: expanded,
                child: InkWell(onTap: onTap, child: head),
              ),
              Unfold(child: expanded ? _Details(item, onOpen: onOpen) : null),
            ],
          ),
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.item, {required this.onOpen});
  final BoardItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final row = item.session;
    final task = item.task;
    final summary = switch (row) {
      final row? => [
        row.doing,
        if (row.progress.trim() != row.doing) row.progress.trim(),
        row.requests.firstOrNull?.text.trim(),
      ].nonNulls.where((s) => s.isNotEmpty && s != item.title).firstOrNull,
      null => TaskLook.of(task!).detail(context, task),
    };
    final steps = [...?row?.steps.where((s) => s.trim().isNotEmpty).take(4)];
    final running = item.lane == Lane.running;
    final link = item.link;
    final where = workPlace(item);
    final thread = readApp(context).chat.workThread(item.id);
    return Container(
      key: ValueKey('tasks-details-${item.id}'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(50, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary != null)
            Text(
              summary,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: t.bodySmall!.copyWith(color: p.text, height: 1.45),
            ),
          if (steps.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('최근 단계', style: t.labelSmall!.copyWith(color: p.textMuted)),
            const SizedBox(height: 4),
            for (final (i, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 18,
                      child: i == 0 && running
                          ? Center(
                              child: Container(
                                key: const ValueKey('tasks-step-now'),
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(color: p.progress, shape: BoxShape.circle),
                              ),
                            )
                          : Icon(Symbols.check, key: const ValueKey('tasks-step-done'), size: 14, color: p.readable(p.done)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        step,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall!.copyWith(color: i == 0 ? p.text : p.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (asksOwner(item))
                FilledButton(
                  key: const ValueKey('tasks-answer'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 16)),
                  onPressed: link != null ? () => openThread(context, link) : onOpen,
                  child: const Text('답하기'),
                ),
              if (link != null)
                TextButton.icon(
                  key: const ValueKey('tasks-link'),
                  onPressed: () => openThread(context, link),
                  icon: const Icon(Symbols.open_in_new, size: 16),
                  label: Text(where == null ? '열기' : '$where에서 열기', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              TextButton(
                key: const ValueKey('tasks-more'),
                onPressed: onOpen,
                child: Text(thread == null ? '자세히' : '대화 열기'),
              ),
              if (thread?.archived == false && item.lane == Lane.done)
                TextButton(
                  key: const ValueKey('tasks-archive'),
                  onPressed: () async {
                    final notices = Notices.of(context);
                    if (await readApp(context).chat.archiveWork(item.id, true) case final error?) notices.show(error);
                  },
                  child: const Text('보관하기'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How many need the owner and how many run, read where the panel is closed.
(int asks, int running) taskCounts(WorkState work, DateTime now) {
  final all = work.panel(now);
  return (all.asks.length, all.running.length);
}

String taskCountsLabel(int asks, int running) => ['맡긴 일', if (asks > 0) '확인 필요 $asks', if (running > 0) '진행 중 $running'].join(' · ');

/// The colour for what needs the owner or, without that, for what runs.
Color? _tasksColor(BuildContext context, (int asks, int running) counts) => switch (counts) {
  (> 0, _) => context.palette.needsInput,
  (_, > 0) => context.palette.progress,
  _ => null,
};

/// Puts that dot on the button of the Mac's panel while the panel is closed.
class TasksMark extends ConsumerWidget {
  const TasksMark({super.key, required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!visible) return child;
    final counts = taskCounts(ref.watch(taskProvider), readApp(context).now());
    final color = _tasksColor(context, counts);
    if (color == null) return child;
    return Semantics(
      label: taskCountsLabel(counts.$1, counts.$2),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: -2,
            right: -3,
            child: Container(
              key: const ValueKey('panel-toggle-dot'),
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
        ],
      ),
    );
  }
}

/// The phone's way in: a glass capsule at the top right with what needs the owner and what runs.
class TasksBadge extends ConsumerWidget {
  const TasksBadge({super.key, required this.onTap, this.narrow = false});
  final VoidCallback onTap;

  /// Only a dot for the more urgent of the two, where the face beside it needs the room.
  final bool narrow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final (asks, running) = taskCounts(ref.watch(taskProvider), readApp(context).now());
    final dot = narrow ? _tasksColor(context, (asks, running)) : null;
    Widget count(int n, Color color) => Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            '$n',
            style: t.labelLarge!.copyWith(color: p.text, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: true,
      label: taskCountsLabel(asks, running),
      excludeSemantics: true,
      child: Tooltip(
        message: '맡긴 일',
        child: FloatSurface(
          key: const ValueKey('tasks-badge'),
          child: InkWell(
            onTap: onTap,
            child: Container(
              height: 44,
              constraints: const BoxConstraints(minWidth: 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Symbols.format_list_bulleted, size: 20),
                  if (dot != null)
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(left: 6),
                      decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                  if (!narrow && asks > 0) count(asks, p.needsInput),
                  if (!narrow && running > 0) count(running, p.progress),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The wide screen's way in: "맡긴 일" in the header, with a dot for what needs
/// the owner or, without that, for what runs. It opens and closes the panel.
/// The Mac leaves it out where the assistant's panel has a button of its own.
class TasksButton extends ConsumerWidget {
  const TasksButton({super.key, required this.open, required this.onTap});
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final (asks, running) = taskCounts(ref.watch(taskProvider), readApp(context).now());
    final dot = _tasksColor(context, (asks, running));
    final height = isMac ? 34.0 : 44.0;
    return Semantics(
      container: true,
      button: true,
      toggled: open,
      label: taskCountsLabel(asks, running),
      excludeSemantics: true,
      child: Tooltip(
        message: open ? '맡긴 일 숨기기' : '맡긴 일 보기',
        child: FloatSurface(
          key: const ValueKey('tasks-button'),
          color: open ? p.selected : null,
          child: InkWell(
            onTap: onTap,
            child: Container(
              height: height,
              padding: EdgeInsets.symmetric(horizontal: isMac ? 10 : 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Symbols.checklist, size: isMac ? 17 : 20),
                  const SizedBox(width: 6),
                  Text('맡긴 일', style: Theme.of(context).textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w500)),
                  if (dot != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      key: const ValueKey('tasks-button-dot'),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The panel's own surface: floating like the Mac sidebar, a tone darker than the page.
class TasksSurface extends StatelessWidget {
  const TasksSurface({super.key, required this.child, this.radius = 18});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    return DecoratedBox(
      decoration: FloatDecoration(shape: shape, shadows: p.floatShadow),
      child: Material(color: p.sidebar, shape: shape, clipBehavior: Clip.antiAlias, child: child),
    );
  }
}

/// Puts [TasksPanel] beside the conversation. It comes and goes with its button.
class TasksDock extends StatefulWidget {
  const TasksDock({super.key, required this.open, bool? listed, required this.child}) : listed = listed ?? open;
  final bool open;

  /// The work is listed beside the conversation, here or under the Mac's face.
  final bool listed;
  final Widget child;

  @override
  State<TasksDock> createState() => _TasksDockState();
}

class _TasksDockState extends State<TasksDock> {
  @override
  void initState() {
    super.initState();
    if (widget.listed) _watch();
  }

  @override
  void didUpdateWidget(TasksDock old) {
    super.didUpdateWidget(old);
    if (widget.listed != old.listed) _watch();
  }

  @override
  void dispose() {
    final app = _app;
    if (widget.listed && app != null) WidgetsBinding.instance.addPostFrameCallback((_) => app.work.showPanel(false));
    super.dispose();
  }

  AppState? _app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = readApp(context);
  }

  // The work is read with every delivery while it is listed here.
  void _watch() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) readApp(context).work.showPanel(widget.listed);
  });

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    final panel = ExcludeFocus(
      excluding: !widget.open,
      child: ExcludeSemantics(
        excluding: !widget.open,
        child: SafeArea(
          left: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(0, isMac ? 0 : gap, gap, gap),
            child: const TasksSurface(
              key: ValueKey('tasks-panel'),
              child: RepaintBoundary(child: TasksPanel()),
            ),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => TweenAnimationBuilder<double>(
        tween: Tween(end: widget.open ? 1 : 0),
        duration: Motion.of(context, Motion.standard),
        curve: Motion.move,
        child: widget.child,
        builder: (context, t, child) {
          const width = tasksPanelWidth + gap;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // A window made narrow puts the panel away over the conversation
              // instead of squeezing it while the panel goes.
              Positioned(
                key: const ValueKey('tasks-dock-body'),
                left: 0,
                top: 0,
                bottom: 0,
                width: math.max(box.maxWidth - width * t, math.min(box.maxWidth, 560)),
                child: child!,
              ),
              if (t > 0) Positioned(right: -width * (1 - t), top: 0, bottom: 0, width: width, child: panel),
            ],
          );
        },
      ),
    );
  }
}

/// The phone's sheet: it comes in from the right over the dimmed conversation, and a
/// press beside it, its close button, back or Escape put it away.
Future<void> openTasksSheet(BuildContext context) async {
  final app = readApp(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  app.work.openHandoffList(true);
  try {
    await navigator.push(_TasksSheetRoute(enter: Motion.of(context, Motion.standard), leave: Motion.of(context, Motion.quick)));
  } finally {
    app.work.openHandoffList(false);
  }
}

class _TasksSheetRoute extends PopupRoute<void> {
  _TasksSheetRoute({required this.enter, required this.leave});
  final Duration enter, leave;

  @override
  Color? get barrierColor => Colors.black38;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '닫기';

  @override
  Duration get transitionDuration => enter;

  @override
  Duration get reverseTransitionDuration => leave;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => const _TasksSheet();

  // Comes in slower than it goes, as every sheet does.
  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) => SlideTransition(
    position: Tween(begin: const Offset(1.05, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Motion.enter)),
    child: child,
  );
}

class _TasksSheet extends StatelessWidget {
  const _TasksSheet();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final width = math.min(tasksSheetWidth, size.width - 40);
    void close() => Navigator.of(context).maybePop();
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        // On the Mac it stays clear of the window's buttons.
        padding: EdgeInsets.fromLTRB(0, pad.top + 8 + MacWindow.topInset(MacWindow.fullScreen.value), pad.right + 8, pad.bottom + 8),
        child: SizedBox(
          width: width,
          child: GestureDetector(
            // A swipe back to the right puts it away.
            onHorizontalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) > 300) close();
            },
            child: TasksSurface(
              key: const ValueKey('tasks-sheet'),
              radius: 28,
              child: TasksPanel(
                onClose: close,
                onOpen: (item) {
                  final app = readApp(context);
                  Navigator.of(context).pop();
                  app.work.openHandoff(item);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A strip along the right edge of the conversation: dragged to the left, it opens the sheet.
class TasksEdgeSwipe extends StatefulWidget {
  const TasksEdgeSwipe({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  State<TasksEdgeSwipe> createState() => _TasksEdgeSwipeState();
}

class _TasksEdgeSwipeState extends State<TasksEdgeSwipe> {
  double _dx = 0;
  bool _fired = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const ValueKey('tasks-edge'),
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    onHorizontalDragStart: (_) {
      _dx = 0;
      _fired = false;
    },
    onHorizontalDragUpdate: (d) {
      _dx += d.delta.dx;
      if (!_fired && _dx < -36) {
        _fired = true;
        widget.onOpen();
      }
    },
    onHorizontalDragEnd: (d) {
      if (!_fired && (d.primaryVelocity ?? 0) < -400) widget.onOpen();
      _fired = true;
    },
  );
}

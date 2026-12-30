import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modori/core/ui/haptics.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/presentation/archived_work.dart';
import 'package:modori/features/tasks/domain/board.dart';

import 'session_row.dart';
import 'task_look.dart';
import 'work_row.dart';

typedef OpenCard = void Function(BuildContext, BoardItem, {bool checks});

class Kanban extends StatefulWidget {
  const Kanban({super.key, required this.lanes, required this.now, required this.query, required this.compact, required this.onOpen});
  final Map<Lane, List<BoardItem>> lanes;
  final DateTime now;
  final String query;
  final bool compact;
  final OpenCard onOpen;

  @override
  State<Kanban> createState() => _KanbanState();
}

class _KanbanState extends State<Kanban> {
  Lane get first => Lane.values.where((lane) => widget.lanes[lane]!.isNotEmpty).firstOrNull ?? Lane.review;
  static const _laneKey = ValueKey('selected-work-column');
  Lane initialLane() {
    final id = readApp(context).workState.selectedTaskId;
    final detail = Lane.values.where((lane) => widget.lanes[lane]!.any((item) => item.id == id)).firstOrNull;
    final previous = PageStorage.maybeOf(context)?.readState(context, identifier: _laneKey) as Lane?;
    return detail ?? (previous != null && widget.lanes[previous]!.isNotEmpty ? previous : first);
  }

  late Lane selected = initialLane();
  late PageController pages;
  @override
  void initState() {
    super.initState();
    pages = PageController(initialPage: selected.index, keepPage: false);
  }

  @override
  void didUpdateWidget(Kanban oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.compact && widget.compact) {
      selected = initialLane();
      pages.dispose();
      pages = PageController(initialPage: selected.index, keepPage: false);
    }
    if ((oldWidget.query != widget.query || oldWidget.lanes[selected]!.isNotEmpty) && widget.lanes[selected]!.isEmpty) {
      selected = first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pages.hasClients) pages.jumpToPage(selected.index);
      });
    }
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void select(Lane lane) {
    final duration = Motion.of(context, Motion.standard);
    if (duration == Duration.zero) {
      pages.jumpToPage(lane.index);
    } else {
      pages.animateToPage(lane.index, duration: duration, curve: Motion.move);
    }
  }

  Widget header(Lane lane) {
    final p = context.palette;
    final active = !widget.compact || selected == lane;
    final tone = switch (lane) {
      Lane.review => p.needsInput,
      Lane.running => p.progress,
      Lane.pending => p.textMuted,
      Lane.done => p.done,
    };
    final count = widget.lanes[lane]!.length;
    return Semantics(
      excludeSemantics: true,
      button: widget.compact,
      onTap: widget.compact ? () => select(lane) : null,
      label: '${lane.label} $count개',
      selected: widget.compact ? active : null,
      child: InkWell(
        key: ValueKey('lane-${lane.name}'),
        onTap: widget.compact ? () => select(lane) : null,
        borderRadius: BorderRadius.circular(isMac ? 8 : 12),
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.quick),
          height: isMac ? 34 : 42,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: active ? tone.withValues(alpha: .10) : Colors.transparent,
            borderRadius: BorderRadius.circular(isMac ? 8 : 12),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  lane.label,
                  style: Theme.of(context).textTheme.labelLarge!
                      .copyWith(fontWeight: FontWeight.w700, color: active ? p.text : p.textMuted),
                ),
                const SizedBox(width: 5),
                DecoratedBox(
                  decoration: BoxDecoration(color: tone.withValues(alpha: .16), borderRadius: BorderRadius.circular(10)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
                    child: Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelMedium!.copyWith(color: p.readable(tone), fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Room beside the cards for their shadow, which the lists would clip.
  double get bleed => widget.compact ? 8 : 4;

  Widget column(Lane lane) {
    final items = widget.lanes[lane]!;
    return ScrollEdge(bottom: !isMac, child: ListView.builder(
      key: PageStorageKey('cards-${lane.name}'),
      primary: false,
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: (items.isEmpty ? 1 : items.length) + (lane == Lane.done ? 1 : 0),
      itemBuilder: (context, i) {
        if (lane == Lane.done && i == (items.isEmpty ? 1 : items.length)) {
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: bleed),
            child: ArchivedWork(query: widget.query),
          );
        }
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(
              lane == Lane.done ? '최근 24시간 내 완료 없음' : '작업 없음',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.palette.textMuted),
            ),
          );
        }
        final item = items[i];
        return _Card(
          key: ValueKey('${item.session == null ? "task" : "session"}-${item.id}'),
          item: item,
          now: widget.now,
          onOpen: widget.onOpen,
          bleed: bleed,
        );
      },
    ));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: (isMac ? 13 : widget.compact ? 12 : 6) - bleed),
    child: Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? bleed : 0),
          child: Row(
            children: [
              for (final lane in Lane.values)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: widget.compact ? 2 : 2 + bleed),
                    child: header(lane),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: widget.compact
              ? PageView.builder(
                  key: const ValueKey('board-pages'),
                  controller: pages,
                  itemCount: Lane.values.length,
                  onPageChanged: (i) {
                    setState(() => selected = Lane.values[i]);
                    if (widget.query.isEmpty) PageStorage.maybeOf(context)?.writeState(context, selected, identifier: _laneKey);
                  },
                  itemBuilder: (_, i) => column(Lane.values[i]),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final lane in Lane.values) Expanded(child: column(lane))],
                ),
        ),
      ],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.item, required this.now, required this.onOpen, required this.bleed});
  final double bleed;
  final BoardItem item;
  final DateTime now;
  final OpenCard onOpen;

  Future<void> menu(BuildContext context, Offset point) async {
    final app = readApp(context);
    final api = app.repository;
    final link = item.link;
    final thread = app.chat.workThread(item.id);
    if (link == null && (item.session?.own == true || thread != null && !(thread.archived == false && item.lane == Lane.done))) return;
    final result = await macMenu(context, point, [
      if (link != null) ('open', '열기', Symbols.open_in_new),
      if (thread?.archived == false && item.lane == Lane.done)
        ('put-away', '보관하기', Symbols.archive)
      else if (thread == null && item.session?.own != true)
        ('archive', '${context.assistant.name}에게 보관 요청', Symbols.archive),
    ]);
    if (!context.mounted || api != app.repository) return;
    if (result == 'open' && link != null) return openThread(context, link);
    if (result == 'put-away') {
      final notices = Notices.of(context);
      final error = await app.chat.archiveWork(item.id, true);
      if (error != null) notices.show(error);
      return;
    }
    if (result == 'archive') {
      final notices = Notices.of(context);
      final assistant = context.assistant;
      final sent = await app.work.requestArchive(item.id);
      notices.show(sent ? '${assistant.name}에게 보관을 요청했어요.' : '보관 요청을 보내지 못했어요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final row = item.session;
    final chip = row == null ? '일반 작업' : row.model;
    final muted = t.bodySmall!.copyWith(color: p.textMuted);
    return Padding(
      padding: EdgeInsets.fromLTRB(3 + bleed, 0, 3 + bleed, 10),
      child: SoftCard(
        radius: isMac ? 12 : 16,
        child: GestureDetector(
          onSecondaryTapDown: (d) => menu(context, d.globalPosition),
          child: InkWell(
            onTap: () => onOpen(context, item),
            onLongPress: () {
              Haptics.play(Touch.hold, Impact.medium);
              final box = context.findRenderObject()! as RenderBox;
              menu(context, box.localToGlobal(box.size.center(Offset.zero)));
            },
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleSmall!.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  if (row != null)
                    WorkLine(row)
                  else
                    Text(
                      TaskLook.of(item.task!).detail(context, item.task!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySmall!.copyWith(color: p.textMuted),
                    ),
                  if (row?.sessionTitle case final lane?) Text(lane, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (chip != null) DecoratedBox(
                        decoration: BoxDecoration(color: p.selected, borderRadius: BorderRadius.circular(7)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
                          child: Text(chip, style: t.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      Tooltip(
                        message: row == null
                            ? (item.updated == null ? '실행 기록 없음' : '갱신 ${kstStamp(item.updated!)} KST')
                            : [
                                if (row.who case final who?) '맡은 쪽 $who',
                                if (row.turnStartedAt case final turn?) '시작 ${kstStamp(turn)}',
                                '갱신 ${kstStamp(row.updatedAt)} KST',
                              ].join(' · '),
                        child: Text(row?.ago(now) ?? item.elapsed(now), style: muted),
                      ),
                      if (row != null && item.task != null)
                        IconButton(
                          tooltip: '완료 검사와 실행 기록',
                          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Symbols.fact_check, size: 18),
                          onPressed: () => onOpen(context, item, checks: true),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

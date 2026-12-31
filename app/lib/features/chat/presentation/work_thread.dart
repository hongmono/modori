import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart' show menuPosition, rowMenu;
import 'package:modori/features/tasks/domain/board.dart' show span;
import 'package:modori/features/tasks/presentation/tasks_panel.dart' show MinuteTicker;

(String, Color) _look(BuildContext context, ThreadState state) {
  final p = context.palette;
  return switch (state) {
    ThreadState.working => ('하는 중', p.progress),
    ThreadState.needsInput => ('답을 기다리는 중', p.needsInput),
    ThreadState.done => ('끝남', p.done),
    ThreadState.stopped => ('멈춤', p.textMuted),
  };
}

/// Under a message about a piece of work: how it is now, and the way into it.
class WorkLink extends ConsumerWidget {
  const WorkLink(this.id, {super.key, required this.title});
  final String id, title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(chatProvider.select((s) => s.directory.threads));
    final p = context.palette, t = Theme.of(context).textTheme;
    final chat = readApp(context).chat;
    final work = chat.workThread(id);
    final state = work?.state ?? ThreadState.done;
    final (label, color) = _look(context, state);
    final now = state == ThreadState.working ? work?.status ?? label : label;
    // This line is all that says who does it. omo is the assistant itself.
    final given = state == ThreadState.working && work?.ai != null && work?.ai != 'omo';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Semantics(
          button: work != null,
          child: SoftCard(
            key: ValueKey('work-link-$id'),
            onTap: work == null ? null : () => chat.openWork(id),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        work?.title ?? title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium!.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        given ? '${work!.ai}에 맡겼어요 · $now' : now,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall!.copyWith(color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                if (work != null) Icon(Symbols.chevron_right, size: 20, color: p.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Above the composer of the main conversation: the threads whose question waits for
/// the owner. Their questions stand nowhere else.
class WaitingWork extends StatelessWidget {
  const WaitingWork(this.waiting, {super.key});
  final List<Room> waiting;

  static double height(BuildContext context) => MediaQuery.textScalerOf(context).scale(20) + 20;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final chat = readApp(context).chat;
    final one = waiting.length == 1;
    return Center(
      heightFactor: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Builder(
          builder: (context) => Semantics(
            button: true,
            child: FloatSurface(
              shape: const StadiumBorder(),
              child: InkWell(
                key: const ValueKey('waiting-work'),
                customBorder: const StadiumBorder(),
                onTap: one
                    ? () => chat.openWork(waiting.single.id)
                    : () => rowMenu(
                        context,
                        '답을 기다리는 일',
                        at: isMac ? menuPosition(context) : null,
                        [for (final work in waiting) (work.title, Symbols.chat_bubble, () => chat.openWork(work.id))],
                      ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: p.needsInput, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          one ? '답을 기다려요 · ${waiting.single.title}' : '답을 기다리는 일 ${waiting.length}개',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyMedium!.copyWith(fontWeight: FontWeight.w600, height: 20 / t.bodyMedium!.fontSize!),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Symbols.chevron_right, size: 18, color: p.textMuted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Which work this is, who does it and for how long, and the button that stops it.
class WorkHeader extends StatefulWidget {
  const WorkHeader(this.work, {super.key});
  final Room work;

  @override
  State<WorkHeader> createState() => _WorkHeaderState();
}

class _WorkHeaderState extends State<WorkHeader> with MinuteTicker {
  bool _busy = false;

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) showNotice(context, error);
  }

  Future<String?> _archive() async {
    final chat = readApp(context).chat, id = widget.work.id;
    final error = await chat.archiveWork(id, true);
    if (error == null && chat.roomId == id) chat.backToParent();
    return error;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final work = widget.work;
    final state = work.state!;
    final chat = readApp(context).chat;
    final running = state == ThreadState.working;
    // A hub that cannot put threads away does not say whether it did.
    // Also a question that the owner does not want to answer can be put away.
    final over = !running && work.archived != null;
    final since = work.startedAt;
    final time = since == null ? null : span(readApp(context).now().difference(since));
    final facts = [
      ?work.ai,
      if (state != ThreadState.working) _look(context, state).$1 else if (time == '방금') '방금 시작' else if (time != null) '$time째',
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FloatSurface(
              shape: const StadiumBorder(),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: isMac ? 1 : 3),
                child: isMac
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(work.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                          ),
                          const SizedBox(width: 8),
                          Text(facts, maxLines: 1, style: t.bodySmall!.copyWith(color: p.textMuted)),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            work.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.titleSmall!.copyWith(fontWeight: FontWeight.w600, height: 1.2),
                          ),
                          Text(
                            facts,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall!.copyWith(color: p.textMuted, fontSize: 12, height: 1.25),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
        if (running || over) ...[
          const SizedBox(width: 8),
          FloatCircle(
            key: ValueKey('work-${running ? 'stop' : 'archive'}'),
            size: isMac ? 34 : 44,
            tooltip: running
                ? (work.id.startsWith('call-') ? '전화 끊기' : '작업 멈추기')
                : work.archived!
                ? '보관함에서 꺼내기'
                : '보관하기',
            onTap: _busy
                ? null
                : () => _run(
                    running
                        ? chat.stopWork
                        : work.archived!
                        ? () => chat.archiveWork(work.id, false)
                        : _archive,
                  ),
            child: Icon(
              running
                  ? Symbols.stop
                  : work.archived!
                  ? Symbols.unarchive
                  : Symbols.archive,
              fill: running ? 1 : 0,
              size: isMac ? 16 : 20,
              color: _busy ? p.textMuted : null,
            ),
          ),
        ],
      ],
    );
  }
}

/// What the assistant gave the work to do. Its own long wording stays folded.
class WorkOrder extends StatefulWidget {
  const WorkOrder(this.text, {super.key});
  final String text;

  @override
  State<WorkOrder> createState() => _WorkOrderState();
}

class _WorkOrderState extends State<WorkOrder> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: messageGap, right: 28),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _open = !_open),
      child: Text(
        '맡긴 말: ${widget.text}',
        maxLines: _open ? null : 2,
        overflow: _open ? null : TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.palette.textMuted, height: 1.45),
      ),
    ),
  );
}

/// What the work did in one turn. The last step still goes on when it is [current].
class WorkSteps extends StatelessWidget {
  const WorkSteps(this.message, {super.key, required this.current});
  final ChatMessage message;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final last = message.steps.length - 1;
    return Padding(
      padding: EdgeInsets.only(bottom: messageGap, right: 28),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: p.line, width: 2)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 5,
            children: [
              for (final (i, step) in message.steps.indexed)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 20,
                      child: current && i == last
                          ? Center(
                              child: Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(color: p.progress, shape: BoxShape.circle),
                              ),
                            )
                          : Icon(Symbols.check, size: 14, color: p.readable(p.done)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        step,
                        style: t.bodySmall!.copyWith(color: current && i == last ? p.text : p.textMuted, height: 20 / t.bodySmall!.fontSize!),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

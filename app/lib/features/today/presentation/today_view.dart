import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/tasks/presentation/session_row.dart' show openThread;
import 'package:modori/features/today/presentation/today_controller.dart';

/// What the assistant does in its own conversation right now.
class AssistantNow extends ConsumerWidget {
  const AssistantNow({super.key, this.centered = false});

  /// Under the assistant's face.
  final bool centered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final status = ref.watch(chatProvider.select((c) => c.directory.rooms.where((r) => r.id == 'chat').firstOrNull?.status));
    final call = ref.read(appProvider).call;
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) => _line(context, call.active ? '통화 중' : status, call.active ? p.done : p.progress),
    );
  }

  Widget _line(BuildContext context, String? status, Color color) {
    final p = context.palette;
    return Semantics(
      container: true,
      label: '지금 하는 일: ${status ?? '없음'}',
      excludeSemantics: true,
      child: Row(
        key: const ValueKey('assistant-now'),
        mainAxisAlignment: centered ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: status == null ? p.line : color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              status ?? '지금은 쉬고 있어요',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall!.copyWith(color: status == null ? p.textMuted : p.text),
            ),
          ),
        ],
      ),
    );
  }
}

/// What is ahead and what was missed, below the handed-over work. A part with nothing in it is not shown.
class TodaySections extends ConsumerStatefulWidget {
  const TodaySections({super.key});
  static const maxEvents = 3, maxNotices = 5;

  @override
  ConsumerState<TodaySections> createState() => _TodaySectionsState();
}

class _TodaySectionsState extends ConsumerState<TodaySections> {
  late final Timer _minute;

  void _load() => unawaited(ref.read(todayProvider.notifier).load());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!readApp(context).active) return;
      _load();
      // What has ended goes even when the hub is away.
      setState(() {});
    });
  }

  @override
  void dispose() {
    _minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(foregroundProvider, (_, active) {
      if (active) _load();
    });
    final today = ref.watch(todayProvider);
    final now = readApp(context).now();
    final events = today.events.where((e) => !e.over(now)).take(TodaySections.maxEvents).toList();
    final notices = today.notices.take(TodaySections.maxNotices).toList();
    String when(DateTime at, bool allDay) => [
      if (allDay || at.isAfter(now)) kstDayAhead(at, now),
      if (allDay) '하루 종일' else at.isAfter(now) ? kstTime(at) : '지금',
    ].join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (events.isNotEmpty) ...[
          const _Head('다가오는 일정', key: ValueKey('today-events')),
          for (final e in events)
            _Line(icon: Symbols.event, title: e.title, meta: [when(e.at, e.allDay), ?e.place].join(' · '), link: e.link),
        ],
        if (notices.isNotEmpty) ...[
          const _Head('놓친 알림', key: ValueKey('today-notices')),
          for (final n in notices)
            _Line(
              icon: Symbols.notifications,
              title: n.title,
              text: n.text,
              meta: '${n.source} · ${relative(n.at, now)}',
              link: n.link,
            ),
        ],
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 18, 6, 6),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium!.copyWith(color: context.palette.textMuted, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.title, required this.meta, this.text, this.link});
  final IconData icon;
  final String title, meta;
  final String? text;
  final Uri? link;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final row = Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Icon(icon, size: 18, color: p.textMuted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyMedium!.copyWith(fontWeight: FontWeight.w500),
                ),
                if (text case final text?)
                  Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall!.copyWith(color: p.text)),
                const SizedBox(height: 2),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall!.copyWith(color: p.textMuted)),
              ],
            ),
          ),
          if (link != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 2),
              child: Icon(Symbols.open_in_new, size: 16, color: p.textMuted),
            ),
        ],
      ),
    );
    if (link == null) return MergeSemantics(child: row);
    return Semantics(
      link: true,
      child: InkWell(borderRadius: BorderRadius.circular(9), onTap: () => openThread(context, link!), child: row),
    );
  }
}

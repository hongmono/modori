import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/last_shown.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/skeleton.dart';

// Earlier versions let the owner hide this list in channel management.
class HiddenWatchers extends StatefulWidget {
  const HiddenWatchers({super.key});

  @override
  State<HiddenWatchers> createState() => _HiddenWatchersState();
}

class _HiddenWatchersState extends State<HiddenWatchers> {
  bool saving = false;

  Future<void> showList() async {
    setState(() => saving = true);
    try {
      await readApp(context).toggleExtension('watchers', true);
    } catch (_) {
      if (mounted) showNotice(context, '목록을 표시하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(onPressed: saving ? null : showList, child: const Text('모든 기기에서 지켜보기 목록 다시 표시')),
  );
}

class Watchers extends StatefulWidget {
  const Watchers({super.key, required this.api});
  final OwnerManagement api;
  @override
  State<Watchers> createState() => WatchersState();
}

class WatchersState extends State<Watchers> {
  late List<Map<String, dynamic>>? rows = lastShown(widget.api, 'watchers');
  int generation = 0;
  bool failed = false;
  String? saving;
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (saving == null && ModalRoute.isCurrentOf(context) == true) load();
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> load() async {
    final token = ++generation;
    try {
      final result = await widget.api.watchers();
      keepShown(widget.api, 'watchers', result);
      if (mounted && token == generation) {
        setState(() {
          rows = result;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && token == generation) setState(() => failed = true);
    }
  }

  Future<void> update(String id, {bool? enabled}) async {
    if (enabled == false) {
      final ok = await openDialog<bool>(
        context: context,
        builder: (c) => ModoriDialog(
          title: Text('‘$id’ 지켜보기를 끌까요?'),
          content: const Text('다시 켜기 전까지 이 소스에서 오는 이벤트와 입력이 멈춰요.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('끄기')),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    setState(() => saving = id);
    try {
      await widget.api.updateWatcher(id, enabled: enabled);
      if (mounted) await load();
    } catch (_) {
      if (mounted) showNotice(context, '변경하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => saving = null);
    }
  }

  String time(String raw) {
    final at = DateTime.parse(raw).toUtc().add(const Duration(hours: 9));
    return '${at.month}/${at.day} ${at.hour.toString().padLeft(2, "0")}:${at.minute.toString().padLeft(2, "0")} KST';
  }

  @override
  Widget build(BuildContext context) {
    final items = rows?.where((row) => context.assistant.supports(row['extensionId'] ?? 'watchers')).toList() ?? [];
    final phase = rows == null
        ? (failed ? LoadPhase.error : LoadPhase.loading)
        : items.isEmpty
        ? (failed ? LoadPhase.error : LoadPhase.empty)
        : LoadPhase.content;
    const loading = Padding(
      padding: EdgeInsets.symmetric(horizontal: 14),
      child: Skeleton(shape: SkeletonShape.rows, label: '불러오는 중'),
    );
    return PhaseSwitcher(phase: phase, loading: loading, child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      children: [
        if (failed) TextButton(onPressed: load, child: const Text('상태를 확인하지 못했어요. 다시 시도')),
        if (items.isEmpty && !failed) const Text('지켜볼 항목이 없어요.'),
        for (final row in items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(row['name']),
            subtitle: Text(
              [
                if (row['pending'] == true) '실행 요청 중' else if (row['running'] == true) '실행 중' else '멈춤',
                if (row['lastEventAt'] case final String at) '최근 ${time(at)}',
                if (row['error'] case final String error) error,
              ].join(' · '),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '지금 한 번 실행',
                  icon: const Icon(Icons.play_circle_outline),
                  onPressed: saving != null || row['pending'] == true ? null : () => update(row['id']),
                ),
                Switch(
                  value: row['enabled'] == true,
                  onChanged: saving != null ? null : (v) => update(row['id'], enabled: v),
                ),
              ],
            ),
          ),
      ],
    ));
  }
}

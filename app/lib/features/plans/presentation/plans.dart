import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/last_shown.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/sheet_page.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/theme.dart';

import 'plan_dialog.dart';

const plansTitle = '약속과 할 일';

bool canOpenPlans(Assistant assistant, Object api) => api is PlansApi && assistant.today != null;

class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context) => const SheetPages(child: _PlansPage());
}

class _PlansPage extends StatefulWidget {
  const _PlansPage();

  @override
  State<_PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<_PlansPage> {
  late final AppState _app = readApp(context);
  PlansApi get _api => _app.repository as PlansApi;
  late Plans? _all = lastShown(_api, 'plans');
  bool _failed = false, _past = false;
  int _asked = 0;

  /// Ticked off, until the hub's list no longer has them.
  final _done = <String>{};

  @override
  void initState() {
    super.initState();
    _app.screenRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _app.screenRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final turn = ++_asked;
    Plans? all;
    try {
      all = await _api.plans();
    } catch (_) {}
    if (!mounted || turn != _asked) return;
    setState(() {
      _failed = all == null;
      if (all != null) {
        _all = all;
        keepShown(_api, 'plans', all);
        _done.clear();
      }
    });
  }

  /// The menu shows how many are for today, which the hub counts.
  Future<void> _changed() => Future.wait([_load(), _app.refreshChannels()]);

  Future<void> _tick(Plan plan) async {
    final notices = Notices.of(context);
    setState(() => _done.add(plan.id));
    try {
      await _api.changePlan({'action': 'done', 'id': plan.id});
      await _changed();
    } catch (_) {
      if (mounted) setState(() => _done.remove(plan.id));
      notices.show('저장하지 못했어요. 허브 연결을 확인해 주세요.');
    }
  }

  Future<void> _edit([Plan? plan]) async {
    if (await editPlan(context, plan)) await _changed();
  }

  @override
  Widget build(BuildContext context) => SheetPage(
    title: plansTitle,
    actions: [IconButton(key: const ValueKey('plan-add'), tooltip: '추가', onPressed: _edit, icon: const Icon(Symbols.add))],
    child: _all == null
        ? PhaseSwitcher(
            phase: _failed ? LoadPhase.error : LoadPhase.loading,
            loading: const Padding(
              padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Skeleton(shape: SkeletonShape.cards, label: '불러오는 중'),
            ),
            child: !_failed
                ? null
                : Center(
                    child: TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('불러오지 못했어요. 다시 시도')),
                  ),
          )
        : PhaseSwitcher(
            phase: LoadPhase.content,
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                children: _rows(context, _all!),
              ),
            ),
          ),
  );

  List<Widget> _rows(BuildContext context, Plans all) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final now = DateTime.now();
    return [
      if (all.open.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 40, 16, 8),
          child: Text(
            '아직 약속이 없어요.\n"금요일 3시에 치과"처럼 대화에서 말하면 여기에 적고 알려 드려요.',
            textAlign: TextAlign.center,
            style: t.bodyMedium!.copyWith(color: p.textMuted),
          ),
        ),
      for (final group in grouped(all.open, now))
        CardGroup(
          title: group.title,
          rows: [for (final plan in group.plans) _row(context, plan, now, days: group.days)],
        ),
      if (all.past.isNotEmpty)
        CardGroup(
          title: null,
          rows: [
            CardLine(
              key: const ValueKey('plans-past'),
              text: '끝난 것 ${all.past.length}개',
              muted: true,
              trailing: Icon(_past ? Symbols.expand_less : Symbols.expand_more, size: 20, color: p.textMuted),
              onTap: () => setState(() => _past = !_past),
            ),
            if (_past)
              for (final plan in all.past)
                CardLine(
                  key: ValueKey('plan-${plan.id}'),
                  text: plan.title,
                  tag: plan.state == 'cancelled' ? '취소됨' : null,
                  sub: plan.detail(now, day: true),
                  muted: true,
                  onTap: () => _edit(plan),
                ),
          ],
        ),
    ];
  }

  Widget _row(BuildContext context, Plan plan, DateTime now, {required bool days}) {
    final p = context.palette;
    final done = _done.contains(plan.id);
    final detail = plan.detail(now, day: days);
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: IconButton(
            key: ValueKey('plan-done-${plan.id}'),
            tooltip: '${plan.title} 완료',
            onPressed: done ? null : () => _tick(plan),
            icon: Icon(done ? Symbols.check_circle : Symbols.circle, size: isMac ? 20 : 24, color: done ? p.link : p.textMuted),
          ),
        ),
        Expanded(
          child: CardLine(
            key: ValueKey('plan-${plan.id}'),
            text: plan.title,
            sub: detail.isEmpty ? null : detail,
            muted: done,
            trailing: plan.rings
                ? Padding(
                    padding: const EdgeInsets.only(left: 8, right: 4),
                    child: Icon(Symbols.notifications, size: 18, color: p.textMuted, semanticLabel: '알림 있음'),
                  )
                : null,
            onTap: () => _edit(plan),
          ),
        ),
      ],
    );
  }
}

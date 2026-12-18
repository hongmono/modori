import 'dart:async';

import 'package:flutter/material.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/theme.dart';

class QuotaPanel extends StatefulWidget {
  const QuotaPanel({super.key});
  @override
  State<QuotaPanel> createState() => _QuotaPanelState();
}

class _QuotaPanelState extends State<QuotaPanel> {
  late final AppState state;
  late final Timer timer;
  late List<ProviderQuota> providers;
  bool busy = false, offline = false;

  @override
  void initState() {
    super.initState();
    state = readApp(context);
    providers = state.dashboard?.usage.providers ?? [];
    timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
    _load();
  }

  Future<void> _load() async {
    final repo = state.repository;
    if (busy || repo is! QuotaApi) return;
    setState(() => busy = true);
    try {
      final usage = await (repo as QuotaApi).usage();
      if (mounted && state.repository == repo) {
        providers = usage.providers;
        offline = false;
      }
    } catch (_) {
      offline = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = context.palette;
    final now = state.now();
    bool historical(ProviderQuota? q) =>
        q != null &&
        q.id == 'claude' &&
        q.at != null &&
        q.week.remaining != null &&
        (offline || q.stale || now.difference(q.at!) > const Duration(minutes: 30) || q.week.reset?.isAfter(now) == false);

    Widget value(ProviderQuota? q, String name, QuotaWindow? window) {
      final at = q?.at;
      final reset = window?.reset;
      final available =
          !offline && at != null && now.difference(at) <= const Duration(minutes: 30) && (reset == null || reset.isAfter(now));
      final remaining = available || historical(q) ? window?.remaining : null;
      final color = remaining == null
          ? p.textMuted
          : remaining <= 10
          ? p.danger
          : p.text;
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: t.bodySmall),
            Text(
              remaining == null ? '알 수 없음' : '$remaining%',
              style: t.titleMedium!.copyWith(color: color, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (remaining ?? 0) / 100,
              minHeight: 4,
              color: remaining == null
                  ? p.line
                  : remaining <= 10
                  ? p.danger
                  : p.accent,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: p.selected,
            ),
            if (remaining != null && reset != null && reset.isAfter(now))
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text('${kstStamp(reset)} 초기화', style: t.bodySmall),
              ),
          ],
        ),
      );
    }

    Widget row(String id, String title) {
      final q = providers.where((q) => q.id == id).firstOrNull;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: t.titleMedium)),
                if (q?.at != null) Text('${kstStamp(q!.at!)} 갱신', style: t.bodySmall),
              ],
            ),
            if (historical(q))
              Align(
                alignment: Alignment.centerRight,
                child: Text('${relative(q!.at!, now)} 기준${q.week.reset?.isAfter(now) == false ? " · 지난 주기" : ""}', style: t.bodySmall),
              ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (id != 'claude') ...[value(q, '5시간', q?.five), const SizedBox(width: 22)],
                value(q, '주간', q?.week),
              ],
            ),
            if (!offline && !historical(q) && q?.at != null && now.difference(q!.at!) <= const Duration(minutes: 30))
              for (final c in q.credits)
                if (c.expiresAt == null || c.expiresAt!.isAfter(now))
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        [
                          switch (c.kind) {
                            'promo' => '프로모션 크레딧',
                            'extra' => '추가 크레딧',
                            _ => '남은 크레딧',
                          },
                          '${c.amount} ${c.unit.startsWith("credit") ? "크레딧" : c.unit}',
                          if (c.expiresAt != null) '${kstStamp(c.expiresAt!)} 만료',
                        ].join(' · '),
                        style: t.bodyMedium,
                      ),
                    ),
                  ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
      child: Column(
        children: [
          row('claude', 'Claude'),
          Divider(height: 1, color: p.line),
          row('codex', 'Codex'),
          // Only a hub whose usage file names agy has it.
          if (providers.any((q) => q.id == 'agy')) ...[
            Divider(height: 1, color: p.line),
            row('agy', 'agy · Gemini'),
          ],
          Row(
            children: [
              Expanded(child: Text(offline ? '허브 연결을 확인해 주세요.' : '서비스별 마지막 확인 시각은 한국 시간이에요.', style: t.bodySmall)),
              IconButton(
                tooltip: '사용량 새로고침',
                onPressed: busy ? null : _load,
                icon: busy
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

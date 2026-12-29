import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/settings/presentation/quota_panel.dart';
import 'package:modori/features/settings/presentation/server_update.dart';

const hubStatusTitle = '허브 상태', usageTitle = 'AI 남은 사용량';

bool canShowUsage(Assistant assistant, Object api) => api is QuotaApi && assistant.supports('usage');

/// The engine, the hub's version and how its computer is doing.
Future<void> showHubStatus(BuildContext context) => _show(context, hubStatusTitle, const HubStatus());

/// What is left of each AI service.
Future<void> showUsage(BuildContext context) => _show(context, usageTitle, const SoftCard(child: QuotaPanel()));

Future<void> _show(BuildContext context, String title, Widget body) {
  final sheet = _Sheet(title, body);
  return isMac
      ? macSheet(context, (_) => sheet, width: 440)
      : showModalBottomSheet<void>(
          context: context,
          sheetAnimationStyle: Motion.sheet(context),
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => sheet,
        );
}

class _Sheet extends StatelessWidget {
  const _Sheet(this.title, this.body);
  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, isMac ? 12 : 0, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: Semantics(header: true, child: Text(title, style: t.titleLarge)),
              ),
              IconButton(
                key: const ValueKey('status-close'),
                tooltip: '닫기',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Symbols.close),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 20 + (isMac ? 0 : MediaQuery.viewPaddingOf(context).bottom)),
            child: body,
          ),
        ),
      ],
    );
  }
}

class HubStatus extends ConsumerStatefulWidget {
  const HubStatus({super.key});
  static const interval = Duration(seconds: 5);

  @override
  ConsumerState<HubStatus> createState() => _HubStatusState();
}

class _HubStatusState extends ConsumerState<HubStatus> {
  late final AppState app;
  late final Timer _timer;
  HubMachine? _machine;
  EngineStatus? _engine;
  bool _busy = false, _read = false, _offline = false;

  @override
  void initState() {
    super.initState();
    app = readApp(context);
    _timer = Timer.periodic(HubStatus.interval, (_) => _load());
    _load();
    unawaited(_readEngine());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(serverUpdateProvider.notifier).check());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _readEngine() async {
    final api = app.repository;
    if (api is! CommandApi) return;
    try {
      final engine = await (api as CommandApi).engine();
      if (mounted) setState(() => _engine = engine);
    } catch (_) {
      // The row says that it is not known.
    }
  }

  Future<void> _load() async {
    final api = app.repository;
    if (_busy || api is! MachineApi || !app.active) return;
    _busy = true;
    try {
      _machine = await (api as MachineApi).machine();
      _offline = false;
      _read = true;
    } catch (_) {
      _offline = true;
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final engine = _engine;
    final label = engine?.label ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftCard(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Icon(Symbols.smart_toy, color: p.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label.isEmpty ? 'AI 엔진' : label, style: t.titleSmall),
                          Text(
                            label.isEmpty ? '지금 모델을 확인하지 못했어요' : ['대화에 쓰는 모델', ?engine?.provider].join(' · '),
                            style: t.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (app.repository is ServerUpdates) ...[
                Divider(height: 1, indent: 50, color: p.line),
                const ServerUpdateTile(),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: switch (_machine) {
            final machine? => _Machine(machine, now: app.now(), offline: _offline),
            null => Text(
              _offline
                  ? '허브에 연결하지 못했어요.'
                  : _read
                  ? '허브를 업데이트하면 컴퓨터 상태도 볼 수 있어요.'
                  : '컴퓨터 상태를 읽고 있어요.',
              style: t.bodyMedium!.copyWith(color: p.textMuted),
            ),
          },
        ),
      ],
    );
  }
}

class _Machine extends StatelessWidget {
  const _Machine(this.machine, {required this.now, required this.offline});
  final HubMachine machine;
  final DateTime now;
  final bool offline;

  static String _gb(num bytes, num unit) {
    final value = bytes / unit;
    return value < 100 && value != value.roundToDouble() ? value.toStringAsFixed(1) : '${value.round()}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final HubMachine(:name, :os, :chip, :cores, :cpu, :memory, :disk, :temperature, :startedAt) = machine;

    Widget line(String label, String value, {double? share, bool full = false}) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: MergeSemantics(
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: t.bodyMedium!.copyWith(color: p.textMuted))),
                Text(
                  value,
                  style: t.bodyMedium!.copyWith(color: full ? p.danger : p.text, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            if (share != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: share.clamp(0, 1),
                    minHeight: 4,
                    color: full ? p.danger : p.accent,
                    backgroundColor: p.selected,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    Widget space(String label, ({int used, int total}) v, num unit) {
      final share = v.total == 0 ? 0.0 : v.used / v.total;
      return line(label, '${_gb(v.used, unit)} / ${_gb(v.total, unit)}GB', share: share, full: share >= .9);
    }

    final up = startedAt == null ? null : now.difference(startedAt);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(name?.replaceFirst(RegExp(r'\.local$'), '') ?? '허브 컴퓨터', style: t.titleSmall),
        Text([?os, ?chip, '코어 $cores개'].join(' · '), style: t.bodySmall),
        line('CPU', '${cpu.round()}%', share: cpu / 100),
        space('메모리', memory, 1 << 30),
        if (disk != null) space('저장 공간', disk, 1000000000),
        line('온도', temperature == null ? '알 수 없음' : '${temperature.round()}°C'),
        if (up != null && !up.isNegative)
          line('켜진 시간', up.inDays > 0 ? '${up.inDays}일 ${up.inHours % 24}시간' : '${up.inHours}시간 ${up.inMinutes % 60}분'),
        if (offline)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('허브에 연결하지 못해 마지막으로 읽은 값이에요.', style: t.bodySmall!.copyWith(color: p.danger)),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';

Future<void> openThread(BuildContext context, Uri link) async {
  try {
    if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('T3 세션을 열 수 없어요.')));
}

(String, IconData, Color) _status(BuildContext context, SessionState state) {
  final p = context.palette;
  return switch (state) {
    SessionState.working => ('작업 중', Symbols.pending, p.progress),
    SessionState.done => ('끝남', Symbols.check_circle, p.done),
    SessionState.needsInput => ('${context.assistant.address} 확인 필요', Symbols.front_hand, p.needsInput),
  };
}

class _Times extends StatelessWidget {
  const _Times(this.row);
  final WorkSession row;
  @override
  Widget build(BuildContext context) => DefaultTextStyle(
    style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.palette.textMuted),
    child: Wrap(
      spacing: 12,
      runSpacing: 2,
      children: [Text('시작 ${kstStamp(row.startedAt)}'), Text('갱신 ${kstStamp(row.updatedAt)}'), const Text('KST')],
    ),
  );
}

class SessionDetail extends StatelessWidget {
  const SessionDetail(this.session, {super.key, required this.edge, this.onBack});
  final WorkSession session;
  final double edge;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final (label, icon, color) = session.pending ? ('대기', Symbols.schedule, p.textMuted) : _status(context, session.state);
    final history = session.requests;
    final steps = session.steps.where((step) => step != session.progress).toList();
    final ink = p.readable(color);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Text(text, style: t.titleMedium!.copyWith(fontWeight: FontWeight.w600)),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PageHeader(title: '작업 상세', onBack: onBack),
        ),
        Expanded(
          child: ListView.builder(
            key: PageStorageKey('session-detail-${session.id}'),
            padding: EdgeInsets.fromLTRB(edge, 8, edge, 20),
            itemCount: 1 + history.length,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 20, color: ink),
                        const SizedBox(width: 6),
                        Text(label, style: t.labelLarge!.copyWith(color: ink)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(session.title, style: t.titleLarge!.copyWith(fontWeight: FontWeight.w600)),
                    if (session.progress != session.title) ...[const SizedBox(height: 6), Text(session.progress, style: t.bodyLarge)],
                    if (session.sessionTitle case final lane?) ...[
                      const SizedBox(height: 8),
                      Text(lane, style: t.bodySmall!.copyWith(color: p.textMuted)),
                    ],
                    const SizedBox(height: 8),
                    _Times(session),
                    if (history.isNotEmpty) ...[
                      heading('현재 요청'),
                      SelectableText(
                        history.first.text,
                        key: const PageStorageKey('current-request'),
                        style: t.bodyLarge!.copyWith(fontSize: 18, height: 1.5),
                      ),
                    ],
                    if (steps.isNotEmpty) heading('최근 진행'),
                    for (final (i, step) in steps.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                              child: Icon(Icons.circle, size: 7, color: i == 0 ? ink : p.textMuted),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(step, style: t.bodyMedium!.copyWith(color: i == 0 ? p.text : p.textMuted)),
                            ),
                          ],
                        ),
                      ),
                    if (history.isNotEmpty) heading('요청 기록 · ${history.length}'),
                  ],
                );
              }
              final item = history[index - 1];
              final (status, _, tone) = _status(context, item.state);
              return ExpansionTile(
                key: PageStorageKey('${session.id}-${history.length - index}'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 12),
                expandedAlignment: Alignment.centerLeft,
                title: Text(item.text.replaceAll(RegExp(r'\s+'), ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                subtitle: Text(status, style: t.bodySmall!.copyWith(color: p.readable(tone))),
                children: [SelectableText(item.text, key: const PageStorageKey('expanded-request'), style: t.bodyMedium)],
              );
            },
          ),
        ),
        if (session.link != null)
          Padding(
            padding: EdgeInsets.fromLTRB(edge, 6, edge, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => openThread(context, session.link!),
                icon: const Icon(Symbols.open_in_new, size: 18),
                label: const Text('T3에서 열기'),
              ),
            ),
          ),
      ],
    );
  }
}

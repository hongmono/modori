import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/tasks/domain/board.dart';

Future<void> openThread(BuildContext context, Uri link) async {
  try {
    if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) showNotice(context, '링크를 열지 못했어요.');
}

(String, IconData, Color) _status(BuildContext context, SessionState state) {
  final p = context.palette;
  return switch (state) {
    SessionState.working => ('작업 중', Symbols.pending, p.progress),
    SessionState.done => ('끝남', Symbols.check_circle, p.done),
    SessionState.needsInput => ('${context.assistant.address} 답 필요', Symbols.front_hand, p.needsInput),
    SessionState.waiting => ('기다리는 중', Symbols.hourglass_empty, p.textMuted),
    SessionState.stopped => ('멈춤', Symbols.error, p.danger),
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
      children: [
        // The start of this turn, not of the whole session.
        if (row.turnStartedAt case final turn?) Text('시작 ${kstStamp(turn)}'),
        Text('${row.state == SessionState.done ? '끝남' : '갱신'} ${kstStamp(row.updatedAt)}'),
        if (row.turnStartedAt case final turn? when row.state == SessionState.done) Text('걸린 시간 ${span(row.updatedAt.difference(turn))}'),
        const Text('KST'),
        if (row.stale) Text(row.ago(readApp(context).now())),
      ],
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
    final (label, icon, color) = switch (session.state) {
      SessionState.working when session.stale => ('확인 못 함', Symbols.help, p.textMuted),
      SessionState.working || SessionState.done when session.pending => ('대기', Symbols.schedule, p.textMuted),
      final state => _status(context, state),
    };
    final origin = session.origin;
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
                    if (session.progress.isNotEmpty && session.progress != session.title) ...[
                      const SizedBox(height: 6),
                      // Old words are kept, but they do not look like news.
                      Text(session.progress, style: t.bodyLarge!.copyWith(color: session.stale ? p.textMuted : null)),
                    ],
                    for (final (name, value) in [
                      ('맡은 쪽', session.who),
                      ('맡긴 곳', session.source == session.who ? null : session.source),
                      ('기다리는 것', session.waitingOn),
                    ])
                      if (value != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '$name  ',
                                  style: TextStyle(color: p.textMuted),
                                ),
                                TextSpan(text: value),
                              ],
                            ),
                            style: t.bodyMedium,
                          ),
                        ),
                    if (session.sessionTitle case final lane?) ...[
                      const SizedBox(height: 8),
                      Text(lane, style: t.bodySmall!.copyWith(color: p.textMuted)),
                    ],
                    const SizedBox(height: 8),
                    _Times(session),
                    if (origin != null) ...[
                      heading('시킨 말'),
                      InkWell(
                        key: const ValueKey('work-origin'),
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => readApp(context).chat.showMessage(origin.room, origin.seq),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  origin.text.isEmpty ? '시킨 메시지로 가기' : origin.text,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodyLarge,
                                ),
                              ),
                              Icon(Symbols.chevron_right, size: 20, color: p.textMuted),
                            ],
                          ),
                        ),
                      ),
                    ],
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
                label: const Text('열기'),
              ),
            ),
          ),
      ],
    );
  }
}

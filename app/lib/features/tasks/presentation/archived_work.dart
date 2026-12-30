import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';

/// The threads that were put away, the newest first.
List<Room> archivedWork(WidgetRef ref) => [
  for (final work in ref.watch(chatProvider.select((s) => s.directory.threads)))
    if (work.archived == true) work,
];

/// Folded below the work that ended. A row opens its thread.
class ArchivedWork extends ConsumerStatefulWidget {
  const ArchivedWork({super.key, this.query = '', this.onOpen});
  final String query;

  /// Before a thread opens: closes the sheet that lies over it.
  final VoidCallback? onOpen;

  @override
  ConsumerState<ArchivedWork> createState() => _ArchivedWorkState();
}

class _ArchivedWorkState extends ConsumerState<ArchivedWork> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final rows = [
      for (final work in archivedWork(ref))
        if (work.title.toLowerCase().contains(widget.query)) work,
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    // What was looked for is not hidden.
    final open = _open || widget.query.isNotEmpty;
    final app = readApp(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: const ValueKey('archived-toggle'),
            borderRadius: BorderRadius.circular(9),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 14, 6, 10),
              child: Row(
                children: [
                  Icon(Symbols.archive, size: 14, color: p.textMuted),
                  const SizedBox(width: 6),
                  Text(
                    '보관한 일',
                    style: t.labelMedium!.copyWith(color: p.textMuted, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 6),
                  Text('${rows.length}', style: t.labelMedium!.copyWith(color: p.textMuted)),
                  const Spacer(),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: Motion.of(context, Motion.standard),
                    curve: Motion.move,
                    child: Icon(Symbols.keyboard_arrow_down, size: 18, color: p.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
        Unfold(
          child: open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final work in rows)
                      InkWell(
                        key: ValueKey('archived-${work.id}'),
                        borderRadius: BorderRadius.circular(9),
                        onTap: () {
                          widget.onOpen?.call();
                          app.chat.openWork(work.id);
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(work.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                              ),
                              if (work.updatedAt case final at?) ...[
                                const SizedBox(width: 8),
                                Text(relative(at, app.now()), style: t.bodySmall!.copyWith(color: p.textMuted)),
                              ],
                            ],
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
}

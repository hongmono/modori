import 'package:flutter/material.dart';

import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/tasks/domain/board.dart';
import 'package:modori/features/tasks/domain/tasks.dart';

Color? workTone(BuildContext context, WorkSession row) => switch (row.state) {
  SessionState.needsInput => context.palette.needsInput,
  SessionState.stopped => context.palette.danger,
  _ => null,
};

/// Where, what is going on and how long ago. The time is never cut off.
class WorkLine extends StatelessWidget {
  const WorkLine(this.row, {super.key, this.now});
  final WorkSession row;

  /// Null where the time stands elsewhere.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = Theme.of(context).textTheme.bodySmall!.copyWith(color: p.textMuted);
    final line = row.line, mark = row.mark, tone = workTone(context, row);
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          if (line.isNotEmpty)
            Flexible(
              child: Text.rich(
                tone == null || mark == null
                    ? TextSpan(text: line)
                    : TextSpan(
                        children: [
                          TextSpan(
                            text: mark,
                            style: TextStyle(color: p.readable(tone), fontWeight: FontWeight.w600),
                          ),
                          TextSpan(text: line.substring(mark.length)),
                        ],
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          if (now case final now?)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth),
              child: Text('${line.isEmpty ? '' : ' · '}${row.ago(now)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
        ],
      ),
    );
  }
}

/// One piece of work that was handed over, in the conversation and in the panel beside it.
class WorkRow extends StatelessWidget {
  const WorkRow(this.item, {super.key, required this.now, required this.onTap});
  final BoardItem item;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final row = item.session;
    final waiting = item.lane == Lane.review;
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                    const SizedBox(height: 2),
                    if (row != null)
                      WorkLine(row, now: now)
                    else
                      Text(waiting ? Lane.review.label : item.ongoing(now), style: t.bodySmall!.copyWith(color: p.textMuted)),
                  ],
                ),
              ),
              if (waiting)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: CircleAvatar(radius: 4, backgroundColor: row == null ? p.needsInput : workTone(context, row)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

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

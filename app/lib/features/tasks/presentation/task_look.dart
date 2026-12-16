import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/ui/theme.dart';

/// How a task reads in the list: a status ring, a coloured status word and a short detail.
enum TaskLook {
  needsInput('입력 필요'),
  failing('검사 실패'),
  working('진행 중'),
  later('나중'),
  done('완료');

  const TaskLook(this.label);
  final String label;

  static TaskLook of(Task t) {
    if (t.needsInput) return needsInput;
    if (t.check.state == SummaryState.fail) return failing;
    return switch (t.state) {
      TaskState.active => working,
      TaskState.later => later,
      TaskState.done => done,
    };
  }

  Color color(Palette p) => switch (this) {
    needsInput => p.needsInput,
    failing => p.danger,
    working => p.progress,
    later => p.textMuted,
    done => p.done,
  };

  /// The part after "status · " in the list row.
  String detail(BuildContext context,Task t) {
    final checks = t.check.total > 0 ? '검사 ${t.check.passed}/${t.check.total}' : null;
    return switch (this) {
      needsInput => '${context.assistant.address} 답을 기다려요',
      failing => '$checks 통과',
      working => checks ?? (t.lastActivityAt == null ? '아직 실행 기록이 없어요' : '${context.assistant.subject} 하고 있어요'),
      later => '나중에 할 일',
      done => checks == null ? '끝났어요' : '$checks 통과',
    };
  }
}

/// Status ring: dotted while working, an open arc when it needs someone, a full ring when done.
class StatusRing extends StatelessWidget {
  const StatusRing(this.look, {super.key, this.size = 22});
  final TaskLook look;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(look: look, color: look.color(p), track: p.line),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.look, required this.color, required this.track});
  final TaskLook look;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.2;
    final r = size.width / 2 - stroke;
    final c = size.center(Offset.zero);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    final rect = Rect.fromCircle(center: c, radius: r);
    switch (look) {
      case TaskLook.working || TaskLook.later:
        final dot = Paint()..color = look == TaskLook.later ? track : color;
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * 2 * math.pi / 10;
          canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * r, stroke * 0.6, dot);
        }
      case TaskLook.needsInput || TaskLook.failing:
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..color = track,
        );
        canvas.drawArc(rect, math.pi * 0.6, math.pi * 1.5, false, paint);
      case TaskLook.done:
        canvas.drawCircle(c, r, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.look != look || old.color != color || old.track != track;
}

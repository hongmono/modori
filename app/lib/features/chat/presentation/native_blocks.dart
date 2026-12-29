import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/calendar_block.dart';
import 'package:modori/features/chat/presentation/diagram.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/hub_widget.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';

/// The hub validates the block schema. Unknown blocks from a newer hub still
/// have a text fallback. Embedded images only address this message's files.
class NativeBlocks extends StatelessWidget {
  const NativeBlocks(this.message, {super.key, required this.server, required this.buttons});
  final ChatMessage message;
  final String server;
  final Widget? buttons;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 600),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 15,
      children: [for (final b in message.blocks) catalogBlock(context, b, message: message, server: server, buttons: buttons)],
    ),
  );
}

Widget catalogBlock(BuildContext context, Json b, {ChatMessage? message, String server = '', Widget? buttons}) {
  final p = context.palette, t = Theme.of(context).textTheme;
  switch (b['type']) {
    case 'heading':
      return Semantics(header: true, child: Text(b['text'], style: t.titleLarge?.copyWith(fontSize: 20, height: 1.3)));
    case 'text':
      return MarkdownText(b['text'], style: t.bodyLarge!.copyWith(height: 1.5));
    case 'table':
      return _Grid(b);
    case 'bar_chart':
    case 'line_chart':
      return _Chart(b);
    case 'diagram':
      return Diagram(b);
    case 'calendar':
      return CalendarBlock(b);
    case 'progress':
      final percent = b['value'] as num;
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(b['label'], style: t.labelLarge)),
              const SizedBox(width: 8),
              Text('$percent%', style: t.labelLarge?.copyWith(color: p.link)),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: percent / 100,
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
            color: p.accent,
            backgroundColor: p.selected,
          ),
        ],
      );
    case 'checklist':
      return Column(
        spacing: 7,
        children: [
          for (final item in b['items'] as List)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  item['done'] == true ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 20,
                  color: item['done'] == true ? p.done : p.textMuted,
                  semanticLabel: item['done'] == true ? '완료' : '미완료',
                ),
                const SizedBox(width: 9),
                Expanded(child: Text(item['text'], style: t.bodyMedium?.copyWith(height: 1.45))),
              ],
            ),
        ],
      );
    case 'key_value':
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            fit: FlexFit.tight,
            flex: 2,
            child: Text(b['key'], style: t.bodyMedium?.copyWith(color: p.textMuted)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text('${b['value'] ?? "—"}', textAlign: TextAlign.end, style: t.titleSmall),
          ),
        ],
      );
    case 'divider':
      return Divider(height: 1, color: p.line);
    case 'image':
      final i = b['file'];
      if (message != null &&
          i is int &&
          i >= 0 &&
          i < message.files.length &&
          message.files[i]['contentType'].toString().startsWith('image/')) {
        return Semantics(label: b['alt'], child: Attachment(message.files[i], server));
      }
      return Text(b['alt'] ?? '사진을 표시할 수 없어요.');
    case 'buttons':
      if (buttons != null) return buttons;
    case 'widget':
      if (b['id'] is String) return HubWidgetBlock(b, key: ValueKey('widget-${b['id']}'), message: message);
  }
  return Text('${b['text'] ?? b['fallback'] ?? b['title'] ?? "[${b['type']}]"}');
}

class _Grid extends StatefulWidget {
  const _Grid(this.block);
  final Json block;
  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  int? sort;
  bool ascending = true;

  void _order(int index) => setState(() {
    ascending = sort != index || !ascending;
    sort = index;
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final b = widget.block;
    final columns = List<String>.from(b['columns']), align = List<String>.from(b['align'] ?? const []);
    final rows = List<List>.from(b['rows']);
    final index = sort;
    if (index != null && index < columns.length) {
      rows.sort((a, b) {
        final x = a[index], y = b[index];
        final l = num.tryParse('$x'), r = num.tryParse('$y');
        final order = l != null && r != null ? l.compareTo(r) : '$x'.compareTo('$y');
        return ascending ? order : -order;
      });
    }
    Widget cell(int i, dynamic value, bool header) {
      final alignment = i < align.length
          ? align[i]
          : value is num
          ? 'right'
          : 'left';
      final text = Text(
        '${value ?? '—'}',
        textAlign: alignment == 'right'
            ? TextAlign.right
            : alignment == 'center'
            ? TextAlign.center
            : TextAlign.left,
        style: TextStyle(
          fontSize: 14,
          height: 1.4,
          color: header ? p.text : p.text.withValues(alpha: .9),
          fontWeight: header ? FontWeight.w600 : FontWeight.w400,
        ),
      );
      const padding = EdgeInsets.symmetric(horizontal: 9, vertical: 10);
      if (!header) return Padding(padding: padding, child: text);
      return InkWell(
        onTap: () => _order(i),
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              Expanded(child: text),
              Icon(
                i != sort
                    ? Icons.unfold_more
                    : ascending
                    ? Icons.arrow_upward
                    : Icons.arrow_downward,
                size: 15,
                color: i == sort ? p.link : p.textMuted,
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, bounds) {
        final minWidth =
            MediaQuery.textScalerOf(context).scale(14) * (defaultTargetPlatform == TargetPlatform.macOS ? 6 : 7) * columns.length;
        return SoftCard(
          radius: 14,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            primary: false,
            child: SizedBox(
              width: math.max(bounds.maxWidth, minWidth),
              child: Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                border: TableBorder(horizontalInside: BorderSide(color: p.line)),
                children: [
                  TableRow(
                    decoration: BoxDecoration(color: p.inputFill),
                    children: [for (final (i, name) in columns.indexed) cell(i, name, true)],
                  ),
                  for (final row in rows) TableRow(children: [for (final (i, v) in row.indexed) cell(i, v, false)]),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart(this.block);
  final Json block;
  @override
  Widget build(BuildContext context) {
    final labels = List<String>.from(block['labels']);
    final values = List<num>.from(block['values']);
    final unit = block['unit'] ?? '';
    final p = context.palette;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          if (block['title'] case final String title) Text(title, style: Theme.of(context).textTheme.titleMedium),
          LayoutBuilder(
            builder: (context, bounds) {
              final width = math.max(bounds.maxWidth / labels.length, MediaQuery.textScalerOf(context).scale(13) * 5.2);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                primary: false,
                child: Column(
                  children: [
                    CustomPaint(
                      size: Size(width * labels.length, 112),
                      painter: _Plot(values, block['type'] == 'line_chart', p.accent, p.line),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, label) in labels.indexed)
                          SizedBox(
                            width: width,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: Column(
                                children: [
                                  Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 13, color: p.textMuted),
                                  ),
                                  Text(
                                    '${values[i]}$unit',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 14, color: p.text, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Plot extends CustomPainter {
  _Plot(this.values, this.line, this.accent, this.grid);
  final List<num> values;
  final bool line;
  final Color accent, grid;
  @override
  void paint(Canvas canvas, Size size) {
    final min = math.min(0, values.reduce(math.min)).toDouble();
    final max = math.max(0, values.reduce(math.max)).toDouble();
    final span = max == min ? 1.0 : max - min;
    final step = size.width / values.length;
    double y(num v) => 6 + (size.height - 12) * (max - v) / span;
    final base = y(0);
    final paint = Paint()..color = grid;
    for (final h in {6.0, size.height / 2, size.height - 6, base}) {
      canvas.drawLine(Offset(0, h), Offset(size.width, h), paint);
    }
    paint
      ..color = accent
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    Offset? last;
    for (final (i, value) in values.indexed) {
      final point = Offset((i + .5) * step, y(value));
      if (line) {
        if (last != null) canvas.drawLine(last, point, paint);
        canvas.drawCircle(point, 4, paint);
        last = point;
      } else {
        final half = math.min(step * .28, 24.0);
        final bar = Rect.fromPoints(Offset(point.dx - half, base), Offset(point.dx + half, point.dy));
        canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(5)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Plot old) => line != old.line || accent != old.accent || grid != old.grid || !listEquals(values, old.values);
}

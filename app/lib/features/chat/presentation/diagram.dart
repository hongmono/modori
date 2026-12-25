import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';

/// Boxes and the arrows between them. The sender only names them: the places
/// are worked out here, from top to bottom, for the width there is.
class Diagram extends StatelessWidget {
  const Diagram(this.block, {super.key});
  final Json block;

  @override
  Widget build(BuildContext context) {
    final graph = _Graph(block);
    final p = context.palette, theme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final bold = MediaQuery.boldTextOf(context) ? const TextStyle(fontWeight: FontWeight.bold) : null;
    final base = DefaultTextStyle.of(context).style;
    final name = base.merge(theme.bodyMedium).merge(const TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600)).merge(bold);
    final small = base.merge(theme.bodySmall).merge(TextStyle(fontSize: 12.5, height: 1.35, color: p.textMuted)).merge(bold);
    final title = block['title'];

    Size measure(String text, TextStyle style, double width) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        textScaler: scaler,
      )..layout(maxWidth: width);
      final size = Size(painter.width.ceilToDouble() + 1, painter.height.ceilToDouble());
      painter.dispose();
      return size;
    }

    /// No narrower than its longest word, so words stay whole where they can.
    Size fit(String text, TextStyle style, double width) {
      if (text.isEmpty) return Size.zero;
      final word = text.split(RegExp(r'\s+')).map((w) => measure(w, style, double.infinity).width).reduce(math.max);
      return measure(text, style, math.max(width, math.min(word, scaler.scale(180))));
    }

    return Semantics(
      container: true,
      label: '${block['fallback'] ?? graph.words}',
      excludeSemantics: true,
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (title is String && title.isNotEmpty) Text(title, style: theme.titleMedium),
            LayoutBuilder(
              builder: (context, bounds) {
                _Plan at(double width) => _Plan(
                    graph,
                  [for (final n in graph.nodes) (fit(n.label, name, scaler.scale(width)), fit(n.note, small, scaler.scale(width)))],
                    [for (final e in graph.edges) fit(e.label, small, scaler.scale(math.min(width, 120)))],
                    bounds.maxWidth,
                  );
                // Narrower boxes only help when everything fits then. Otherwise the card scrolls.
                final wide = at(176);
                var plan = wide;
                for (final width in const [136.0, 108.0, 84.0, 64.0]) {
                  if (plan.size.width <= bounds.maxWidth) break;
                  plan = at(width);
                }
                if (plan.size.width > bounds.maxWidth) plan = wide;
                final left = math.max(0.0, (bounds.maxWidth - plan.size.width) / 2);
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  primary: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: left),
                    child: SizedBox.fromSize(
                      size: plan.size,
                      child: Stack(
                        children: [
                          Positioned.fill(child: CustomPaint(painter: _Arrows(plan, p.textMuted))),
                          for (final (i, e) in graph.edges.indexed)
                            if (plan.labels[i] case final Rect at)
                              Positioned.fromRect(
                                rect: at,
                                child: ColoredBox(
                                  color: p.card,
                                  child: Center(child: Text(e.label, textAlign: TextAlign.center, style: small)),
                                ),
                              ),
                          for (final (i, n) in graph.nodes.indexed)
                            Positioned.fromRect(
                              rect: plan.boxes[i],
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: p.inputFill, borderRadius: BorderRadius.circular(12)),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(n.label, textAlign: TextAlign.center, style: name),
                                    if (n.note.isNotEmpty) Text(n.note, textAlign: TextAlign.center, style: small),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

typedef _Node = ({String label, String note});

/// [back] arrows close a circle. They are laid out upside down.
typedef _Edge = ({int from, int to, String label, bool back});

/// What the block says, without anything that cannot be drawn. The hub checks
/// messages, but a screen's values can be anything.
class _Graph {
  _Graph(Json block) {
    String text(Object? v) => v == null ? '' : '$v'.trim();
    final ids = <String, int>{};
    for (final n in _maps(block['nodes']).take(30)) {
      final id = text(n['id']), label = text(n['label']);
      if (id.isEmpty || ids.containsKey(id)) continue;
      ids[id] = nodes.length;
      nodes.add((label: label.isEmpty ? id : label, note: text(n['note'])));
    }
    final seen = <(int, int)>{};
    final found = <_Edge>[];
    for (final e in _maps(block['edges']).take(60)) {
      final from = ids[text(e['from'])], to = ids[text(e['to'])];
      if (from == null || to == null || from == to || !seen.add((from, to))) continue;
      found.add((from: from, to: to, label: text(e['label']), back: false));
    }
    // Walk along the arrows. One that leads back to where the walk came from closes a circle.
    final state = List.filled(nodes.length, 0);
    final back = <int>{};
    void walk(int at) {
      state[at] = 1;
      for (final (i, e) in found.indexed) {
        if (e.from != at) continue;
        if (state[e.to] == 1) back.add(i);
        if (state[e.to] == 0) walk(e.to);
      }
      state[at] = 2;
    }

    final entered = {for (final e in found) e.to};
    for (var i = 0; i < nodes.length; i++) {
      if (!entered.contains(i)) walk(i);
    }
    for (var i = 0; i < nodes.length; i++) {
      if (state[i] == 0) walk(i);
    }
    edges.addAll([for (final (i, e) in found.indexed) (from: e.from, to: e.to, label: e.label, back: back.contains(i))]);
  }

  static Iterable<Map> _maps(Object? list) => list is List ? list.whereType<Map>() : const [];

  final nodes = <_Node>[];
  final edges = <_Edge>[];

  String get words => [
    for (final n in nodes) n.note.isEmpty ? n.label : '${n.label} (${n.note})',
    for (final e in edges) '${nodes[e.from].label} → ${nodes[e.to].label}${e.label.isEmpty ? '' : ': ${e.label}'}',
  ].join('\n');
}

/// A box, or a place an arrow passes in a row: free, or with its words.
class _Cell {
  _Cell(this.row, this.size);
  final int row;
  final Size size;
  final up = <_Cell>[], down = <_Cell>[];
  double x = 0;
  int order = 0;

  bool get box => row.isEven && size.height > 0;
}

/// Rows of boxes with a row for the words of arrows between each two.
class _Plan {
  _Plan(_Graph graph, List<(Size, Size)> texts, List<Size> words, double room) {
    final rows = _rows(graph);
    final cells = [
      for (final (i, (name, note)) in texts.indexed)
        _Cell(rows[i] * 2, Size(math.max(56, math.max(name.width, note.width) + 24), name.height + note.height + 18)),
    ];
    final layers = List.generate(rows.fold(0, math.max) * 2 + 1, (_) => <_Cell>[]);
    for (final c in cells) {
      layers[c.row].add(c);
    }
    // The cells of each arrow from its upper box to its lower one.
    final chains = <List<_Cell>>[];
    for (final (i, e) in graph.edges.indexed) {
      final top = cells[e.back ? e.to : e.from], bottom = cells[e.back ? e.from : e.to];
      final chain = [top];
      for (var row = top.row + 1; row < bottom.row; row++) {
        final named = row == top.row + 1 && e.label.isNotEmpty;
        final cell = _Cell(row, named ? Size(words[i].width + 8, words[i].height + 2) : const Size(4, 0));
        layers[row].add(cell);
        chain.add(cell);
      }
      chain.add(bottom);
      for (var k = 1; k < chain.length; k++) {
        chain[k - 1].down.add(chain[k]);
        chain[k].up.add(chain[k - 1]);
      }
      chains.add(chain);
    }
    _order(layers);
    _place(layers, room);

    final tops = <double>[], heights = <double>[];
    var y = 0.0;
    for (final layer in layers) {
      if (tops.isNotEmpty) y += _gap;
      tops.add(y);
      heights.add(layer.fold(0.0, (v, c) => math.max(v, c.size.height)));
      y += heights.last;
    }
    if (cells.isEmpty) return;
    // Nothing is drawn at the places in a row without words.
    final drawn = layers.expand((l) => l).where((c) => heights[c.row] > 0);
    final left = drawn.fold(double.infinity, (v, c) => math.min(v, c.x - c.size.width / 2));
    final right = drawn.fold(double.negativeInfinity, (v, c) => math.max(v, c.x + c.size.width / 2));
    size = Size(right - left, y);
    Rect rect(_Cell c) => Rect.fromCenter(
      center: Offset(c.x - left, tops[c.row] + heights[c.row] / 2),
      width: c.size.width,
      height: c.size.height,
    );
    boxes = [for (final c in cells) rect(c)];

    // Arrows at the same side of a box stand apart, in the order of where they go.
    double port(_Cell box, List<_Cell> side, _Cell next) {
      final sorted = [...side]..sort((a, b) => a.x.compareTo(b.x));
      final step = math.min(18.0, (box.size.width - 24) / side.length);
      return box.x - left + (sorted.indexOf(next) - (side.length - 1) / 2) * step;
    }

    for (final (i, chain) in chains.indexed) {
      labels.add(graph.edges[i].label.isEmpty ? null : rect(chain[1]));
      final top = chain.first, bottom = chain.last;
      final points = [Offset(port(top, top.down, chain[1]), rect(top).bottom)];
      for (final c in chain.skip(1).take(chain.length - 2)) {
        if (heights[c.row] == 0) continue;
        points
          ..add(Offset(c.x - left, tops[c.row]))
          ..add(Offset(c.x - left, tops[c.row] + heights[c.row]));
      }
      points.add(Offset(port(bottom, bottom.up, chain[chain.length - 2]), rect(bottom).top));
      // An arrow that is nearly straight is drawn straight.
      final last = points.length - 1;
      if ((points[0].dx - points[1].dx).abs() < 5) points[0] = Offset(points[1].dx, points[0].dy);
      if ((points[last].dx - points[last - 1].dx).abs() < 5) points[last] = Offset(points[last - 1].dx, points[last].dy);
      lines.add((points: points, back: graph.edges[i].back));
    }
  }

  static const _gap = 20.0, _apart = 14.0;
  Size size = Size.zero;
  List<Rect> boxes = const [];
  final labels = <Rect?>[];
  final lines = <({List<Offset> points, bool back})>[];

  /// The row of each box: below everything that leads to it.
  static List<int> _rows(_Graph graph) {
    final rows = List.filled(graph.nodes.length, 0);
    final edges = [for (final e in graph.edges) e.back ? (e.to, e.from) : (e.from, e.to)];
    for (var pass = 0; pass < rows.length; pass++) {
      for (final (a, b) in edges) {
        rows[b] = math.max(rows[b], rows[a] + 1);
      }
    }
    // A box nothing leads to stands right above the first it leads to.
    for (var i = 0; i < rows.length; i++) {
      final next = [
        for (final (a, b) in edges)
          if (a == i) rows[b],
      ];
      if (next.isNotEmpty && !edges.any((e) => e.$2 == i)) rows[i] = next.reduce(math.min) - 1;
    }
    // Boxes without arrows follow below, three in a row.
    final alone = [
      for (var i = 0; i < rows.length; i++)
        if (!edges.any((e) => e.$1 == i || e.$2 == i)) i,
    ];
    final first = edges.isEmpty ? 0 : rows.reduce(math.max) + 1;
    for (final (k, i) in alone.indexed) {
      rows[i] = first + k ~/ 3;
    }
    return rows;
  }

  /// Sorts each row by what it is connected to and keeps the order with the fewest crossings.
  static void _order(List<List<_Cell>> layers) {
    void number(List<_Cell> layer) {
      for (final (i, c) in layer.indexed) {
        c.order = i;
      }
    }

    int crossings() {
      var n = 0;
      for (final layer in layers) {
        final lines = [
          for (final c in layer)
            for (final d in c.down) (c.order, d.order),
        ];
        for (var i = 0; i < lines.length; i++) {
          for (var k = i + 1; k < lines.length; k++) {
            if ((lines[i].$1 - lines[k].$1) * (lines[i].$2 - lines[k].$2) < 0) n++;
          }
        }
      }
      return n;
    }

    layers.forEach(number);
    var best = [for (final l in layers) [...l]], fewest = crossings();
    for (var pass = 0; pass < 8 && fewest > 0; pass++) {
      final down = pass.isEven;
      for (final layer in down ? layers : layers.reversed) {
        double wish(_Cell c) {
          final near = down ? c.up : c.down;
          return near.isEmpty ? c.order.toDouble() : near.fold(0, (v, n) => v + n.order) / near.length;
        }

        final wishes = {for (final c in layer) c: wish(c)};
        layer.sort((a, b) {
          final by = wishes[a]!.compareTo(wishes[b]!);
          return by == 0 ? a.order - b.order : by;
        });
        number(layer);
      }
      final now = crossings();
      if (now < fewest) {
        fewest = now;
        best = [for (final l in layers) [...l]];
      }
    }
    for (final (i, l) in best.indexed) {
      layers[i]
        ..clear()
        ..addAll(l);
    }
  }

  /// Moves each cell towards the middle of its neighbours, within [room] where the row fits.
  static void _place(List<List<_Cell>> layers, double room) {
    double apart(_Cell a, _Cell b) => (a.size.width + b.size.width) / 2 + _apart;
    for (final pass in Iterable<int>.generate(13)) {
      for (final layer in pass.isEven ? layers : layers.reversed) {
        if (layer.isEmpty) continue;
        final full = layer.fold(-_apart, (v, c) => v + c.size.width + _apart);
        final half = math.max(full, room) / 2;
        final low = <double>[-half + layer.first.size.width / 2];
        for (var i = 1; i < layer.length; i++) {
          low.add(low.last + apart(layer[i - 1], layer[i]));
        }
        final slack = half * 2 - full;
        final wishes = [
          for (final (i, c) in layer.indexed)
            () {
              if (pass == 0) return low[i] + slack / 2;
              final near = pass.isEven ? c.up : c.down;
              // The long part of an arrow, between two boxes it passes, is worth keeping straight.
              double weight(_Cell n) => c.box || n.box ? 1 : 8;
              final total = near.fold(0.0, (v, n) => v + weight(n));
              final wish = near.isEmpty ? c.x : near.fold(0.0, (v, n) => v + n.x * weight(n)) / total;
              return wish.clamp(low[i], low[i] + slack);
            }(),
        ];
        // Pushed apart once to the right and once to the left; the middle keeps both distances.
        final a = [...wishes], b = [...wishes];
        for (var i = 1; i < layer.length; i++) {
          a[i] = math.max(a[i], a[i - 1] + apart(layer[i - 1], layer[i]));
        }
        for (var i = layer.length - 2; i >= 0; i--) {
          b[i] = math.min(b[i], b[i + 1] - apart(layer[i], layer[i + 1]));
        }
        for (final (i, c) in layer.indexed) {
          c.x = (a[i] + b[i]) / 2;
        }
      }
    }
  }
}

class _Arrows extends CustomPainter {
  _Arrows(this.plan, this.color);
  final _Plan plan;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const head = 7.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    for (final (:points, :back) in plan.lines) {
      // The line ends inside the head, which touches the box.
      final from = back ? points.first + const Offset(0, head) : points.first;
      final to = back ? points.last : points.last - const Offset(0, head);
      final at = [from, ...points.sublist(1, points.length - 1), to];
      final path = Path()..moveTo(from.dx, from.dy);
      for (var i = 1; i < at.length; i++) {
        final a = at[i - 1], b = at[i], bend = (b.dy - a.dy) / 2;
        path.cubicTo(a.dx, a.dy + bend, b.dx, b.dy - bend, b.dx, b.dy);
      }
      canvas.drawPath(path, stroke);
      final tip = back ? points.first : points.last, base = tip.dy + (back ? head : -head);
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(tip.dx - 4.5, base)
          ..lineTo(tip.dx + 4.5, base)
          ..close(),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_Arrows old) => old.plan != plan || old.color != color;
}

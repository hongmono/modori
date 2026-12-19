import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/data/widget_feed.dart';
import 'package:modori/features/chat/domain/conversations.dart';

/// Event times: an ISO instant with an offset, or a plain date for an all-day event.
/// The same rules as the Android home screen.
abstract final class WidgetTime {
  static final _instant = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d.*(Z|[+-]\d\d:\d\d)$');
  static final _date = RegExp(r'^\d{4}-\d\d-\d\d$');

  static ({DateTime at, bool allDay})? parse(String text) {
    if (_date.hasMatch(text)) {
      final at = DateTime.tryParse(text);
      return at == null ? null : (at: at, allDay: true);
    }
    if (!_instant.hasMatch(text)) return null;
    final at = DateTime.tryParse(text)?.toLocal();
    return at == null ? null : (at: at, allDay: false);
  }

  static DateTime day(DateTime at, int add) => DateTime(at.year, at.month, at.day + add);
  static DateTime tomorrow(DateTime now) => day(now, 1);

  /// A row disappears at its end, its start when no end is given, or the end of an all-day date.
  static DateTime? end(Json row) {
    final end = parse(_text(row, 'end'));
    if (end != null) return end.at;
    final start = parse(_text(row, 'start'));
    if (start == null) return null;
    return start.allDay ? day(start.at, 1) : start.at;
  }

  static bool today(Json row, DateTime now) {
    final start = parse(_text(row, 'start'));
    return start == null || start.at.isBefore(tomorrow(now));
  }

  /// The nearest event with a clock time that has not started.
  static (Json, DateTime)? next(Iterable<Json> rows, DateTime now) {
    (Json, DateTime)? best;
    for (final row in rows) {
      final start = parse(_text(row, 'start'));
      if (start == null || start.allDay || !start.at.isAfter(now)) continue;
      if (best == null || start.at.isBefore(best.$2)) best = (row, start.at);
    }
    return best;
  }

  static String label(Json row, DateTime now) {
    final start = parse(_text(row, 'start'));
    if (start == null) return '';
    if (start.allDay) return '종일';
    final sameDay = !start.at.isBefore(day(now, 0)) && start.at.isBefore(tomorrow(now));
    return sameDay ? clock(start.at) : '${start.at.month}/${start.at.day} ${clock(start.at)}';
  }

  static String clock(DateTime at) => '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

  /// Minutes in the last hour, ten-minute steps before that and days beyond one.
  static String left(DateTime at, DateTime now) {
    final minutes = (at.difference(now).inMilliseconds + 59999) ~/ 60000;
    if (minutes <= 1) return '곧';
    if (minutes < 60) return '$minutes분 뒤';
    if (minutes < 1440) {
      final up = (minutes + 9) ~/ 10 * 10;
      return '${up ~/ 60}시간${up % 60 == 0 ? '' : ' ${up % 60}분'} 뒤';
    }
    final days = (day(at, 0).difference(day(now, 0)).inMilliseconds + 43200000) ~/ 86400000;
    return '$days일 뒤';
  }
}

String _text(Json node, String key) => node[key] == null ? '' : '${node[key]}';

/// The colors of the Android widget resources, for the card and for light text over a photo.
@immutable
class WidgetLook {
  const WidgetLook({
    required this.card,
    required this.text,
    required this.muted,
    required this.accent,
    required this.line,
    required this.off,
    required this.on,
    required this.onIcon,
    required this.onWord,
    required this.danger,
    required this.action,
    required this.onAction,
    required this.backing,
    this.shadow = false,
  });
  final Color card, text, muted, accent, line, off, on, onIcon, onWord, danger, action, onAction, backing;

  /// Light text over a photo carries a shadow.
  final bool shadow;

  static const day = WidgetLook(
    card: Color(0xFFFCFAF7),
    text: Color(0xFF141414),
    muted: Color(0xFF6B6862),
    accent: Color(0xFFD97757),
    line: Color(0xFFE5E2DC),
    off: Color(0xFFEFEDE9),
    on: Color(0xFFFFE388),
    onIcon: Color(0xFF141414),
    onWord: Color(0xFFD97757),
    danger: Color(0xFFC0453A),
    action: Color(0xFF141414),
    onAction: Color(0xFFFFFFFF),
    backing: Color(0x80FFFFFF),
  );
  static const night = WidgetLook(
    card: Color(0xFF151515),
    text: Color(0xFFF0EFEC),
    muted: Color(0xFF96958D),
    accent: Color(0xFFD97757),
    line: Color(0xFF292929),
    off: Color(0xFF242424),
    on: Color(0xFFF6D56E),
    onIcon: Color(0xFF141414),
    onWord: Color(0xFF96958D),
    danger: Color(0xFFE57367),
    action: Color(0xFFF0EFEC),
    onAction: Color(0xFF0B0B0B),
    backing: Color(0x59000000),
  );
  static const over = WidgetLook(
    card: Color(0xFF151515),
    text: Color(0xFFFFFFFF),
    muted: Color(0xE6FFFFFF),
    accent: Color(0xFFFFFFFF),
    line: Color(0x4DFFFFFF),
    off: Color(0x73141414),
    on: Color(0xFFFFE388),
    onIcon: Color(0xFF141414),
    onWord: Color(0xE6FFFFFF),
    danger: Color(0xFFFFD0C9),
    action: Color(0xFF141414),
    onAction: Color(0xFFFFFFFF),
    backing: Color(0x59000000),
    shadow: true,
  );

  /// `text` is auto, light or dark. Over a photo the quieter colors would be too faint.
  static WidgetLook of(Json style, {required bool dark}) {
    final tone = '${style['text'] ?? 'auto'}';
    if (tone == 'light') return over;
    if (tone == 'dark') return _copy(day, muted: const Color(0xFF5A5751));
    final base = dark ? night : day;
    final background = (style['background'] as num?)?.toInt() ?? 100;
    return background < 100 ? _copy(base, muted: base.text, onWord: base.text) : base;
  }

  static WidgetLook _copy(WidgetLook l, {Color? muted, Color? onWord}) => WidgetLook(
    card: l.card,
    text: l.text,
    muted: muted ?? l.muted,
    accent: l.accent,
    line: l.line,
    off: l.off,
    on: l.on,
    onIcon: l.onIcon,
    onWord: onWord ?? l.onWord,
    danger: l.danger,
    action: l.action,
    onAction: l.onAction,
    backing: l.backing,
    shadow: l.shadow,
  );
}

/// What a control shows: idle, pending or failed.
typedef ControlState = String Function(Json node);
typedef WidgetPress = void Function(Json node, String action);

/// Draws one widget from the hub's feed at a fixed size, like the Android home screen.
class HubWidgetView extends StatelessWidget {
  const HubWidgetView({
    super.key,
    required this.widget,
    required this.size,
    required this.now,
    this.picture,
    this.note,
    this.state,
    this.onPress,
    this.radius = 24,
  });
  final Json widget;
  final Size size;
  final DateTime now;
  final ImageProvider? picture;
  final String? note;
  final ControlState? state;
  final WidgetPress? onPress;
  final double radius;

  static const backed = {'Heading', 'Text', 'KeyValue', 'Progress', 'List', 'Countdown'};
  static const row = 32.0;
  static const minClock = 14.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = (widget['style'] as Map?)?.cast<String, dynamic>() ?? const {};
    final look = WidgetLook.of(style, dark: dark);
    final background = ((style['background'] as num?)?.toInt() ?? 100).clamp(0, 100);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(.85, 2.0);
    final layout = _Layout(this, look, scale, style['backing'] == true, context);
    final space = size.height - (note == null ? 0 : 10 + 16 * scale);
    final nodes = layout.nodes;
    final first = nodes['${widget['root'] ?? 'root'}'];
    final Widget content = first == null
        ? const SizedBox()
        : first['component'] == 'Canvas'
        ? layout.canvas(first, space)
        : layout.body(first, space);
    final edge = dark ? const Color(0xFF292929) : const Color(0xFFE5E2DC);
    return Semantics(
      container: true,
      label: '${widget['title'] ?? ''}',
      child: Container(
        width: size.width,
        height: size.height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          // Without a wallpaper, a see-through widget shows the same stand-in photo as the widget list.
          gradient: background < 100
              ? const LinearGradient(begin: Alignment.bottomLeft, end: Alignment.topRight, colors: [Color(0xFF8C97AD), Color(0xFF59637A)])
              : null,
        ),
        foregroundDecoration: background == 100
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: edge),
              )
            : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: look.card.withValues(alpha: background / 100)),
            if (picture case final image?) Image(image: image, fit: BoxFit.fill, gaplessPlayback: true, excludeFromSemantics: true),
            Column(
              children: [
                SizedBox(height: space, child: content),
                if (note case final note?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: layout.say(note, 12, look.muted, align: TextAlign.center),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Layout {
  _Layout(this.view, this.look, this.scale, this.backing, this.context)
    : nodes = {
        for (final c in (view.widget['components'] as List? ?? const []).whereType<Map>()) '${c['id']}': c.cast<String, dynamic>(),
      };
  final HubWidgetView view;
  final WidgetLook look;
  final double scale;
  final bool backing;
  final BuildContext context;
  final Map<String, Json> nodes;
  late double width = view.size.width, height = view.size.height;
  DateTime get now => view.now;

  /// Small sizes put a toggle's words beside its icon and use a smaller countdown.
  bool tight = false;

  bool fits(Json node) {
    final w = node['when'];
    if (w is! Map) return true;
    num at(String k, num or) => w[k] is num ? w[k] as num : or;
    return width >= at('minWidth', 0) && width <= at('maxWidth', 9999) && height >= at('minHeight', 0) && height <= at('maxHeight', 9999);
  }

  List<Json> items(Json node) => [for (final i in node['items'] is List ? node['items'] as List : const []) if (i is Map) i.cast<String, dynamic>()];

  List<Json> children(Json node) => [
    for (final id in node['children'] is List ? node['children'] as List : const [])
      if (nodes['$id'] case final child? when fits(child))
        // Without words for an empty list, a list that has nothing left takes no space.
        if (!(child['component'] == 'List' && _text(child, 'empty').isEmpty && child.containsKey('skip') && rows(child).isEmpty)) child,
  ];

  String kind(Json n) => '${n['component']}';
  double padding(Json n) => backing && HubWidgetView.backed.contains(kind(n)) ? 16 : 0;
  bool beside(List<Json> list, double width) => width >= list.length * (tight ? 96 : 60);
  double size(Json n, String key, num or) => (n[key] is num ? n[key] as num : or).toDouble();

  double cost(Json node, double width) =>
      padding(node) +
      switch (kind(node)) {
        'Column' => children(node).fold(0.0, (sum, c) => sum + cost(c, width)),
        'Row' => () {
          final list = children(node);
          final each = [for (final c in list) cost(c, width / math.max(list.length, 1))];
          if (each.isEmpty) return 0.0;
          return beside(list, width) ? each.reduce(math.max) : each.reduce((a, b) => a + b);
        }(),
        'Heading' => 6 + 17 * scale * size(node, 'size', 13) / 13,
        'KeyValue' => 8 + 20 * scale,
        'Progress' => 20 + 18 * scale,
        'Countdown' =>
          (tight ? 28 : 35) * scale * size(node, 'size', 28) / 28 +
              (_text(node, 'label').isEmpty ? 0 : 17 * scale) +
              (stacked(node, width) ? 21 * scale : 0) +
              (tight ? 0 : 15),
        'Toggle' =>
          node['look'] == 'area'
              ? 24
              : (tight ? math.max(48.0, 35 * scale) : 62 + 35 * scale) + (wraps(node, width) ? 16 * scale : 0),
        'Button' => node['look'] == 'area' ? 24 : 50,
        'List' => HubWidgetView.row * scale,
        _ => 4 + 20 * scale * size(node, 'size', 15) / 15,
      };

  String state(Json node) => view.state?.call(node) ?? '${node['state'] ?? 'idle'}';
  bool wraps(Json node, double width) => node['enabled'] != false && width - (tight ? 48 : 0) < 90 * scale && state(node) == 'failed';

  /// The event goes below the time left when there is no room for both side by side.
  bool stacked(Json node, double width) {
    if (!node.containsKey('items')) return false;
    final next = upcoming(node);
    if (next == null) return width < 240;
    return width < 240 || measure(WidgetTime.left(next.$2, now), HubWidgetView.minClock + 4) > width - besideEvent(next.$1);
  }

  double besideEvent(Json event) => 16 + measure(WidgetTime.label(event, now), 14) + math.min(measure(_text(event, 'title'), 16), 150);

  double measure(String text, double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.copyWith(fontSize: size, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
    )..layout();
    final width = painter.width * 1.06;
    painter.dispose();
    return width;
  }

  /// Uses the small look first, then leaves out titles and extras that do not fit.
  List<Json> select(List<Json> all, double width, double height) {
    final shown = List.of(all);
    double total() => shown.fold(0.0, (sum, n) => sum + cost(n, width));
    if (total() > height) tight = true;
    while (total() > height && shown.length > 1) {
      final extra =
          shown.where((n) => kind(n) == 'Heading' || kind(n) == 'Text').firstOrNull ??
          shown.where((n) => const {'List', 'KeyValue', 'Progress'}.contains(kind(n))).lastOrNull;
      if (extra == null) break;
      shown.remove(extra);
    }
    return shown;
  }

  Widget body(Json first, double space) {
    final all = kind(first) == 'Column' ? children(first) : [first];
    final inner = width - 32;
    final shown = select(all, inner, space - 24);
    // A title stays at the top. Buttons sit in the middle of the rest and a list starts right below.
    final title = shown.length > 1 && kind(shown.first) == 'Heading' ? shown.first : null;
    final rest = title == null ? shown : shown.skip(1).toList();
    final top = title != null && rest.any((n) => kind(n) == 'List' || kind(n) == 'Countdown');
    final left = space - 24 - (title == null ? 0 : cost(title, inner));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...views(title, inner, 0),
          Expanded(child: _fill(column(rest, inner, left), top ? Alignment.topCenter : Alignment.center)),
        ],
      ),
    );
  }

  Widget canvas(Json first, double space) => Stack(
    children: [
      for (final child in children(first))
        if (child['box'] case final List box when box.length == 4)
          () {
            double at(int i) => (box[i] is num ? (box[i] as num).toDouble() : 0) / 100;
            final (w, h) = (width * at(2), space * at(3));
            tight = false;
            return Positioned(
              left: width * at(0),
              top: space * at(1),
              width: w,
              height: h,
              child: _fill(column(select([child], w, h), w, h), Alignment.center),
            );
          }(),
    ],
  );

  /// Content that does not fit is cut off at the edge, never reported as an overflow.
  Widget _fill(List<Widget> children, Alignment alignment) => ClipRect(
    child: OverflowBox(
      minHeight: 0,
      maxHeight: double.infinity,
      alignment: alignment,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );

  /// Lists take the space that is left.
  List<Widget> column(List<Json> shown, double width, double height) {
    final total = shown.fold(0.0, (sum, n) => sum + cost(n, width));
    final lists = shown.where((n) => kind(n) == 'List').length;
    final spare = math.max(height - total, 0) / math.max(lists, 1);
    return [
      for (final (i, node) in shown.indexed)
        () {
          final space = cost(node, width) - padding(node) + (kind(node) == 'List' ? spare : 0);
          final parts = kind(node) == 'Countdown' ? [countdown(node, width, i < shown.length - 1 && !tight)] : views(node, width, space);
          if (!backing || !HubWidgetView.backed.contains(kind(node))) return parts;
          return [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: look.backing, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts),
            ),
          ];
        }(),
    ].expand((w) => w).toList();
  }

  Widget say(String text, double size, Color color, {FontWeight? weight, TextAlign? align, int lines = 1, Json? node}) {
    var c = color;
    var s = size;
    if (node != null) {
      if (node['size'] is num) s = (node['size'] as num).toDouble();
      if (node['color'] case final String hex when hex.length == 7) c = Color(int.tryParse('FF${hex.substring(1)}', radix: 16) ?? c.toARGB32());
      align = switch (node['align']) {
        'center' => TextAlign.center,
        'end' => TextAlign.end,
        _ => align,
      };
    }
    return Text(
      text,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        fontSize: s,
        color: c,
        fontWeight: weight,
        height: 1.25,
        shadows: look.shadow ? const [Shadow(color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 2))] : null,
      ),
    );
  }

  List<Widget> views(Json node, double width, double space) => switch (kind(node)) {
    'Column' => column(children(node), width, space),
    'Row' => () {
      final list = children(node);
      // Buttons stay side by side when stacking them would cut one off.
      if (!beside(list, width) && list.fold(0.0, (sum, c) => sum + cost(c, width)) <= space) return column(list, width, space);
      return <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final child in list)
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: column([child], width / list.length, space),
                ),
              ),
          ],
        ),
      ];
    }(),
    'Heading' => [
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: say(_text(node, 'text'), 13, look.muted, weight: FontWeight.w500, node: node),
      ),
    ],
    'Text' => [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: say(_text(node, 'text'), 15, look.text, weight: look.shadow ? FontWeight.w500 : null, node: node),
      ),
    ],
    'KeyValue' => [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: say(_text(node, 'key'), 14, look.muted)),
            const SizedBox(width: 8),
            Flexible(child: say(_text(node, 'value'), 15, look.text, weight: FontWeight.w500, align: TextAlign.end)),
          ],
        ),
      ),
    ],
    'Progress' => () {
      final value = (node['value'] is num ? (node['value'] as num).toDouble() : double.tryParse(_text(node, 'value')) ?? 0).clamp(0, 100);
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: say(_text(node, 'label'), 13, look.muted)),
                  say('${value.toInt()}%', 13, look.text, weight: FontWeight.w500),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: value / 100, minHeight: 6, color: look.accent, backgroundColor: look.line),
              ),
            ],
          ),
        ),
      ];
    }(),
    'List' => list(node, width, space),
    'Countdown' => [countdown(node, width, false)],
    'Toggle' => [toggle(node, width)],
    'Button' => [button(node)],
    _ => const <Widget>[],
  };

  List<Json> rows(Json node) {
    final today = node['day'] == 'today';
    final coming = [
      for (final row in items(node))
        if ((WidgetTime.end(row)?.isAfter(now) ?? true) && (!today || WidgetTime.today(row, now))) row,
    ];
    DateTime at(Json r) => WidgetTime.parse(_text(r, 'start'))?.at ?? DateTime(9999);
    _stableSort(coming, compare: (a, b) => at(a).compareTo(at(b)));
    // The event already shown by a countdown does not appear twice.
    final next = node['skip'] == 'next' ? WidgetTime.next(coming, now)?.$1 : null;
    return [for (final r in coming) if (!identical(r, next)) r];
  }

  List<Widget> list(Json node, double width, double space) {
    final shown = rows(node);
    if (shown.isEmpty) {
      return [say(_text(node, 'empty').isEmpty ? '표시할 내용이 없어요' : _text(node, 'empty'), 15, look.muted, lines: 3)];
    }
    final wanted = math.min(shown.length, node['max'] is num ? (node['max'] as num).toInt() : 20);
    final roomy = wanted * 44 * scale <= space;
    final count = roomy ? wanted : math.min(math.max((space / (HubWidgetView.row * scale)).floor(), 1), wanted);
    return [
      for (final row in shown.take(count))
        SizedBox(
          height: (roomy ? 44 : HubWidgetView.row) * scale,
          child: Row(
            children: [
              if (WidgetTime.label(row, now) case final time when time.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 56),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: say(time, 14, look.muted),
                  ),
                ),
              Expanded(child: say(_text(row, 'title'), 15, look.text)),
              if (width >= 240 && _text(row, 'detail').isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: say(_text(row, 'detail'), 13, look.muted),
                  ),
                ),
            ],
          ),
        ),
    ];
  }

  (Json, DateTime)? upcoming(Json node) {
    if (node.containsKey('items')) {
      return WidgetTime.next(items(node).where((r) => node['day'] != 'today' || WidgetTime.today(r, now)), now);
    }
    final at = WidgetTime.parse(_text(node, 'value'))?.at;
    return at != null && at.isAfter(now) ? (<String, dynamic>{}, at) : null;
  }

  Widget countdown(Json node, double width, bool divider) {
    final next = upcoming(node);
    if (next == null) return say(_text(node, 'empty').isEmpty ? '—' : _text(node, 'empty'), 15, look.muted, lines: 3);
    final isStacked = stacked(node, width);
    final left = WidgetTime.left(next.$2, now);
    final room = width - (padding(node) > 0 ? 24 : 0) - (isStacked || !node.containsKey('items') ? 0 : besideEvent(next.$1));
    // The time left is never cut off. It gets smaller instead.
    var size = size0(node);
    while (size > HubWidgetView.minClock && measure(left, size) > room) {
      size -= 1;
    }
    final title = _text(next.$1, 'title');
    final time = WidgetTime.label(next.$1, now);
    final clock = say(left, size, look.text, weight: FontWeight.w700, node: {...node, 'size': size});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_text(node, 'label').isNotEmpty) say(_text(node, 'label'), 13, look.muted),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: clock),
            if (!isStacked && title.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: say(time, 14, look.shadow ? look.text : look.accent, weight: FontWeight.w500),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: say(title, 16, look.text, weight: FontWeight.w500),
                ),
              ),
            ],
          ],
        ),
        if (isStacked && title.isNotEmpty) say('$time $title'.trim(), 16, look.text, weight: FontWeight.w500),
        if (divider) Container(height: 1, margin: const EdgeInsets.only(top: 10, bottom: 4), color: look.line),
      ],
    );
  }

  double size0(Json node) {
    final size = node['size'] is num ? (node['size'] as num).toDouble() : 28.0;
    return tight ? size * 20 / 28 : size;
  }

  Widget toggle(Json node, double width) {
    final on = node['value'] == true;
    final current = state(node);
    final words = on ? '켜짐' : '꺼짐';
    final enabled = node['enabled'] != false;
    final detail = current == 'pending'
        ? '바꾸는 중'
        : !enabled
        ? '연결 끊김'
        : current == 'failed'
        ? '바꾸지 못했어요'
        : words;
    final spoken = current == 'failed' && enabled ? '$words, $detail' : detail;
    final action = enabled && current != 'pending' ? node[on ? 'off' : 'on'] as String? : null;
    if (node['look'] == 'area') return area(node, detail == words ? '' : detail, spoken, action);
    final lit = on && enabled;
    final failed = current == 'failed' && enabled;
    final detailColor = failed
        ? look.danger
        : lit && current == 'idle' && !look.shadow
        ? look.onWord
        : look.muted;
    final icon = Container(
      width: tight ? 40 : 52,
      height: tight ? 40 : 52,
      decoration: BoxDecoration(shape: BoxShape.circle, color: lit ? look.on : look.off),
      child: Icon(
        node['icon'] == 'light' ? Icons.lightbulb_outline_rounded : Icons.power_settings_new_rounded,
        size: tight ? 22 : 26,
        color: (lit
                ? look.onIcon
                : look.shadow
                ? look.text
                : look.muted)
            .withValues(alpha: enabled ? 1 : .43),
      ),
    );
    final label = say(_text(node, 'label'), 14, look.text, weight: FontWeight.w500, align: tight ? null : TextAlign.center);
    final status = say(detail, 12, detailColor, lines: 2, align: tight ? null : TextAlign.center);
    return press(
      node,
      spoken,
      action,
      tight
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  icon,
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [label, status]),
                  ),
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(height: 6),
                  label,
                  status,
                ],
              ),
            ),
    );
  }

  Widget button(Json node) {
    final current = state(node);
    final detail = switch (current) {
      'pending' => '처리하는 중',
      'failed' => '처리하지 못했어요',
      _ => '',
    };
    final action = current != 'pending' ? node['action'] as String? : null;
    if (node['look'] == 'area') return area(node, detail, detail, action);
    final primary = node['primary'] == true;
    return press(
      node,
      detail,
      action,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: primary ? look.action : look.off, borderRadius: BorderRadius.circular(999)),
          child: say(detail.isEmpty ? _text(node, 'label') : detail, 14, primary ? look.onAction : look.text, weight: FontWeight.w500),
        ),
      ),
    );
  }

  /// Only a touch target, for a button that the picture already shows. A result still appears in words.
  Widget area(Json node, String detail, String spoken, String? action) => press(
    node,
    spoken,
    action,
    SizedBox(
      height: 24,
      child: Center(
        child: detail.isEmpty
            ? null
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: look.backing, borderRadius: BorderRadius.circular(16)),
                child: say(detail, 12, look.muted),
              ),
      ),
    ),
    fill: true,
  );

  Widget press(Json node, String detail, String? action, Widget child, {bool fill = false}) {
    final label = [_text(node, 'label'), detail].where((t) => t.isNotEmpty).join(', ');
    final onPress = view.onPress;
    return Semantics(
      button: true,
      enabled: action != null,
      label: label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('widget-control-${node['id']}'),
          borderRadius: BorderRadius.circular(16),
          // A pending control still swallows the touch.
          onTap: onPress == null ? null : () => action == null ? null : onPress(node, action),
          child: child,
        ),
      ),
    );
  }
}

void _stableSort<T>(List<T> list, {required int Function(T, T) compare}) {
  // A stable sort keeps the hub's order for rows without a time.
  final indexed = list.indexed.toList()
    ..sort((a, b) {
      final c = compare(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  list
    ..clear()
    ..addAll(indexed.map((e) => e.$2));
}

/// A widget in a chat message: the hub's current definition, drawn the way the phone draws it.
class HubWidgetBlock extends StatefulWidget {
  const HubWidgetBlock(this.block, {super.key, this.message});
  final Json block;
  final ChatMessage? message;

  /// Close to a 4x2 home-screen widget.
  static const size = Size(340, 170);

  @override
  State<HubWidgetBlock> createState() => _HubWidgetBlockState();
}

class _Tap {
  _Tap(this.at, {this.failed = false});
  final DateTime at;
  final bool failed;
}

class _HubWidgetBlockState extends State<HubWidgetBlock> {
  AppState? _app;
  WidgetFeed? _feed;
  Timer? _tick, _poll;
  final _taps = <String, _Tap>{};
  String get id => '${widget.block['id']}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_app != null) return;
    final app = _app = readApp(context);
    final api = app.repository;
    if (api is! WidgetsApi) return;
    final feed = _feed = WidgetFeed.of(api as WidgetsApi);
    feed.changes.addListener(_changed);
    app.screenRevision.addListener(_refresh);
    if (!feed.loaded) unawaited(feed.refresh());
    // Time left and passing events change by themselves.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  void _refresh() => unawaited(_feed?.refresh());
  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _feed?.changes.removeListener(_changed);
    _app?.screenRevision.removeListener(_refresh);
    _tick?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  String _state(Json node) {
    final tap = _taps['${node['id']}'];
    if (tap != null) {
      final age = DateTime.now().difference(tap.at);
      if (tap.failed && age < const Duration(seconds: 60)) return 'failed';
      if (!tap.failed && age < const Duration(seconds: 30)) return 'pending';
    }
    return '${node['state'] ?? 'idle'}';
  }

  Future<void> _press(Json node, String action) async {
    final control = '${node['id']}';
    final feed = _feed;
    if (feed == null || _state(node) == 'pending') return;
    setState(() => _taps[control] = _Tap(DateTime.now()));
    try {
      await feed.api.widgetAction(id, action);
      _taps.remove(control);
      await feed.refresh();
    } catch (_) {
      _taps[control] = _Tap(DateTime.now(), failed: true);
    }
    if (mounted) setState(() {});
  }

  /// The hub decides when a command has finished. Ask again while one is under way.
  void _follow(Json data) {
    final busy = (data['components'] as List? ?? const []).whereType<Map>().any((c) => c['state'] == 'pending' || c['state'] == 'failed');
    if (!busy || _poll?.isActive == true) return;
    final pending = (data['components'] as List).whereType<Map>().any((c) => c['state'] == 'pending');
    _poll = Timer(pending ? const Duration(seconds: 2) : const Duration(seconds: 20), _refresh);
  }

  void _edit() {
    final app = _app, message = widget.message;
    if (app == null || message == null) return;
    app.chat.replyTo(message);
    app.compose.value++;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final feed = _feed;
    final data = feed?.widget(id);
    final title = '${data?['title'] ?? widget.block['title'] ?? '위젯'}';
    if (data != null) _follow(data);
    final editable = widget.message != null && _app?.chat.readOnly != true && _app?.chat.alerts != true;
    return LayoutBuilder(
      builder: (context, bounds) {
        final size = Size(math.min(bounds.maxWidth, HubWidgetBlock.size.width), HubWidgetBlock.size.height);
        final Widget card;
        if (data == null) {
          final missing = feed != null && feed.loaded;
          card = Container(
            width: size.width,
            height: size.height,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(
                  feed == null
                      ? '이 화면에서는 위젯을 그릴 수 없어요'
                      : missing
                      ? '삭제된 위젯이에요'
                      : feed.offline
                      ? '서버에 연결하지 못했어요'
                      : '불러오는 중이에요',
                  style: t.bodySmall?.copyWith(color: p.textMuted),
                ),
              ],
            ),
          );
        } else {
          final note = feed!.offline
              ? '${WidgetTime.clock(feed.fetched ?? DateTime.now())} 기준 · 연결 안 됨'
              : data['stale'] == true
              ? '이전 값이에요'
              : null;
          card = _WidgetPicture(
            feed: feed,
            data: data,
            size: size,
            builder: (picture) => HubWidgetView(
              widget: data,
              size: size,
              now: DateTime.now(),
              picture: picture,
              note: note,
              state: _state,
              onPress: _press,
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            card,
            if (editable)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: TextButton.icon(
                  key: const ValueKey('widget-edit'),
                  style: TextButton.styleFrom(
                    foregroundColor: p.textMuted,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _edit,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('고치기'),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Draws the picture layer that fits this size, then the components over it.
class _WidgetPicture extends StatefulWidget {
  const _WidgetPicture({required this.feed, required this.data, required this.size, required this.builder});
  final WidgetFeed feed;
  final Json data;
  final Size size;
  final Widget Function(ImageProvider? picture) builder;
  @override
  State<_WidgetPicture> createState() => _WidgetPictureState();
}

class _WidgetPictureState extends State<_WidgetPicture> {
  String? _name;
  MemoryImage? _image;

  @override
  Widget build(BuildContext context) {
    final style = (widget.data['style'] as Map?) ?? const {};
    final tone = style['text'];
    final dark = tone == 'light' || tone != 'dark' && Theme.of(context).brightness == Brightness.dark;
    final art = _art();
    final scale = math.min(MediaQuery.devicePixelRatioOf(context), 3.0);
    final key = art?['key'] as String?;
    final name = key == null ? null : '$key ${widget.size} $scale $dark';
    if (name != _name) {
      _name = name;
      if (key == null) {
        _image = null;
      } else {
        final size = widget.size;
        unawaited(
          widget.feed
              .picture('${widget.data['id']}', key, width: size.width, height: size.height, scale: scale, dark: dark)
              .then((Uint8List png) {
                if (mounted && _name == name) setState(() => _image = MemoryImage(png, scale: scale));
              })
              .catchError((Object _) {}),
        );
      }
    }
    final alt = '${art?['alt'] ?? ''}';
    final view = widget.builder(_image);
    return alt.isEmpty ? view : Semantics(image: true, label: alt, child: view);
  }

  Json? _art() {
    final size = widget.size;
    for (final art in (widget.data['art'] as List? ?? const []).whereType<Map>()) {
      final w = art['when'];
      num at(String k, num or) => w is Map && w[k] is num ? w[k] as num : or;
      if (size.width >= at('minWidth', 0) &&
          size.width <= at('maxWidth', 9999) &&
          size.height >= at('minHeight', 0) &&
          size.height <= at('maxHeight', 9999)) {
        return art.cast<String, dynamic>();
      }
    }
    return null;
  }
}

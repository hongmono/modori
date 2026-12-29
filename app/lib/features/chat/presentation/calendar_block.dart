import 'package:flutter/material.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';

/// A few days and what is on them, one shown at a time. The hub checks the
/// dates and the times.
class CalendarBlock extends StatefulWidget {
  const CalendarBlock(this.block, {super.key});
  final Json block;

  @override
  State<CalendarBlock> createState() => _CalendarBlockState();
}

class _CalendarBlockState extends State<CalendarBlock> {
  late Object? _day = widget.block['day'];

  @override
  void didUpdateWidget(CalendarBlock old) {
    super.didUpdateWidget(old);
    if (old.block['day'] != widget.block['day']) _day = widget.block['day'];
  }

  static const _names = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final days = [for (final d in widget.block['days'] as List) (date: DateTime.parse('${d['date']}'), id: d['date'], events: d['events'] as List)];
    final shown = days.firstWhere((d) => d.id == _day, orElse: () => days.first);
    final title = widget.block['title'];
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title is String) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(title, style: t.titleMedium)),
          Text(
            '${shown.date.month}월 ${shown.date.day}일 (${_names[shown.date.weekday - 1]})',
            style: title is String ? t.bodyMedium?.copyWith(color: p.textMuted) : t.titleMedium,
          ),
          if (days.length > 1) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, bounds) {
                // A week fits a phone. More days and large text scroll.
                final least = MediaQuery.textScalerOf(context).scale(16) + 24;
                final width = bounds.maxWidth / days.length;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  primary: false,
                  child: Row(
                    children: [for (final d in days) SizedBox(width: width < least ? least : width, child: _dayButton(d, d.id == shown.id))],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 10),
          Resize(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                if (shown.events.isEmpty) Text('일정이 없어요', style: t.bodyMedium?.copyWith(color: p.textMuted)),
                for (final e in shown.events) _event(e),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayButton(({DateTime date, Object? id, List events}) day, bool selected) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final fresh = day.events.any((e) => e['state'] == 'new');
    final color = selected ? p.onInk : p.text;
    return Semantics(
      button: true,
      selected: selected,
      label: '${day.date.month}월 ${day.date.day}일 ${_names[day.date.weekday - 1]}요일, 일정 ${day.events.length}개',
      excludeSemantics: true,
      onTap: () => setState(() => _day = day.id),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _day = day.id),
        child: Ink(
          decoration: BoxDecoration(color: selected ? p.ink : null, borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            children: [
              Text(
                _names[day.date.weekday - 1],
                style: t.labelSmall?.copyWith(fontSize: 12, color: selected ? p.onInk : p.textMuted),
              ),
              Text('${day.date.day}', style: t.titleSmall?.copyWith(fontSize: 15, height: 1.5, color: color)),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: day.events.isEmpty
                      ? null
                      : selected
                      ? p.onInk
                      : fresh
                      ? p.accent
                      : p.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _event(dynamic e) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final fresh = e['state'] == 'new', clash = e['state'] == 'clash';
    final start = e['start'], end = e['end'];
    final about = [if (end != null) '$end까지', if (e['place'] != null) '${e['place']}'].join(' · ');
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(48),
            child: Text(
              start == null ? '종일' : '$start',
              style: t.bodyMedium?.copyWith(color: p.textMuted, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          Container(
            width: 3,
            decoration: BoxDecoration(
              color: fresh
                  ? p.accent
                  : clash
                  ? p.needsInput
                  : p.selected,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${e['title']}', style: fresh ? t.titleSmall : t.bodyMedium),
                if (about.isNotEmpty) Text(about, style: t.bodySmall?.copyWith(color: p.textMuted)),
              ],
            ),
          ),
          if (fresh || clash)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 2),
              child: Text(
                fresh ? '새 일정' : '겹쳐요',
                style: t.labelSmall?.copyWith(fontSize: 12, color: fresh ? p.link : p.readable(p.needsInput)),
              ),
            ),
        ],
      ),
    );
  }
}

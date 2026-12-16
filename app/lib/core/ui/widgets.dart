import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';

class Chip2 extends StatelessWidget {
  const Chip2(this.label, this.color, {super.key, this.dot = false});
  final String label;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot) ...[Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)), const SizedBox(width: 5)],
          Text(label, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: context.palette.readable(color))),
        ]),
      );
}

/// Floating white circle (menu button, side buttons).
class FloatCircle extends StatelessWidget {
  const FloatCircle({super.key, required this.child, this.size = 48, this.onTap, this.tooltip});
  final Widget child;
  final double size;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final body = Material(
      color: p.circle,
      shape: const CircleBorder(),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: SizedBox.square(dimension: size, child: Center(child: child))),
    );
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: p.circle == p.background ? p.line : Colors.transparent),
        boxShadow: [BoxShadow(color: p.shadow, blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: tooltip == null ? body : Tooltip(message: tooltip!, child: body),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.top = 24});
  final String text;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 12),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.labelLarge)),
          ?trailing,
        ]),
      );
}

/// Dashed empty-state card ("조용한 하루").
class DashedEmpty extends StatelessWidget {
  const DashedEmpty({super.key, required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    return CustomPaint(
      painter: _DashedBorder(p.textMuted.withValues(alpha: 0.45)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Center(
          child: Column(children: [
            Icon(icon, size: 52, weight: 250, color: p.text),
            const SizedBox(height: 10),
            Text(title, style: t.bodyLarge),
            const SizedBox(height: 2),
            Text(body, textAlign: TextAlign.center, style: t.labelMedium),
          ]),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 3.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// Pill segment tabs: selected is a filled grey pill, the rest plain text.
class PillTabs<T> extends StatelessWidget {
  const PillTabs({super.key, required this.items, required this.selected, required this.onSelect});
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    return Wrap(spacing: 2, children: [
      for (final (value, label) in items)
        AnimatedContainer(
          duration: Motion.of(context, Motion.standard),
          curve: Motion.move,
          decoration: BoxDecoration(color: value == selected ? p.selected : p.selected.withValues(alpha: 0), borderRadius: BorderRadius.circular(12)),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelect(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: AnimatedDefaultTextStyle(
                  duration: Motion.of(context, Motion.standard),
                  style: t.bodyLarge!.copyWith(fontWeight: value == selected ? FontWeight.w600 : FontWeight.w500),
                  child: Text(label),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// The top bar: a floating circle on the left (menu or back), the title centred, and an optional
/// pill of actions on the right.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.onBack, this.onMenu, this.trailing = const []});
  final String title;
  final VoidCallback? onBack;
  final VoidCallback? onMenu;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (isMac) {
      return SizedBox(
        height: 42,
        child: Row(children: [
          if (onBack != null)
            IconButton(tooltip: '뒤로', onPressed: onBack, icon: const Icon(Symbols.chevron_left))
          else if (onMenu != null)
            IconButton(tooltip: '메뉴', onPressed: onMenu, icon: const Icon(Symbols.dock_to_left)),
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
          ...trailing,
        ]),
      );
    }
    final lead = onBack != null
        ? FloatCircle(size: 48, onTap: onBack, tooltip: '뒤로', child: const Icon(Symbols.chevron_left, size: 26))
        : onMenu != null
            ? FloatCircle(size: 48, onTap: onMenu, tooltip: '메뉴', child: const Icon(Symbols.menu))
            : null;
    return SizedBox(
      height: 64,
      child: Stack(alignment: Alignment.center, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 64),
          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium!.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
        ),
        if (lead != null) Align(alignment: Alignment.centerLeft, child: lead),
        if (trailing.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: ShapeDecoration(
                color: p.circle,
                shape: StadiumBorder(side: BorderSide(color: p.circle == p.background ? p.line : Colors.transparent)),
                shadows: [BoxShadow(color: p.shadow, blurRadius: 16, offset: const Offset(0, 4))],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: trailing),
            ),
          ),
      ]),
    );
  }
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(text, style: Theme.of(context).textTheme.labelMedium!.copyWith(color: color)),
      );
}

class UsageLine extends StatelessWidget {
  const UsageLine({super.key, required this.label, required this.window});
  final String label;
  final UsageWindow window;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pct = window.pct;
    final color = pct == null ? p.textMuted : pct >= 90 ? p.danger : pct >= 70 ? p.needsInput : p.accent;
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(label, style: t.bodyMedium),
        const Spacer(),
        Text(pct == null ? '알 수 없음' : '$pct%', style: t.bodyMedium!.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()])),
      ]),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: LinearProgressIndicator(value: (pct ?? 0) / 100, minHeight: 5, color: color, backgroundColor: p.selected),
      ),
    ]);
  }
}

/// Filled stadium field at the bottom of Tasks ("작업 추가…") and task detail ("작업에 답하기").
/// Read-only until the hub can take tasks.
class ReplyField extends StatelessWidget {
  const ReplyField({super.key, required this.hint, this.leadingPlus = false, this.micFilled = false});
  final String hint;
  final bool leadingPlus;
  final bool micFilled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: '다음 단계에서 열려요',
      child: Container(
        height: 56,
        padding: EdgeInsets.only(left: leadingPlus ? 10 : 22, right: 6),
        decoration: ShapeDecoration(color: p.inputFill, shape: StadiumBorder(side: BorderSide(color: p.inputFill == p.background ? p.line : p.inputFill))),
        child: Row(children: [
          if (leadingPlus) ...[Icon(Symbols.add, size: 26, color: p.text), const SizedBox(width: 12)],
          Expanded(child: Text(hint, maxLines: 1, style: Theme.of(context).textTheme.bodyLarge!.copyWith(fontSize: 17, color: p.textMuted))),
          if (micFilled)
            Container(width: 44, height: 44, decoration: BoxDecoration(color: p.send, shape: BoxShape.circle), child: Icon(Symbols.mic, color: p.onSend, size: 22))
          else
            Padding(padding: const EdgeInsets.only(right: 10), child: Icon(Symbols.mic, size: 24, color: p.text)),
        ]),
      ),
    );
  }
}

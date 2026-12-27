import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/task_attention.dart';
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

/// A round button that floats above the content (menu, back, jump to newest).
class FloatCircle extends StatelessWidget {
  const FloatCircle({super.key, required this.child, this.size = 48, this.onTap, this.tooltip});
  final Widget child;
  final double size;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final body = InkWell(onTap: onTap, child: SizedBox.square(dimension: size, child: Center(child: child)));
    final circle = FloatSurface(shape: const CircleBorder(), child: body);
    return tooltip == null ? circle : Tooltip(message: tooltip!, child: circle);
  }
}

/// Opens the sidebar. Carries the dot for tasks the hidden sidebar would show.
class MenuCircle extends StatelessWidget {
  const MenuCircle({super.key, required this.onTap, this.size = 44});
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => TaskAttention(
    visible: !SidebarShown.of(context),
    // Sits on the circle's edge, not on the corner of its bounding box.
    inset: size * .2 - 4,
    child: FloatCircle(size: size, tooltip: '메뉴', onTap: onTap, child: const Icon(Symbols.menu)),
  );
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

/// Empty state ("조용한 하루"): flat on the page, nothing to frame.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      child: Center(
        child: Column(children: [
          Icon(icon, size: 52, weight: 250, color: p.textMuted),
          const SizedBox(height: 10),
          Text(title, style: t.bodyLarge),
          const SizedBox(height: 2),
          Text(body, textAlign: TextAlign.center, style: t.labelMedium),
        ]),
      ),
    );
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
    if (isMac) {
      return SizedBox(
        height: 42,
        child: Row(children: [
          if (onBack != null)
            IconButton(tooltip: '뒤로', onPressed: onBack, icon: const Icon(Symbols.chevron_left))
          else if (onMenu != null)
            IconButton(tooltip: '메뉴', onPressed: onMenu, icon: const TaskAttention(child: Icon(Symbols.dock_to_right))),
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
          ...trailing,
        ]),
      );
    }
    final lead = onBack != null
        ? FloatCircle(size: 48, onTap: onBack, tooltip: '뒤로', child: const Icon(Symbols.chevron_left, size: 26))
        : onMenu != null
            ? MenuCircle(size: 48, onTap: onMenu!)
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
            child: FloatSurface(
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: trailing),
              ),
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

/// What the round button of a composer does now.
enum SendRole {
  send(Symbols.arrow_upward, '보내기'),
  listen(Symbols.mic, '음성 입력'),
  stop(Symbols.stop, '듣기 멈추기');

  const SendRole(this.icon, this.label);
  final IconData icon;
  final String label;
}

/// The filled round button that sends what was written. A null [onTap] still
/// swallows the press, so a second one sends nothing.
class SendButton extends StatelessWidget {
  const SendButton({super.key, required this.size, required this.busy, required this.onTap, this.inkKey, this.role = SendRole.send});
  final double size;
  final bool busy;
  final VoidCallback? onTap;
  final Key? inkKey;
  final SendRole role;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: isMac && role == SendRole.send ? '보내기  ↩ · 줄바꿈  ⌘↩ / ⇧↩' : role.label,
      child: Material(
        color: p.send,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: MetaData(
          metaData: TapImpact.handled,
          child: InkWell(
            key: inkKey,
            onTap: onTap,
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.quick),
                  child: busy
                      ? SizedBox.square(
                          key: const ValueKey('sending'),
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: p.onSend),
                        )
                      : Icon(role.icon, key: ValueKey(role), color: p.onSend, size: isMac ? 18 : 22, fill: role == SendRole.stop ? 1 : 0),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

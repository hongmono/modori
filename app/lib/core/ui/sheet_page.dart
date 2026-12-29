import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'mac_controls.dart';
import 'surface.dart';
import 'theme.dart';

/// Cards lie on this.
Color sheetGround(BuildContext context) =>
    Theme.of(context).brightness == Brightness.light ? context.palette.sidebar : context.palette.background;

/// The first of some pages. On the Mac they change inside one sheet.
class SheetPages extends StatelessWidget {
  const SheetPages({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => isMac
      ? Theme(
          data: Theme.of(context).copyWith(scaffoldBackgroundColor: sheetGround(context)),
          child: Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => child)),
        )
      : child;
}

/// A page of cards.
class SheetPage extends StatelessWidget {
  const SheetPage({super.key, required this.title, required this.child, this.actions = const []});
  final String title;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: sheetGround(context),
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      leading: !Navigator.of(context).canPop() ? CloseButton(onPressed: Navigator.of(context, rootNavigator: true).pop) : null,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: actions,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: child),
      ),
    ),
  );
}

class CardGroup extends StatelessWidget {
  const CardGroup({super.key, required this.title, required this.rows});
  final String? title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title == null)
        const SizedBox(height: 14)
      else
        Padding(
          padding: isMac ? const EdgeInsets.fromLTRB(4, 16, 4, 6) : const EdgeInsets.fromLTRB(16, 24, 16, 10),
          child: Text(title!, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: context.palette.textMuted)),
        ),
      Material(
        color: context.palette.card,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(isMac ? 12 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[if (i > 0) const InsetLine(indent: 16), row],
          ],
        ),
      ),
    ],
  );
}

class CardLine extends StatelessWidget {
  const CardLine({
    super.key,
    this.icon,
    this.label,
    required this.text,
    this.tag,
    this.sub,
    this.trailing,
    this.count,
    this.brief = false,
    this.muted = false,
    this.chevron = false,
    this.onTap,
  });
  final IconData? icon;
  final String? label, sub, tag;
  final String text;
  final Widget? trailing;
  final int? count;

  /// Keeps [sub] on one line.
  final bool brief;
  final bool muted, chevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, isMac ? 9 : 12, 12, isMac ? 9 : 12),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: isMac ? 18 : 24, color: p.text), const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (label != null) Text(label!, style: t.bodySmall),
                  Text.rich(
                    TextSpan(
                      text: text,
                      children: [if (tag != null && tag!.isNotEmpty) TextSpan(text: '  $tag', style: t.bodySmall)],
                    ),
                    style: t.bodyLarge!.copyWith(color: muted ? p.textMuted : null),
                  ),
                  if (sub != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(sub!, style: t.bodySmall, maxLines: brief ? 1 : null, overflow: brief ? TextOverflow.ellipsis : null),
                    ),
                ],
              ),
            ),
            ?trailing,
            if (count != null)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text('$count', style: t.bodySmall),
              ),
            if (chevron) Icon(Symbols.chevron_right, size: 20, color: p.textMuted),
          ],
        ),
      ),
    );
  }
}

class CardAction extends StatelessWidget {
  const CardAction(this.label, this.onTap, {super.key, this.icon = Symbols.add});
  final String label;
  final VoidCallback? onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, isMac ? 9 : 14, 12, isMac ? 9 : 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: p.link),
            const SizedBox(width: 8),
            Text(label, style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: p.link)),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';

Color _tone(BuildContext context, Object? tone) => switch (tone) {
  'link' => context.palette.link,
  'done' => context.palette.done,
  'danger' => context.palette.danger,
  _ => context.palette.textMuted,
};

/// A card an extension pins above its board. The extension supplies all text.
/// The pinned portion stays small even in a split pane or with a large font.
/// Opening it shows the full rows and the notes.
class PinnedSummary extends StatelessWidget {
  const PinnedSummary(this.data, {super.key});
  final Json data;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final groups = List<Json>.from(data['groups']);
    final style = Theme.of(context).textTheme;
    Widget sheetBody(BuildContext context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
      children: [
        for (final (i, group) in groups.indexed) ...[
          if (i > 0) const SizedBox(height: 18),
          Text(group['detail']?['title'] ?? group['title'], style: style.titleMedium),
          if ((group['rows'] as List).isEmpty) Text(group['detail']?['empty'] ?? group['empty'] ?? ''),
          for (final row in group['rows'])
            ListTile(contentPadding: EdgeInsets.zero, title: Text(row['title']), subtitle: Text(row['detail'] ?? row['value'])),
        ],
        for (final note in data['notes'] as List? ?? const [])
          Text(
            note['text'],
            style: note['tone'] == 'danger' ? TextStyle(color: p.danger) : style.bodySmall?.copyWith(color: _tone(context, note['tone'])),
          ),
      ],
    );
    void show() {
      if (isMac) {
        macSheet(
          context,
          (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                child: Row(
                  children: [
                    Expanded(child: Text(data['title'] ?? '요약', style: style.titleMedium)),
                    const CloseButton(),
                  ],
                ),
              ),
              Flexible(child: sheetBody(context)),
            ],
          ),
        );
        return;
      }
      showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: Motion.sheet(context),
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => SafeArea(child: sheetBody(context)),
      );
    }
    return ColoredBox(
      color: p.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SoftCard(
          onTap: show,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
                  final wide = bounds.maxWidth >= 510 * scale;
                  final short = MediaQuery.sizeOf(context).height / scale < 550;
                  final limit = short
                      ? 1
                      : wide
                      ? 3
                      : 2;
                  Widget group(int index) {
                    final data = groups[index];
                    final rows = List<Json>.from(data['rows']);
                    final ink = _tone(context, data['tone']);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (extensionSymbol(data['icon']) case final icon?) ...[
                              Icon(icon, size: 16, color: ink),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                data['title'],
                                style: style.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (index == (wide ? groups.length - 1 : 0)) Icon(Icons.chevron_right, size: 16, color: p.textMuted),
                          ],
                        ),
                        if (rows.isEmpty) Text(data['empty'] ?? '', style: style.bodySmall),
                        for (final row in rows.take(limit))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(row['title'], maxLines: 1, overflow: TextOverflow.ellipsis, style: style.bodySmall),
                                ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: bounds.maxWidth * (wide ? .48 / groups.length : .5)),
                                  child: Text(
                                    row['value'],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style.labelSmall?.copyWith(color: ink),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  }

                  return wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (int i = 0; i < groups.length; i++) ...[
                              if (i > 0) const SizedBox(width: 24),
                              Expanded(child: group(i)),
                            ],
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int i = 0; i < groups.length; i++) ...[
                              if (i > 0) const SizedBox(height: 14),
                              group(i),
                            ],
                          ],
                        );
                },
              ),
        ),
      ),
    );
  }
}

/// Status rows an extension adds to one post. The same rows are used in the
/// list and, with links, in the detail.
class PostPanel extends StatelessWidget {
  const PostPanel(this.data, {super.key, this.links = const {}, this.onOpen});
  final Json data;
  final Map<String, String> links;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final detail = onOpen != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data['title'] case final String title)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 3),
            child: Text(
              title,
              style: t.labelMedium?.copyWith(color: p.link, fontWeight: FontWeight.w600),
            ),
          ),
        for (final Json row in data['rows'])
          Builder(
            builder: (context) {
              final link = links[row['label']];
              final line = Padding(
                padding: EdgeInsets.symmetric(vertical: detail ? 7 : 3),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(row['label'], style: detail ? t.labelLarge : t.labelSmall),
                    if (row['status'] case final String status)
                      Text(status, style: (detail ? t.bodySmall : t.labelSmall)?.copyWith(color: _tone(context, row['tone']))),
                    if (row['time'] case final String time when detail || row['repeated'] != true)
                      Text(time, style: t.labelSmall?.copyWith(color: p.textMuted)),
                    if (row['value'] case final String value) Text(value, style: detail ? t.labelMedium : t.labelSmall),
                    if (link != null) Icon(Icons.open_in_new, size: 16, color: p.link),
                  ],
                ),
              );
              return link == null ? line : InkWell(onTap: () => onOpen?.call(link), child: line);
            },
          ),
      ],
    );
  }
}

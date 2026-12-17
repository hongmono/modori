import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';

const _deletedTitle = '삭제한 채널';

/// Every channel with its order and switch. Only the button beside the sidebar's
/// channel heading opens it.
class ChannelsScreen extends ConsumerStatefulWidget {
  const ChannelsScreen({super.key});
  @override
  ConsumerState<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends ConsumerState<ChannelsScreen> {
  bool busy = false;

  /// What the owner dropped, until the hub has it.
  List<String>? order;

  Future<void> run(Future<void> Function() change) async {
    setState(() => busy = true);
    await setChannel(context, change);
    if (mounted) setState(() => busy = false);
  }

  Future<void> move(List<String> owners, int from, int to) async {
    if (order != null || from == to) return;
    owners.insert(to, owners.removeAt(from));
    setState(() => order = owners);
    final notices = Notices.of(context);
    final error = await saveChannelOrder(readApp(context), owners);
    if (mounted) setState(() => order = null);
    if (error != null) notices.show(error);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(chatProvider.select((c) => c.directory));
    ref.watch(spaceProvider);
    context.assistant;
    final app = readApp(context);
    final p = context.palette;
    final all = channelEntries(app);
    final deleted = all.where((e) => e.deleted).length;
    final entries = all.where((e) => !e.deleted).toList();
    if (order case final order?) {
      int place(ChannelEntry e) => order.indexOf(e.owner);
      entries.sort((a, b) => place(a).compareTo(place(b)));
    }
    final owners = [for (final e in entries) e.owner];

    Widget row(BuildContext context, int i) {
      final entry = entries[i];
      final off = entry.on == false;
      final color = off ? p.textMuted : p.text;
      return _ChannelRow(
        key: ValueKey('entry-${entry.links.first.id}'),
        line: i > 0,
        handle: entry.owner.isEmpty
            ? const SizedBox(width: 40)
            : ReorderableDragStartListener(
                index: i,
                enabled: order == null,
                child: Tooltip(
                  message: '끌어서 순서 바꾸기',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: SizedBox(width: 40, height: double.infinity, child: Icon(Symbols.drag_indicator, size: 20, color: p.textMuted)),
                  ),
                ),
              ),
        glyph: channelGlyph(app, entry.links.first, size: isMac ? 18 : 24, color: color),
        title: entry.title,
        color: color,
        trailing: [
          Builder(
            builder: (context) => IconButton(
              tooltip: '‘${entry.title}’ 메뉴',
              icon: Icon(Symbols.more_horiz, size: 20, color: p.textMuted),
              onPressed: () => channelMenu(context, entry.links.first.id, at: menuPosition(context), short: true),
            ),
          ),
          if (entry.on case final on?)
            MergeSemantics(
              child: Semantics(
                label: entry.title,
                child: SizedBox(
                  height: isMac ? 26 : null,
                  child: FittedBox(
                    child: Switch(value: on, onChanged: busy ? null : (value) => run(() => app.toggleExtension(entry.owner, value))),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return _ChannelPage(
      title: '채널 관리',
      note: all.any((e) => e.on != null) ? '끄면 모든 기기에서 숨겨져요.' : null,
      onCreate: app.chat.conversations == null ? null : () => _requestChannel(context, app),
      slivers: [
        if (entries.isEmpty)
          _message(context, '채널이 없어요.')
        else
          _card(
            context,
            SliverReorderableList(
              itemCount: entries.length,
              itemBuilder: row,
              onReorderItem: (from, to) => move(owners, from, to),
              proxyDecorator: (child, _, _) =>
                  Material(color: p.raised, elevation: 5, shadowColor: p.shadow, borderRadius: BorderRadius.circular(12), child: child),
            ),
          ),
        if (deleted > 0)
          SliverPadding(
            padding: const EdgeInsets.only(top: 18),
            sliver: SliverToBoxAdapter(
              child: SoftCard(
                onTap: () => isMac
                    ? macSheet(context, (_) => const DeletedChannelsScreen(), width: 620)
                    : Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const DeletedChannelsScreen())),
                child: _ChannelRow(
                  glyph: Icon(deleteIcon, size: isMac ? 18 : 24),
                  title: _deletedTitle,
                  trailing: [
                    Text('$deleted', style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: p.textMuted)),
                    const SizedBox(width: 6),
                    Icon(Symbols.chevron_right, size: 20, color: p.textMuted),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class DeletedChannelsScreen extends ConsumerStatefulWidget {
  const DeletedChannelsScreen({super.key});
  @override
  ConsumerState<DeletedChannelsScreen> createState() => _DeletedChannelsScreenState();
}

class _DeletedChannelsScreenState extends ConsumerState<DeletedChannelsScreen> {
  String? restoring;

  @override
  Widget build(BuildContext context) {
    ref.watch(chatProvider.select((c) => c.directory));
    context.assistant;
    final app = readApp(context);
    final p = context.palette;
    final entries = channelEntries(app).where((e) => e.deleted).toList();
    return _ChannelPage(
      title: _deletedTitle,
      note: entries.isEmpty ? null : '되돌리면 채널 목록에 다시 나와요.',
      slivers: [
        if (entries.isEmpty)
          _message(context, '삭제한 채널이 없어요.')
        else
          _card(
            context,
            SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (context, i) {
                final entry = entries[i];
                return _ChannelRow(
                  key: ValueKey('deleted-${entry.links.first.id}'),
                  line: i > 0,
                  glyph: channelGlyph(app, entry.links.first, size: isMac ? 18 : 24, color: p.text),
                  title: entry.title,
                  trailing: [
                    TextButton(
                      onPressed: restoring != null
                          ? null
                          : () async {
                              setState(() => restoring = entry.owner);
                              await setChannel(context, () => app.deleteExtension(entry.owner, false));
                              if (mounted) setState(() => restoring = null);
                            },
                      child: Text('되돌리기', semanticsLabel: '‘${entry.title}’ 되돌리기'),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

Widget _message(BuildContext context, String text) => SliverToBoxAdapter(
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
  ),
);

/// The white card around rows that are built while they scroll.
Widget _card(BuildContext context, Widget sliver) => DecoratedSliver(
  decoration: BoxDecoration(
    color: context.palette.card,
    borderRadius: BorderRadius.circular(SoftCard.cardRadius),
    boxShadow: context.palette.cardShadow,
  ),
  sliver: sliver,
);

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({super.key, this.handle, required this.glyph, required this.title, this.color, required this.trailing, this.line = false});
  final Widget? handle;
  final Widget glyph;
  final String title;
  final Color? color;
  final List<Widget> trailing;
  final bool line;

  @override
  Widget build(BuildContext context) {
    final start = handle == null ? (isMac ? 14.0 : 16.0) : 40.0;
    final gap = isMac ? 12.0 : 14.0;
    final body = Theme.of(context).textTheme.bodyLarge!;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (line) InsetLine(indent: start + (isMac ? 18 : 24) + gap),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: isMac ? 40 : 55),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  handle ?? SizedBox(width: start),
                  glyph,
                  SizedBox(width: gap),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: body.copyWith(color: color)),
                    ),
                  ),
                  ...trailing,
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelPage extends StatelessWidget {
  const _ChannelPage({required this.title, required this.slivers, this.note, this.onCreate});
  final String title;
  final String? note;
  final VoidCallback? onCreate;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final edge = isMac ? 24.0 : 16.0;
    // The colour of the sheet or the page below, so nothing shows where the list fades.
    final color = isMac && Theme.of(context).brightness == Brightness.dark ? p.background : p.sidebar;
    final list = ScrollEdge(
      color: color,
      child: CustomScrollView(
        shrinkWrap: isMac,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(edge, isMac ? 0 : 4, edge, 24 + (isMac ? 0 : MediaQuery.paddingOf(context).bottom)),
            sliver: SliverMainAxisGroup(
              slivers: [
                if (note != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(isMac ? 0 : 4, 0, 4, 12),
                      child: Text(note!, style: t.bodySmall),
                    ),
                  ),
                ...slivers,
              ],
            ),
          ),
        ],
      ),
    );
    if (isMac) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(edge, 16, edge, 6),
            child: Row(
              spacing: 8,
              children: [
                Expanded(child: Text(title, style: t.titleLarge)),
                if (onCreate != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: p.text),
                    icon: const Icon(Symbols.add, size: 18),
                    label: const Text('만들기'),
                    onPressed: onCreate,
                  ),
                FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('완료')),
              ],
            ),
          ),
          Flexible(child: list),
        ],
      );
    }
    return Scaffold(
      backgroundColor: color,
      body: SafeArea(
        bottom: false,
        // Painted last, so the list does not cut off the shadows of the round buttons.
        child: Column(
          verticalDirection: VerticalDirection.up,
          children: [
            Expanded(child: list),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              child: PageHeader(
                title: title,
                onBack: () => Navigator.of(context).maybePop(),
                trailing: [
                  if (onCreate != null) IconButton(tooltip: '채널 만들기', icon: const Icon(Symbols.add), onPressed: onCreate),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _requestChannel(BuildContext context, AppState s) async {
  final nav = Navigator.of(context);
  var description = '';
  var sending = false;
  String? error;
  await openDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, redraw) => ModoriDialog(
        title: const Text('새 채널 요청'),
        form: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LabeledInput(
              label: '요청 내용',
              child: TextField(
                autofocus: true,
                readOnly: sending,
                minLines: 2,
                maxLines: 6,
                onChanged: (v) => redraw(() => description = v.trim()),
                decoration: const InputDecoration(hintText: '예를 들어, 제주 여행 일정과 준비물 체크리스트를 한눈에 보고 싶어.'),
              ),
            ),
            if (error != null) Text(error!, style: TextStyle(color: context.palette.danger)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(
            onPressed: sending || description.isEmpty
                ? null
                : () async {
                    redraw(() => sending = true);
                    try {
                      await s.chat.conversations!.action('chat', 'send', {'text': '채널 만들어줘. $description'});
                      if (!context.mounted) return;
                      // The answer arrives in the chat.
                      nav.popUntil((route) => route.isFirst);
                      s.chat.openRoom('chat', conversation: true);
                    } catch (e) {
                      if (context.mounted) {
                        redraw(() {
                          sending = false;
                          error = e.toString();
                        });
                      }
                    }
                  },
            child: DialogActionLabel('${context.assistant.name}에게 보내기', busy: sending),
          ),
        ],
      ),
    ),
  );
}

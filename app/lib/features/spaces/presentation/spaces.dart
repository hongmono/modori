import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/room_read.dart';
import 'package:modori/features/spaces/presentation/summary.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/spaces/presentation/html_space.dart';
import 'package:modori/features/spaces/presentation/post_cards.dart';
import 'package:modori/features/spaces/presentation/space_settings.dart';

class SpacePane extends StatelessWidget {
  const SpacePane(this.space, {super.key, required this.layout, required this.onMenu});
  final Space space;
  final WindowLayout layout;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final s = readApp(context);
    return LayoutBuilder(
      builder: (context, c) {
        final split = isMac
            ? WindowLayout.macSplitSpace(c.maxWidth, MediaQuery.sizeOf(context).height)
            : c.maxWidth >= 670 && !layout.lowHeight;
        final chat = ChatScreen(
          key: ValueKey(space.id),
          layout: layout,
          onMenu: null,
          onBoard: split ? null : () => s.boards.showSpaceChat(false),
        );
        final board = SpaceBoard(space, onMenu: onMenu, onChat: split ? null : () => s.boards.showSpaceChat(true));
        return split
            ? Row(
                children: [
                  Expanded(flex: 11, child: board),
                  VerticalDivider(width: 1, color: context.palette.line),
                  Expanded(flex: 10, child: chat),
                ],
              )
            : s.boards.spaceChat
            ? chat
            : board;
      },
    );
  }
}

class SpaceBoard extends StatelessWidget {
  const SpaceBoard(this.space, {super.key, required this.onMenu, this.onChat});
  final Space space;
  final VoidCallback? onMenu, onChat;

  @override
  Widget build(BuildContext context) {
    final s = readApp(context), p = context.palette;
    final doc = s.boards.detail(space.id);
    final title = space.attached
        ? s.chat.channels.where((c) => c.id == space.id).firstOrNull?.title ?? s.chat.room?.title ?? space.title
        : space.title;
    // Reparent the live board when Fold moves the body between drawer and sidebar.
    if (doc?.htmlVersion != null) return HtmlSpaceBoard(doc!, key: GlobalObjectKey(s), onMenu: onMenu);
    final screen = doc?.screen;
    if (screen?['schemaVersion'] == 1 && (onChat != null || s.chat.showingForum)) readRoomOnOpen(context, space.id);
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: RefreshIndicator(
            onRefresh: s.boards.syncSpaces,
            child: CustomScrollView(
              key: PageStorageKey('board-${space.id}'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (!isMac)
                  SliverAppBar(
                    primary: false,
                    floating: true,
                    backgroundColor: p.background,
                    surfaceTintColor: Colors.transparent,
                    automaticallyImplyLeading: false,
                    centerTitle: false,
                    titleSpacing: onMenu == null ? 16 : 4,
                    leading: onMenu == null
                        ? null
                        : Center(
                            child: FloatCircle(size: 44, tooltip: '메뉴', onTap: onMenu!, child: const Icon(Symbols.menu)),
                          ),
                    title: Text(title, style: Theme.of(context).textTheme.titleLarge, overflow: TextOverflow.ellipsis),
                    actions: [
                      if (onChat != null) IconButton(tooltip: '채널 대화', onPressed: onChat, icon: const Icon(Symbols.chat_bubble)),
                      if (!space.attached || space.forum) SpaceMenuButton(space),
                    ],
                  ),
                if (doc?.summary case final Json summary)
                  SliverLayoutBuilder(
                    builder: (context, constraints) {
                      final card = PinnedSummary(summary, key: const ValueKey('space-summary'));
                      // Keep the rest of the screen reachable with an IME or large accessibility fonts.
                      if (constraints.viewportMainAxisExtent < 270 * MediaQuery.textScalerOf(context).scale(13) / 13) {
                        return SliverToBoxAdapter(child: card);
                      }
                      return PinnedHeaderSliver(child: card);
                    },
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  sliver: SliverList.list(
                    children: [
                      if (s.boards.spaceError != null || space.failed)
                        Text(s.boards.spaceError ?? '갱신에 실패했어요. 마지막 내용을 표시합니다.', style: TextStyle(color: p.danger))
                      else if (space.lastAttempt case final time?)
                        Text('${relative(time, s.now())} 갱신', style: TextStyle(color: p.textMuted)),
                      if (screen == null && s.boards.spaceError == null)
                        const LinearProgressIndicator()
                      else if (screen != null && screen['schemaVersion'] != 1)
                        const Text('이 화면을 보려면 앱 업데이트가 필요해요.')
                      else if (screen != null && (screen['widgets'] as List).isEmpty)
                        const Text('대화에서 원하는 내용을 알려 주세요.'),
                    ],
                  ),
                ),
                if (screen?['schemaVersion'] == 1)
                  for (final w in screen!['widgets'])
                    SliverPadding(
                      key: ValueKey(w['id']),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      sliver: doc?.page != null && w['type'] == 'posts'
                          ? PostCards(w, doc!, pages: s.boards.pagesFor(doc))
                          : SliverToBoxAdapter(child: _Block(doc!, w, key: ValueKey(w['id']))),
                    ),
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block(this.space, this.w, {super.key});
  final Space space;
  final Json w;
  @override
  Widget build(BuildContext context) {
    final s = readApp(context), p = context.palette, t = Theme.of(context).textTheme;
    final String label = w['label'];
    Future<void> send([dynamic value]) async {
      final error = await s.boards.writeSpace(space, 'actions', {'widgetId': w['id'], 'value': ?value});
      if (!context.mounted) return;
      if (error != null || w['type'] == 'button' || w['type'] == 'form') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? '${context.assistant.name}에게 요청했어요. 승인 후 진행돼요.')));
      }
    }

    switch (w['type']) {
      case 'section':
        final items = List<Json>.from(w['children']);
        if (w['collapsed'] == true) {
          return ExpansionTile(
            key: PageStorageKey('past-${space.id}'),
            title: Text(label),
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            children: [
              for (final item in items)
                Align(
                  alignment: Alignment.centerLeft,
                  child: _Block(space, item, key: ValueKey(item['id'])),
                ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 0, 8),
              child: Text(label, style: t.titleMedium!.copyWith(fontWeight: FontWeight.w600)),
            ),
            Material(
              color: p.card,
              borderRadius: BorderRadius.circular(isMac ? 12 : 18),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('항목이 없어요', style: TextStyle(color: p.textMuted)),
                    ),
                  for (final (i, item) in items.indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: p.line),
                    _Block(space, item, key: ValueKey(item['id'])),
                  ],
                ],
              ),
            ),
          ],
        );
      case 'text':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: t.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
              if (w['detail'] != null) Text(w['detail'], style: t.bodyMedium!.copyWith(color: p.textMuted)),
            ],
          ),
        );
      case 'check':
        return CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: p.accent,
          title: Text(
            label,
            style: TextStyle(decoration: w['checked'] ? TextDecoration.lineThrough : null, color: w['checked'] ? p.textMuted : p.text),
          ),
          value: w['checked'],
          onChanged: s.boards.spaceBusy ? null : send,
        );
      case 'note':
        return Material(
          color: p.inputFill,
          borderRadius: BorderRadius.circular(isMac ? 12 : 18),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            title: Text(label, style: t.titleMedium),
            subtitle: Text(w['text'] == '' ? '메모를 남겨 보세요' : w['text']),
            trailing: const Icon(Symbols.edit_note),
            onTap: s.boards.spaceBusy ? null : () => _edit(context),
          ),
        );
      case 'button':
        return FilledButton(onPressed: s.boards.spaceBusy ? null : () => send(), child: Text(label));
      case 'form':
        return OutlinedButton.icon(
          icon: const Icon(Symbols.add),
          onPressed: s.boards.spaceBusy ? null : () => _edit(context),
          label: Text(label),
        );
      case 'posts':
        return PostCards(w, space);
      default:
        return const Text('지원하지 않는 항목이에요.');
    }
  }

  Future<void> _edit(BuildContext context) async {
    final note = w['type'] == 'note';
    final fields = note ? [w] : List<Json>.from(w['fields']);
    final values = <String, String>{for (final field in fields) field['id']: field['text'] ?? ''};
    String? error;
    var saving = false;
    var base = space;
    final form = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, redraw) {
          final s = readApp(context);
          return ModoriDialog(
            title: Text(w['label']),
            form: true,
            content: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final field in fields) ...[
                    if (field != fields.first) const SizedBox(height: 16),
                    LabeledInput(
                      label: note ? null : field['label'],
                      child: TextFormField(
                        readOnly: saving,
                        buildCounter: LabeledInput.counter,
                        initialValue: values[field['id']],
                        autofocus: field == fields.first,
                        minLines: note ? 3 : 1,
                        maxLines: note ? 8 : 3,
                        maxLength: 8000,
                        validator: (v) => !note && (v ?? '').trim().isEmpty ? '내용을 입력해 주세요' : null,
                        onChanged: (v) => values[field['id']] = v,
                      ),
                    ),
                  ],
                  if (error != null) Text(error!, style: TextStyle(color: context.palette.danger)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
              FilledButton(
                onPressed: saving || s.boards.spaceBusy
                    ? null
                    : () async {
                        if (!form.currentState!.validate()) return;
                        redraw(() => saving = true);
                        final result = await s.boards.writeSpace(base, 'actions', {
                          'widgetId': w['id'],
                          'value': note ? values[w['id']] : values,
                        });
                        if (!context.mounted) return;
                        if (result != null) {
                          redraw(() {
                            saving = false;
                            error = result;
                            base = s.boards.detail(space.id) ?? base;
                          });
                        } else {
                          if (!note) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text('${context.assistant.name}에게 요청했어요. 승인 후 진행돼요.')));
                          }
                          Navigator.pop(context);
                        }
                      },
                child: DialogActionLabel(note ? '저장' : '요청 보내기', busy: saving),
              ),
            ],
          );
        },
      ),
    );
  }
}

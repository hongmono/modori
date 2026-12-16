import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/room_read.dart';
import 'package:modori/features/spaces/presentation/summary.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

/// The parent document controls the reading order, columns and field bindings.
class PostDetail extends StatelessWidget {
  const PostDetail(this.doc, this.post, {super.key, required this.layout});
  final Space doc;
  final Json post;
  final WindowLayout layout;

  @override
  Widget build(BuildContext context) {
    final s = readApp(context), p = context.palette;
    final Json template = doc.screen!['detail'];
    final blocks = List<Json>.from(template['blocks']);
    final thread = post['id'];
    final Json? panel = post['panel'];
    final links = <String, String>{};
    if (panel != null) {
      blocks.removeWhere((b) => (panel['replaces'] as List? ?? const []).contains(b['type']));
      for (final row in panel['rows'] as List) {
        if (_uri(row['url']) != null) links[row['label']] = row['url'];
      }
    }
    readRoomOnOpen(context, thread);
    void discuss() {
      if (isMac) {
        macSheet(
          context,
          (context) => Material(
            color: p.background,
            child: ChatScreen(layout: layout, onMenu: null, onBoard: () => Navigator.pop(context)),
          ),
          width: 760,
        );
        return;
      }
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: p.background,
        builder: (context) {
          if (readApp(context).chat.roomId != thread) return const CloseButton();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: FractionallySizedBox(
              heightFactor: 0.9,
              child: ChatScreen(layout: WindowLayout.of(MediaQuery.sizeOf(context)), onMenu: null, onBoard: () => Navigator.pop(context)),
            ),
          );
        },
      );
    }

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final split =
                  template['layout'] == 'columns' &&
                  bounds.maxWidth >= 720 &&
                  blocks.any((b) => b['column'] == 'side') &&
                  blocks.any((b) => b['column'] != 'side');
              Widget group(Iterable<Json> items) =>
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final b in items) _block(context, b)]);
              return RefreshIndicator(
                onRefresh: s.boards.syncSpaces,
                child: CustomScrollView(
                  key: PageStorageKey('detail-$thread'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverAppBar(
                      toolbarHeight: isMac ? 48 : kToolbarHeight,
                      primary: false,
                      floating: true,
                      pinned: !layout.lowHeight,
                      automaticallyImplyLeading: false,
                      backgroundColor: p.background,
                      surfaceTintColor: Colors.transparent,
                      leading: IconButton(tooltip: '목록으로', onPressed: s.chat.backToParent, icon: const Icon(Symbols.arrow_back)),
                      titleSpacing: 0,
                      centerTitle: false,
                      title: isMac
                          ? null
                          : Text(doc.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                      actions: [
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: p.text),
                          onPressed: discuss,
                          icon: const Icon(Symbols.chat_bubble_outline, size: 20),
                          label: const Text('대화'),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ),
                    if (panel != null)
                      SliverToBoxAdapter(
                        child: Container(
                          margin: EdgeInsets.fromLTRB(split ? 28 : 18, 4, split ? 28 : 18, 12),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: p.line),
                          ),
                          child: PostPanel(panel, links: links, onOpen: (url) => _visit(context, _uri(url)!)),
                        ),
                      ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(split ? 28 : 18, 4, split ? 28 : 18, 44),
                      sliver: SliverToBoxAdapter(
                        child: split
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: group(blocks.where((b) => b['column'] != 'side'))),
                                  const SizedBox(width: 36),
                                  Expanded(child: group(blocks.where((b) => b['column'] == 'side'))),
                                ],
                              )
                            : group(blocks),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _block(BuildContext context, Json block) {
    final Json data = post['detail'];
    final s = readApp(context), p = context.palette, t = Theme.of(context).textTheme;
    final String field = block['field'], label = block['label'] ?? '';
    final value = data[field];
    final extra = data[block['caption']];
    final caption = extra is String ? extra : '';
    final muted = t.bodyMedium!.copyWith(color: p.textMuted, height: 1.5);
    final prose = t.bodyLarge!.copyWith(height: 1.55);
    Future<String?> write(dynamic change, [String? item]) => s.boards.writeSpace(doc, 'actions', {
      'postId': post['id'],
      'contentVersion': doc.contentVersion,
      'widgetId': field,
      'itemId': ?item,
      'value': change,
    });
    Widget section(List<Widget> children, {String? info}) => Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(label, style: t.titleLarge!.copyWith(fontSize: 20, fontWeight: FontWeight.w700)),
                  if ((info ?? caption).isNotEmpty) Text(info ?? caption, style: muted),
                ],
              ),
            ),
          ...children,
        ],
      ),
    );
    Widget picture(String id, {bool small = false}) {
      final url = fileUri(s.serverUrl,id).toString();
      return GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: Stack(
              alignment: Alignment.topRight,
              children: [
                InteractiveViewer(
                  child: hubPicture(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Center(child: Text('사진을 열 수 없어요.')),
                  ),
                ),
                const CloseButton(),
              ],
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: small ? 1.8 : 1.44,
            child: hubPicture(
              url,
              cacheWidth: 1200,
              fit: BoxFit.cover,
              semanticLabel: post['title'],
              errorBuilder: (_, _, _) => ColoredBox(
                color: p.inputFill,
                child: const Center(child: Text('사진을 불러오지 못했어요.')),
              ),
            ),
          ),
        ),
      );
    }

    switch (block['type']) {
      case 'media':
        if (value is Json) {
          if (value['video'] case final String id) {
            final url = fileUri(s.serverUrl,id);
            return ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: p.inputFill,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.62),
                  child: VideoPreview(url, key: ValueKey(url)),
                ),
              ),
            );
          }
          if (value['image'] case final String id) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                picture(id),
                if (caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(caption, style: muted.copyWith(fontSize: 12)),
                  ),
              ],
            );
          }
        }
      case 'title':
        if (value is String) {
          return Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: (isMac ? t.titleLarge! : t.headlineSmall!).copyWith(fontWeight: FontWeight.w700, height: 1.27, letterSpacing: -0.45),
                ),
                if (caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Icon(Symbols.schedule, size: 18, color: p.textMuted),
                        const SizedBox(width: 6),
                        Expanded(child: Text(caption, style: muted)),
                      ],
                    ),
                  ),
              ],
            ),
          );
        }
      case 'text':
        if (value is String && value.isNotEmpty) {
          if (label.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(value, style: muted.copyWith(fontSize: 16)),
            );
          }
          if (value.length <= 24) {
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(label, style: muted),
                  Text(value, style: t.titleMedium),
                ],
              ),
            );
          }
          return section([Text(value, style: prose)]);
        }
      case 'checklist':
        if (value is List && value.isNotEmpty) {
          final checked = List<String>.from(data['checked']);
          final count = value.where((item) => checked.contains(item['id'])).length;
          return section([
            Divider(height: 1, color: p.line),
            for (final (i, item) in value.indexed) ...[
              if (item['group'] != '' && (i == 0 || value[i - 1]['group'] != item['group']))
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 4),
                  child: Text(item['group'], style: t.labelLarge!.copyWith(color: p.textMuted)),
                ),
              CheckboxListTile(
                dense: false,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: p.accent,
                checkboxShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                title: Text(
                  item['text'],
                  style: prose.copyWith(
                    decoration: checked.contains(item['id']) ? TextDecoration.lineThrough : null,
                    color: checked.contains(item['id']) ? p.textMuted : p.text,
                  ),
                ),
                value: checked.contains(item['id']),
                onChanged: s.boards.spaceBusy
                    ? null
                    : (v) async {
                        final error = await write(v, item['id']);
                        if (error != null && context.mounted) _notice(context, error);
                      },
              ),
              Divider(height: 1, indent: 48, color: p.line),
            ],
          ], info: [if (caption.isNotEmpty) caption, '$count / ${value.length}'].join('   ·   '));
        }
      case 'steps':
        if (value is List && value.isNotEmpty && value.every((e) => e is Json)) {
          return section([
            for (final (i, step) in value.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(
                        '${i + 1}',
                        style: t.titleLarge!.copyWith(color: p.text, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(step['text'], style: prose),
                          if (step['image'] case final String id) Padding(padding: const EdgeInsets.only(top: 10), child: picture(id, small: true)),
                          if (step['seconds'] case final int seconds) _Countdown(seconds, key: PageStorageKey('${post['id']}-$i-$seconds')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ]);
        }
      case 'links':
        if (value is List) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final url in value.whereType<String>())
                if (_uri(url) case final uri?)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: p.text),
                      icon: const Icon(Symbols.open_in_new, size: 19),
                      label: Text('$label · ${uri.host.replaceFirst("www.", "")}'),
                      onPressed: () => _visit(context, uri),
                    ),
                  ),
            ],
          );
        }
      case 'platforms':
        if (value is List && value.every((e) => e is Json && e['name'] is String)) {
          return section([
            for (final row in value) ...[
              Divider(height: 1, color: p.line),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(row['name'], style: t.titleMedium),
                subtitle: Text(row['status'], style: muted),
                trailing: _uri(row['url']) == null ? null : const Icon(Symbols.open_in_new, size: 20),
                onTap: _uri(row['url']) == null ? null : () => _visit(context, _uri(row['url'])!),
              ),
            ],
            Divider(height: 1, color: p.line),
          ]);
        }
      case 'review':
        return section([if (value is Json) _Review(value, post['id'], key: ValueKey(value['messageId'])) else Text('아직 검수 요청이 없어요.', style: muted)]);
      case 'note':
        return Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Material(
            color: p.inputFill,
            borderRadius: BorderRadius.circular(14),
            child: ListTile(
              minVerticalPadding: 14,
              title: Text(label),
              subtitle: Text(value == '' ? '다음에 기억할 내용을 적어 두세요.' : value, style: muted),
              trailing: const Icon(Symbols.edit_note),
              onTap: s.boards.spaceBusy
                  ? null
                  : () async {
                      var draft = value as String;
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (context) => ModoriDialog(
                          title: Text(label),
                          form: true,
                          content: LabeledInput(
                            label: null,
                            child: TextFormField(
                              buildCounter: LabeledInput.counter,
                              autofocus: true,
                              minLines: 3,
                              maxLines: 8,
                              maxLength: 8000,
                              initialValue: draft,
                              onChanged: (v) => draft = v,
                            ),
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
                            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('저장')),
                          ],
                        ),
                      );
                      if (saved == true) {
                        final error = await write(draft);
                        if (error != null && context.mounted) _notice(context, error);
                      }
                    },
            ),
          ),
        );
    }
    return const SizedBox.shrink();
  }
}

Uri? _uri(dynamic value) {
  final u = value is String ? Uri.tryParse(value) : null;
  return u != null && u.scheme == 'https' && u.host.isNotEmpty && u.userInfo.isEmpty ? u : null;
}

void _notice(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
Future<void> _visit(BuildContext context, Uri url) async {
  try {
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) _notice(context, '링크를 열 수 없어요.');
}

class _Review extends StatefulWidget {
  const _Review(this.review, this.thread, {super.key});
  final Json review;
  final String thread;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  bool busy = false;
  Future<void> answer(int index) async {
    final s = readApp(context), review = widget.review;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => ModoriDialog(
        title: const Text('검수 응답 보내기'),
        content: Text(review['options'][index]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('${context.assistant.name}에게 보내기')),
        ],
      ),
    );
    if (!mounted || yes != true || widget.review['closed'] || s.chat.roomId != widget.thread) return;
    setState(() => busy = true);
    try {
      await s.chat.conversations!.action(widget.thread, 'answer', {
        'messageId': review['messageId'],
        'indices': [index],
      });
    } catch (_) {
      if (mounted) _notice(context, '응답을 저장하지 못했어요. 최신 검수 상태를 확인해 주세요.');
    } finally {
      await s.chat.syncChat(force: true);
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review, p = context.palette;
    if (r['closed']) {
      return Row(
        children: [
          Icon(Symbols.check_circle, color: p.accent),
          const SizedBox(width: 10),
          Expanded(child: Text(r['answer'] ?? '검수 종료', style: Theme.of(context).textTheme.bodyLarge)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(r['text']),
        const SizedBox(height: 8),
        for (final (i, label) in List<String>.from(r['options']).indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: i == 0
                ? FilledButton(onPressed: busy ? null : () => answer(i), child: Text(label))
                : OutlinedButton(onPressed: busy ? null : () => answer(i), child: Text(label)),
          ),
      ],
    );
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown(this.seconds, {super.key});
  final int seconds;
  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? timer;
  late int remaining = widget.seconds;
  DateTime? end;
  @override
  void initState() {
    super.initState();
    final last = PageStorage.of(context).readState(context, identifier: widget.key);
    if (last is DateTime) {
      remaining = (last.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, widget.seconds);
      if (remaining > 0) start(last);
    }
    if (last is int) remaining = last;
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void start(DateTime until) {
    end = until;
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        remaining = (until.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, widget.seconds);
        if (remaining == 0) {
          stop(0);
          HapticFeedback.mediumImpact();
          _notice(context, '조리 시간이 다 됐어요.');
        }
      });
    });
    PageStorage.of(context).writeState(context, until, identifier: widget.key);
  }

  void stop(int left) {
    timer?.cancel();
    end = null;
    remaining = left;
    PageStorage.of(context).writeState(context, left, identifier: widget.key);
  }

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      TextButton.icon(
        icon: Icon(end == null ? Symbols.timer : Symbols.pause, size: 20),
        label: Text(
          remaining == 0 ? '완료' : '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, "0")} ${end == null ? "시작" : "일시 정지"}',
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
        onPressed: remaining == 0
            ? null
            : () => setState(() {
                if (end == null) {
                  start(DateTime.now().add(Duration(seconds: remaining)));
                } else {
                  stop(remaining);
                }
              }),
      ),
      if (end != null || remaining != widget.seconds)
        IconButton(tooltip: '타이머 초기화', icon: const Icon(Symbols.restart_alt), onPressed: () => setState(() => stop(widget.seconds))),
    ],
  );
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/haptics.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/call/presentation/call_entry.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart' show bubbleRadius, bubbleStyle, messageGap, ownerIndent, ownerInsets, replyGap;
import 'package:modori/features/chat/presentation/files.dart';
import 'package:modori/features/chat/presentation/linked_text.dart';
import 'package:modori/features/chat/presentation/login_field.dart';
import 'package:modori/features/chat/presentation/message_menu.dart';
import 'package:modori/features/chat/presentation/native_blocks.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/presentation/work_thread.dart';
import 'package:modori/features/screens/catalog.dart';

class MessageTile extends StatefulWidget {
  const MessageTile(
    this.message, {
    super.key,
    required this.aboveComposer,
    this.bubbleKey,
    this.preview = false,
    this.localPhotos = const [],
    this.photoAnchor,
    this.fileAnchors = const [],
    this.beforeReply = false,
  });
  final List<ImageProvider> localPhotos;
  final Key? photoAnchor;
  final List<Key> fileAnchors;
  final GlobalKey? bubbleKey;
  final bool aboveComposer, preview;
  /// The next message is the assistant's too.
  final bool beforeReply;
  final ChatMessage message;
  @override
  State<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<MessageTile> {
  static final _visibleText = RegExp(r'[^\s\u200b-\u200d\ufeff]');
  // Keep the anchor stable after the flight so rich content retains its state.
  late final _localPhotos = widget.localPhotos;
  late final GlobalKey? _anchor = widget.bubbleKey;
  final _hero = Object();
  final selected = <int>{};
  bool busy = false;
  ChatMessage get m => widget.message;

  Future<void> submit(String command, Json data) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await readApp(context).chat.act(m, command, data);
    } catch (_) {
      if (mounted) showNotice(context, '반영하지 못했어요. 연결과 답변 상태를 확인해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> enter({bool edit = false}) async {
    final secret = m.login != null;
    final fields = secret
        ? List<Json>.from(m.login!['fields'])
        : <Json>[
            {'name': 'text', 'label': edit ? '메시지' : '답변', 'long': true},
          ];
    final data = await openDialog<Json>(
      context: context,
      builder: (_) => _Entry(
        title: secret
            ? m.text
            : edit
            ? '메시지 수정'
            : '직접 입력',
        fields: fields,
        secret: secret,
        initial: edit ? m.text : '',
      ),
    );
    if (!mounted || data == null) return;
    await submit(edit ? 'edit' : 'answer', secret ? {'values': data} : data);
  }

  Future<void> menu([Offset? at]) async {
    final s = readApp(context);
    if (!isMac) Haptics.play(Touch.hold, Impact.heavy);
    final action = await showMessageMenu(
      context,
      m,
      _hero,
      reply: s.chat.writable,
      thread: s.chat.workThread(m.room) != null,
      MessageTile(m, aboveComposer: true, preview: true),
      at: at,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'reply':
        s.chat.replyTo(m);
      case 'copy':
        await copyChatText(context, m.text);
      case 'select':
        if (isMac) {
          return macSheet(
            context,
            (context) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Align(alignment: Alignment.centerRight, child: CloseButton()),
                Flexible(
                  child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: SelectableText(m.text)),
                ),
              ],
            ),
          );
        }
        await showModalBottomSheet<void>(
          context: context,
          sheetAnimationStyle: Motion.sheet(context),
          useSafeArea: true,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (context) => FractionallySizedBox(
            heightFactor: 0.8,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              child: SelectableText(m.text, style: Theme.of(context).textTheme.bodyLarge),
            ),
          ),
        );
      case 'share':
        final text = [if (m.text.isNotEmpty) m.text, for (final file in m.files) fileUri(s.serverUrl, file['id']).toString()].join('\n');
        await const MethodChannel('modori/alerts').invokeMethod<void>('share', {'text': text});
      case 'edit':
        await enter(edit: true);
      default:
        await submit('react', {'emoji': action});
    }
  }

  Widget surface() => _InputCard(
    m.input!,
    key: ValueKey((m.id, m.closed)),
    server: readApp(context).serverUrl,
    send: m.closed || widget.preview ? null : (_, values) => submit('answer', values),
  );

  // A hub without input surfaces still gets the buttons and the private dialog.
  Widget card() {
    if (!m.closed && m.input != null) return surface();
    if (m.closed) {
      return Text(
        m.answer == null ? '마감됨' : '✓ ${m.answer}',
        style: TextStyle(color: context.palette.accent, fontWeight: FontWeight.w600),
      );
    }
    if (m.login != null) {
      return FilledButton.tonalIcon(onPressed: busy ? null : enter, icon: const Icon(Icons.lock_outline), label: const Text('비공개 입력'));
    }
    final q = m.question!, multi = q['multi'] == true;
    final options = List<String>.from(q['options']);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (index, label) in options.indexed)
          if (multi)
            FilterChip(
              label: Text(label),
              selected: selected.contains(index),
              onSelected: busy
                  ? null
                  : (on) => setState(() {
                      if (on) {
                        selected.add(index);
                      } else {
                        selected.remove(index);
                      }
                    }),
            )
          else
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => submit('answer', {
                      'indices': [index],
                    }),
              child: Text(label),
            ),
        if (multi)
          MetaData(
            metaData: TapImpact.confirm,
            child: FilledButton(
              onPressed: busy || selected.isEmpty ? null : () => submit('answer', {'indices': selected.toList()}),
              child: const Text('선택 완료'),
            ),
          ),
        TextButton(onPressed: busy ? null : enter, child: Text(q['other'] == true ? '직접 입력' : '글로 답하기')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = readApp(context), p = context.palette, t = Theme.of(context).textTheme;
    final style = bubbleStyle(context);
    if (s.chat.readOnly) return _TranscriptBubble(m, style);
    final feed = m.room == 'alerts';
    if (m.order) return WorkOrder(m.text);
    if (m.steps.isNotEmpty) {
      return WorkSteps(m, current: s.chat.room?.state == ThreadState.working && m == s.chat.messages.firstOrNull);
    }
    final lastReply = s.chat.room?.lastReply ?? 0;
    Widget withBadge(Widget child) => DeliveryBadge(
      inline: !m.mine,
      visible: m.delivered && (m.mine ? m.seq > lastReply : m.answer != null && m.seq >= lastReply),
      child: child,
    );
    Widget answer() {
      if (m.answer == null) return card();
      if (m.input == null) return withBadge(card());
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          surface(),
          withBadge(
            Text(
              '✓ 입력 완료',
              style: TextStyle(color: p.accent, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
    }

    // An answered or closed question makes room for its result.
    Widget answerCard() => Resize(of: (m.closed, m.answer != null, m.input != null), child: answer());

    final native = !m.mine && m.blocks.isNotEmpty;
    final caption = native || _visibleText.hasMatch(m.text);
    final embedded = {
      for (final b in m.blocks)
        if (b['type'] == 'image') b['file'],
    };
    final extra = embedded.isEmpty
        ? m.files
        : [
            for (final (i, file) in m.files.indexed)
              if (!embedded.contains(i)) file,
          ];
    final bundle = extra.isNotEmpty
        ? AttachmentBundle(
            extra,
            s.serverUrl,
            mine: m.mine,
            key: caption ? null : _anchor,
            photoAnchor: widget.photoAnchor,
            fileAnchors: widget.fileAnchors,
            localPhotos: _localPhotos,
          )
        : null;
    // Only albums may use both sides of the conversation. Keep the text,
    // actions and reply preview aligned with ordinary bubbles.
    final album = extra.where((file) => (file['contentType'] as String).startsWith('image/')).take(2).length == 2;
    final inset = EdgeInsets.only(left: m.mine ? ownerIndent : 0, right: m.mine || feed ? 0 : 28);
    final attachments = bundle == null
        ? null
        : !caption
        ? withBadge(bundle)
        : Padding(padding: const EdgeInsets.only(bottom: 10), child: bundle);
    // The hub stores the quoted file's own name. Show its label when the quote is loaded.
    final quoted = m.replyTo == null ? null : s.chat.messages.where((parent) => parent.id == m.replyTo).firstOrNull;
    final parts = <Widget>[
      if (quoted?.preview ?? m.replyPreview case final quote?)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: p.accent, width: 2)),
          ),
          padding: const EdgeInsets.only(left: 8),
          child: Text(quote, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
        ),
      ?attachments,
      if (native)
        NativeBlocks(m, key: _anchor, server: s.serverUrl, buttons: m.question == null ? null : answerCard())
      else if (caption)
        if (m.mine)
          withBadge(
            Container(
              key: _anchor,
              padding: ownerInsets,
              decoration: BoxDecoration(color: p.userBubble, borderRadius: BorderRadius.circular(bubbleRadius)),
              child: LinkedText(m.text, style: style.copyWith(color: p.userBubbleText)),
            ),
          )
        else
          RichMessage(
            m.text,
            key: _anchor,
            htmlCards: m.htmlCards,
            app: s,
            server: s.serverUrl,
            style: style.copyWith(color: p.text),
          ),
      if (!native && (m.question != null || m.login != null)) Padding(padding: const EdgeInsets.only(top: 12), child: answerCard()),
      for (final work in m.works) WorkLink(work['id'], title: work['title']),
      if (m.reactions.isNotEmpty) Text(m.reactions.join('  ')),
      if (m.edited) Text('수정됨', style: t.bodySmall),
      // In the thread of a call everything was said in it.
      if (m.spoken case final mark? when mark.interrupted || s.chat.workThread(m.room) == null) CallNote(mark),
    ];
    Widget content = Column(
      crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        for (final part in parts)
          if (album && part != attachments) Padding(padding: inset, child: part) else part,
      ],
    );
    // A reply is plain text on the page. Lifted over the dimmed conversation
    // by the long-press menu, it needs a surface of its own.
    if (widget.preview && !m.mine) content = SoftCard(color: p.card, padding: const EdgeInsets.all(14), child: content);
    final body = GestureDetector(
      onLongPress: widget.preview || isMac ? null : menu,
      onSecondaryTapUp: widget.preview || !isMac ? null : (event) => menu(event.globalPosition),
      child: Padding(
        padding: album ? EdgeInsets.zero : inset,
        // The gap grows when a reply lands below, so the lines above move up smoothly.
        child: AnimatedPadding(
          duration: Motion.of(context, Motion.standard),
          curve: Motion.move,
          padding: EdgeInsets.only(bottom: widget.aboveComposer ? 12 : (widget.beforeReply && !m.mine ? replyGap : messageGap)),
          child: content,
        ),
      ),
    );
    if (widget.preview || Motion.still(context)) return body;
    return Hero(
      tag: _hero,
      createRectTween: (a, b) => RectTween(begin: a, end: b),
      child: body,
    );
  }
}

// Transcript text is inert, including anything that resembles a question,
// an A2UI form, a command or a link in an agent's response.
class _TranscriptBubble extends StatelessWidget {
  const _TranscriptBubble(this.message, this.style);
  final ChatMessage message;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isAssistant = message.author == 'engine';
    final extension = context.assistant.extensionFor(message.room);
    final picture = extensionPicture(extension?['icon']);
    final String name = isAssistant ? context.assistant.name : extension?['speaker'] ?? message.author;
    return Padding(
      padding: EdgeInsets.only(left: isAssistant ? 38 : 0, right: isAssistant ? 0 : 38, bottom: messageGap),
      child: Column(
        crossAxisAlignment: isAssistant ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isAssistant && picture != null) ...[ExtensionPicture(picture, color: p.text), const SizedBox(width: 7)],
              Flexible(child: Text(name, style: Theme.of(context).textTheme.labelLarge)),
            ],
          ),
          const SizedBox(height: 5),
          if (isAssistant)
            DecoratedBox(
              decoration: BoxDecoration(color: p.userBubble, borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                child: Text(message.text, style: style.copyWith(color: p.userBubbleText)),
              ),
            )
          else
            Text(message.text, style: style.copyWith(color: p.text)),
        ],
      ),
    );
  }
}

class _InputCard extends StatefulWidget {
  const _InputCard(this.surface, {super.key, required this.server, required this.send});
  final Json surface;
  final String server;
  final SendAction? send;
  @override
  State<_InputCard> createState() => _InputCardState();
}

// Scrolling away must not lose what was typed. It stays in memory only.
class _InputCardState extends State<_InputCard> with AutomaticKeepAliveClientMixin {
  late final messages = parse();

  List<Map<String, Object?>> parse() {
    try {
      return [surfaceMessage(widget.surface)];
    } catch (_) {
      return const [];
    }
  }

  @override
  bool get wantKeepAlive => widget.send != null;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: ModoriSurface(messages, server: widget.server, send: widget.send),
    );
  }
}

class _Entry extends StatefulWidget {
  const _Entry({required this.fields, required this.initial, required this.secret, required this.title});
  final List<Json> fields;
  final bool secret;
  final String title, initial;
  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  final key = GlobalKey<FormState>();
  final values = <String, String>{};
  @override
  Widget build(BuildContext context) => ModoriDialog(
    title: Text(widget.title),
    form: true,
    content: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final f in widget.fields) ...[
            if (f != widget.fields.first) const SizedBox(height: 16),
            if (widget.secret)
              LoginField(
                name: f['name'],
                label: f['label'],
                optional: f['optional'] == true,
                long: f['long'] == true,
                save: (value) => values[f['name']] = value,
              )
            else
              LabeledInput(
                label: f['label'],
                child: TextFormField(
                  initialValue: widget.initial,
                  maxLines: 6,
                  minLines: 1,
                  validator: (v) => (v ?? '').isEmpty ? '입력해 주세요' : null,
                  onSaved: (v) => values[f['name']] = v ?? '',
                ),
              ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
      MetaData(
        metaData: TapImpact.confirm,
        child: FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) {
              key.currentState!.save();
              Navigator.pop(context, values);
            }
          },
          child: const Text('확인'),
        ),
      ),
    ],
  );
}

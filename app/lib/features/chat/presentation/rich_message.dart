import 'dart:async';

import 'package:modori/features/screens/catalog.dart';
import 'package:modori/features/screens/channel_screen.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2ui_flutter/basic_catalog.dart' as v1;
import 'package:a2ui_flutter/v0_9/basic_catalog.dart' as v09;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:html/parser.dart' as parser;
import 'package:url_launcher/url_launcher.dart';

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/blocks.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart' show bubbleRadius, ownerInsets;
import 'package:modori/features/chat/presentation/html_card.dart';

const _mono = 'JetBrainsMono';

/// Renders an assistant answer: markdown, HTML cards and A2UI surfaces, in message order.
/// Only explicit taps on HTTP(S) links leave the app.
/// With [bubble], text goes in grey bubbles and each A2UI surface stands as its own card beside them,
/// never nested in a bubble (an A2UI card is its own bubble).
class RichMessage extends StatefulWidget {
  const RichMessage(this.text, {super.key, required this.style, this.bubble, this.htmlCards = const [], this.server, this.app});
  final AppState? app;
  final List<Json> htmlCards;
  final String? server;
  final String text;
  final TextStyle style;
  final Color? bubble;

  @override
  State<RichMessage> createState() => _RichMessageState();
}

class _RichMessageState extends State<RichMessage> {
  // Parsed once per text, so an app-wide rebuild keeps each A2UI surface (and anything typed into it).
  late List<Block> _blocks = parseBlocks(widget.text);
  final _legacy = <String, Json>{};

  HtmlCard _card(String source, int index) {
    final info = widget.htmlCards.elementAtOrNull(index) ?? (_legacy[source] ??= _describe(source));
    final thumbnail = info['thumbnail'];
    return HtmlCard(
      title: info['title'] ?? 'HTML',
      summary: info['summary'] ?? '',
      source: source,
      thumbnail: thumbnail == null || widget.server == null ? null : fileUri(widget.server!, thumbnail),
    );
  }

  Json _describe(String source) {
    // Older messages predate server-side previews. A detached parser reads
    // text only and never creates a browser or resolves external resources.
    final doc = parser.parse(source);
    final title = doc.querySelector('title')?.text.trim() ?? doc.querySelector('h1')?.text.trim() ?? 'HTML';
    for (final node in doc.querySelectorAll('script,style,iframe,object,svg,h1')) {
      node.remove();
    }
    final summary = (doc.body?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return {'title': title, 'summary': String.fromCharCodes(summary.runes.take(160))};
  }

  @override
  void didUpdateWidget(RichMessage old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _blocks = parseBlocks(widget.text);
      _legacy.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    int htmlIndex = 0;
    Widget surface(List<Map<String, Object?>> messages, String source) {
      final create = messages.first['createSurface'];
      if (create is Map && create['catalogId'] == catalogId) {
        final id = create['surfaceId'];
        final app = widget.app;
        final api = app?.repository;
        if (app != null && api is ScreensApi && id is String && app.assistant.value.screenTitle(id) != null) {
          return ChannelScreen(
            key: ValueKey(source),
            id: id,
            title: '',
            server: app.serverUrl,
            api: api as ScreensApi,
            revision: app.screenRevision,
            initial: messages,
          );
        }
        return ModoriSurface(messages, key: ValueKey(source), server: widget.server ?? '');
      }
      return _A2ui(messages, key: ValueKey(source), style: style);
    }

    Widget one(Block b) => switch (b) {
      MarkdownBlock(:final text) => MarkdownText(text, style: style),
      HtmlBlock(:final html) => _card(html, htmlIndex++),
      A2uiBlock(:final messages, :final source) => surface(messages, source),
    };
    // Consecutive text blocks share one bubble; an A2UI block breaks the run and stands alone.
    final runs = <List<Block>>[];
    for (final b in _blocks) {
      if (b is A2uiBlock || runs.isEmpty || runs.last.first is A2uiBlock) {
        runs.add([b]);
      } else {
        runs.last.add(b);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, run) in runs.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
            child: run.first is A2uiBlock
                ? one(run.first)
                : _wrap(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (j, b) in run.indexed)
                          Padding(
                            padding: EdgeInsets.only(top: j == 0 ? 0 : 10),
                            child: one(b),
                          ),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }

  Widget _wrap(Widget child) => widget.bubble == null
      ? child
      : Container(
          padding: ownerInsets,
          decoration: BoxDecoration(color: widget.bubble, borderRadius: BorderRadius.circular(bubbleRadius)),
          child: child,
        );
}

class MarkdownText extends StatelessWidget {
  const MarkdownText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final code = style.copyWith(fontFamily: _mono, fontFamilyFallback: const [fontFamily], fontSize: style.fontSize! * 0.82, height: 1.5);
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: style,
      strong: const TextStyle(fontWeight: FontWeight.w700),
      listBullet: style.copyWith(color: p.textMuted),
      h1: style.copyWith(fontSize: style.fontSize! * 1.3, fontWeight: FontWeight.w700),
      h2: style.copyWith(fontSize: style.fontSize! * 1.18, fontWeight: FontWeight.w700),
      h3: style.copyWith(fontWeight: FontWeight.w700),
      code: code.copyWith(backgroundColor: Colors.transparent),
      codeblockDecoration: BoxDecoration(color: p.background.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
      blockquote: style.copyWith(color: p.textMuted),
      blockquoteDecoration: BoxDecoration(color: p.background.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(12)),
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      tableHead: style.copyWith(fontWeight: FontWeight.w700),
      tableBody: style,
      tableBorder: TableBorder.all(color: p.line),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line)),
      ),
      a: style.copyWith(color: p.link, decoration: TextDecoration.underline),
    );
    return MarkdownBody(
      data: text,
      onTapLink: (_, href, _) => openLink(href),
      styleSheet: sheet,
      builders: {'pre': _CodeBlockBuilder(code)},
      softLineBreak: true,
      imageBuilder: (uri, title, alt) => Text('[${alt ?? '그림'}]', style: style.copyWith(color: p.textMuted)),
    );
  }
}

Future<bool> copyChatText(BuildContext context, String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } on PlatformException {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('복사하지 못했어요. 다시 시도해 주세요.')));
    return false;
  }
}

class _CodeBlockBuilder extends MarkdownElementBuilder {
  _CodeBlockBuilder(this.style);
  final TextStyle style;

  @override
  Widget visitElementAfterWithContext(BuildContext context, md.Element element, TextStyle? preferredStyle, TextStyle? parentStyle) {
    // Markdown appends one newline to nonempty code. Keep all user-entered whitespace.
    final raw = element.textContent;
    final code = raw.endsWith('\n') ? raw.substring(0, raw.length - 1) : raw;
    final language = element.children?.whereType<md.Element>().firstOrNull?.attributes['class']?.replaceFirst('language-', '');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  language ?? '코드',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(color: context.palette.textMuted),
                ),
              ),
              _CopyCode(code, key: ValueKey(code)),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Text(code, style: style, softWrap: false),
        ),
      ],
    );
  }
}

class _CopyCode extends StatefulWidget {
  const _CopyCode(this.code, {super.key});
  final String code;

  @override
  State<_CopyCode> createState() => _CopyCodeState();
}

class _CopyCodeState extends State<_CopyCode> {
  Timer? reset;

  Future<void> copy() async {
    if (!await copyChatText(context, widget.code) || !mounted) return;
    reset?.cancel();
    setState(() => reset = Timer(const Duration(seconds: 2), () => setState(() => reset = null)));
  }

  @override
  void dispose() {
    reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: copy,
    style: TextButton.styleFrom(foregroundColor: context.palette.link),
    icon: Icon(reset == null ? Icons.copy_outlined : Icons.check, size: 16),
    label: Text(reset == null ? '복사' : '복사 완료'),
  );
}

class _A2ui extends StatefulWidget {
  const _A2ui(this.messages, {super.key, required this.style});
  final List<Map<String, Object?>> messages;
  final TextStyle style;

  @override
  State<_A2ui> createState() => _A2uiState();
}

class _A2uiState extends State<_A2ui> {
  final _processor = MessageProcessor<ComponentImplementation>(catalogs: [v1.basicCatalog(), v09.basicCatalog()]);
  String? _error;

  @override
  void initState() {
    super.initState();
    try {
      _processor.processMessages([for (final m in widget.messages) _offline(m)]);
      if (_processor.model.allSurfaces.isEmpty) _error = 'A2UI 화면에 그릴 내용이 없어요';
    } on Object catch (e) {
      _error = 'A2UI를 읽지 못했어요: $e';
    }
  }

  @override
  void dispose() {
    _processor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Text(_error!, style: widget.style.copyWith(color: context.palette.textMuted));
    final p = context.palette;
    final theme = Theme.of(context);
    // Card is a Material, which resets text to bodyMedium; match the bubble's text. The card is the
    // surface's own bubble, so it takes the bubble's colour and corners.
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(bodyMedium: widget.style),
        cardTheme: CardThemeData(
          color: p.botBubble,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [for (final s in _processor.model.allSurfaces) A2uiSurface(key: ValueKey(s.id), surface: s)],
      ),
    );
  }
}

const _media = {'Image', 'Video', 'AudioPlayer'};

/// Swaps media components for a text placeholder so an answer never fetches from the network.
Map<String, Object?> _offline(Map<String, Object?> message) {
  final update = message['updateComponents'];
  if (update is! Map || update['components'] is! List) return message;
  return {
    ...message,
    'updateComponents': {
      ...update,
      'components': [
        for (final c in update['components'] as List)
          if (c is Map && _media.contains(c['component']))
            {'id': c['id'], 'component': 'Text', 'text': '[${c['description'] ?? c['component']}]'}
          else
            c,
      ],
    },
  };
}

Future<void> openLink(String? href) async {
  final uri = Uri.tryParse(href ?? '');
  if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

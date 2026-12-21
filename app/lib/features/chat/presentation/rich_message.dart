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
import 'package:modori/features/chat/domain/emphasis.dart';
import 'package:modori/features/chat/domain/link_label.dart';
import 'package:html/parser.dart' as parser;
import 'package:url_launcher/url_launcher.dart';

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/blocks.dart';
import 'package:modori/features/chat/presentation/html_card.dart';

const _mono = 'JetBrainsMono';

/// Renders an assistant answer: markdown, HTML cards and A2UI surfaces, in message order.
/// Only explicit taps on HTTP(S) links leave the app.
/// The text lies flat on the page. Cards, code and A2UI surfaces are white cards between the paragraphs.
class RichMessage extends StatefulWidget {
  const RichMessage(this.text, {super.key, required this.style, this.htmlCards = const [], this.server, this.app});
  final AppState? app;
  final List<Json> htmlCards;
  final String? server;
  final String text;
  final TextStyle style;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [for (final b in _blocks) one(b)],
    );
  }
}

class MarkdownText extends StatelessWidget {
  const MarkdownText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final size = style.fontSize!;
    final code = style.copyWith(fontFamily: _mono, fontFamilyFallback: const [fontFamily], fontSize: size * 0.82, height: 1.5);
    // One step of space between paragraphs, lists and their items, and more above a heading,
    // so a long answer reads in parts. A heading belongs to what follows it.
    final gap = (size * 0.76).roundToDouble();
    EdgeInsets above(double factor) => EdgeInsets.only(top: (size * factor).roundToDouble());
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: style,
      blockSpacing: gap,
      strong: TextStyle(fontWeight: FontWeight.w700, color: style.color),
      em: const TextStyle(fontStyle: FontStyle.italic),
      listBullet: style.copyWith(color: p.textMuted, fontWeight: FontWeight.w600),
      listIndent: (size * 1.3).roundToDouble(),
      listBulletPadding: const EdgeInsets.only(right: 6),
      h1: style.copyWith(fontSize: size * 1.35, fontWeight: FontWeight.w700, height: 1.3, letterSpacing: -0.3),
      h1Padding: above(0.7),
      h2: style.copyWith(fontSize: size * 1.18, fontWeight: FontWeight.w700, height: 1.35, letterSpacing: -0.2),
      h2Padding: above(0.55),
      h3: style.copyWith(fontSize: size * 1.06, fontWeight: FontWeight.w600, height: 1.4),
      h3Padding: above(0.4),
      h4: style.copyWith(fontWeight: FontWeight.w600),
      h4Padding: above(0.3),
      h5: style.copyWith(fontWeight: FontWeight.w600, color: p.textMuted),
      h6: style.copyWith(fontWeight: FontWeight.w600, color: p.textMuted),
      // Inline code sits on the selected fill, a soft tint without an outline, a little larger than block code.
      code: code.copyWith(fontSize: size * 0.88, height: null, color: style.color, backgroundColor: p.selected),
      codeblockDecoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(14), boxShadow: p.cardShadow),
      blockquote: style.copyWith(color: p.textMuted),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: p.textMuted.withValues(alpha: .4), width: 3)),
      ),
      blockquotePadding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
      tableHead: style.copyWith(fontWeight: FontWeight.w700),
      tableBody: style,
      tableBorder: TableBorder(horizontalInside: BorderSide(color: p.line)),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line)),
      ),
      a: style.copyWith(color: p.link, decoration: TextDecoration.underline, decorationColor: p.link.withValues(alpha: .5)),
    );
    return MarkdownBody(
      data: joinKoreanEmphasis(text),
      onTapLink: (_, href, _) => openLink(href),
      styleSheet: sheet,
      builders: {'pre': _CodeBlockBuilder(code)},
      inlineSyntaxes: [ShortLinkSyntax()],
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
    if (context.mounted) showNotice(context, '복사하지 못했어요. 다시 시도해 주세요.');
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
  final _processor = MessageProcessor<ComponentImplementation>(catalogs: [_shown(v1.basicCatalog()), _shown(v09.basicCatalog())]);
  String? _error;

  @override
  void initState() {
    super.initState();
    try {
      _processor.processMessages([for (final m in widget.messages) _offline(m)]);
      if (_processor.model.allSurfaces.isEmpty) _error = '화면에 그릴 내용이 없어요';
    } on Object catch (e) {
      _error = '화면을 읽지 못했어요: $e';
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
    final theme = Theme.of(context);
    // Card is a Material, which resets text to bodyMedium; match the message's text.
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(bodyMedium: widget.style),
        cardTheme: theme.cardTheme.copyWith(margin: EdgeInsets.zero),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [for (final s in _processor.model.allSurfaces) A2uiSurface(key: ValueKey(s.id), surface: s)],
      ),
    );
  }
}

const _inputs = {'TextField', 'CheckBox', 'ChoicePicker', 'Slider', 'DateTimeInput'};

/// Anyone's words can end up in a message. A form drawn by them must not look
/// usable, so nothing can be typed or chosen in it.
CatalogImplementation _shown(CatalogImplementation c) => CatalogImplementation(
  id: c.id,
  components: [
    for (final part in c.components.values)
      if (_inputs.contains(part.name))
        ComponentImplementation(
          name: part.name,
          schema: part.schema,
          allowedParents: part.allowedParents,
          allowedChildren: part.allowedChildren,
          builder: (context, node, props, buildChild) => ExcludeFocus(
            child: IgnorePointer(child: Opacity(opacity: .5, child: part.builder(context, node, props, buildChild))),
          ),
        )
      else
        part,
  ],
  functions: c.functions.values.toList(),
  themeSchema: c.themeSchema,
  schemaId: c.schemaId,
  title: c.title,
  description: c.description,
  protocolVersion: c.protocolVersion,
  instructions: c.instructions,
  definitions: c.definitions,
);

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

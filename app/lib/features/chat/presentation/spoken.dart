import 'package:markdown/markdown.dart' as md;
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/domain/emphasis.dart';
import 'package:modori/features/chat/presentation/blocks.dart';

/// What is read aloud of an answer, one sentence at a time. Code, tables, cards,
/// web addresses and markdown marks are not read. Empty when nothing is left.
List<String> spokenSentences(ChatMessage message) {
  final text = message.blocks.isEmpty
      ? [
          for (final block in parseBlocks(message.text))
            if (block is MarkdownBlock) _plain(block.text),
        ]
      : [
          for (final b in message.blocks)
            switch (b['type']) {
              'heading' => '${b['text']}',
              'text' => _plain('${b['text']}'),
              'checklist' => [for (final item in b['items'] as List) item['text']].join('\n'),
              'key_value' => '${b['key']}, ${b['value'] ?? ''}',
              _ => '',
            },
        ];
  return [
    for (final sentence in text.join('\n').replaceAll(_unread, ' ').split(_end))
      if (_word.hasMatch(sentence)) ..._short(sentence.trim()),
  ];
}

final _unread = RegExp(r'(?:https?://|www\.)\S+|</?[a-z][^<>]*>|[\u200b-\u200d\ufeff]', caseSensitive: false);
final _end = RegExp(r'(?<=[.?!])\s+|\n+');
final _word = RegExp('[가-힣A-Za-z0-9]');

/// A long sentence starts to play sooner in parts.
const _longest = 120;

Iterable<String> _short(String sentence) sync* {
  var rest = sentence;
  while (rest.length > _longest) {
    var cut = rest.lastIndexOf(RegExp(r'[,;:]\s'), _longest - 1) + 1;
    if (cut < _longest ~/ 3) cut = rest.lastIndexOf(' ', _longest);
    if (cut <= 0) cut = _longest;
    final part = rest.substring(0, cut).trim();
    if (_word.hasMatch(part)) yield part;
    rest = rest.substring(cut).trim();
  }
  if (_word.hasMatch(rest)) yield rest;
}

String _plain(String markdown) {
  final out = StringBuffer();
  void read(md.Node node) {
    if (node is! md.Element) {
      out.write(node.textContent);
      return;
    }
    if (const {'pre', 'table', 'img', 'hr', 'input', 'sup'}.contains(node.tag)) return out.write('\n');
    final line = !const {'a', 'code', 'del', 'em', 'strong'}.contains(node.tag);
    if (line) out.write('\n');
    node.children?.forEach(read);
    if (line) out.write('\n');
  }

  md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false).parse(joinKoreanEmphasis(markdown)).forEach(read);
  return out.toString();
}

import 'dart:convert';

import 'package:modori/features/screens/catalog.dart';

/// One renderable piece of a chat message. A message is markdown by default; fenced ```html and
/// ```a2ui blocks (or a whole-message HTML document) switch renderer for that piece.
sealed class Block {
  const Block();
}

final class MarkdownBlock extends Block {
  const MarkdownBlock(this.text);
  final String text;
}

final class HtmlBlock extends Block {
  const HtmlBlock(this.html);
  final String html;
}

/// A2UI messages (v0.9 or v1.0: createSurface, updateComponents, ...), in order.
final class A2uiBlock extends Block {
  const A2uiBlock(this.messages, {required this.source});
  final List<Map<String, Object?>> messages;

  /// The fenced text the messages came from; identifies the surface across rebuilds.
  final String source;
}

final _fence = RegExp(r'^```(html|a2ui)[ \t]*\n([\s\S]*?)\n```[ \t]*$', multiLine: true);
final _htmlDocument = RegExp(r'^\s*(<!doctype html|<html[\s>])', caseSensitive: false);

List<Block> parseBlocks(String text) {
  if (_htmlDocument.hasMatch(text)) return [HtmlBlock(text)];
  final out = <Block>[];
  void markdown(String s) {
    // Leading indentation can itself start a Markdown code block.
    if (s.trim().isNotEmpty) out.add(MarkdownBlock(s));
  }

  var at = 0;
  for (final m in _fence.allMatches(text)) {
    markdown(text.substring(at, m.start));
    final body = m.group(2)!;
    if (m.group(1) == 'html') {
      out.add(HtmlBlock(body));
    } else {
      final messages = _a2uiMessages(body);
      out.add(messages == null ? MarkdownBlock('```json\n$body\n```') : A2uiBlock(messages, source: body));
    }
    at = m.end;
  }
  markdown(text.substring(at));
  return out;
}

/// Accepts a JSON array of messages or one message per line. Null when it isn't valid A2UI-shaped JSON,
/// so the caller shows the raw text instead of an empty surface.
List<Map<String, Object?>>? _a2uiMessages(String body) {
  try {
    final trimmed = body.trim();
    if (trimmed.startsWith('{')) {
      try {
        final doc = jsonDecode(trimmed);
        if (doc is Map && doc['id'] is String && doc['components'] is List) return [surfaceMessage(doc)];
      } on FormatException {
        /* A stream can contain one envelope per line. */
      }
    }
    final raw = trimmed.startsWith('[')
        ? jsonDecode(trimmed) as List
        : [
            for (final line in const LineSplitter().convert(trimmed))
              if (line.trim().isNotEmpty) jsonDecode(line),
          ];
    final messages = [for (final m in raw) (m as Map).cast<String, Object?>()];
    final valid =
        messages.isNotEmpty && messages.every((m) => m['version'] is String) && messages.any((m) => m.containsKey('createSurface'));
    return valid ? messages : null;
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

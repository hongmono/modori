import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:modori/features/chat/domain/arrows.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/domain/lists.dart';
import 'package:modori/features/chat/presentation/rich_message.dart' show openLink;
import 'package:modori/features/chat/presentation/skill_tags.dart';

const _pairs = {')': '(', ']': '[', '}': '{'};

/// Web addresses in plain text. Sentence punctuation after an address and a
/// bracket that closes one opened before it belong to the text around it.
List<TextRange> webLinks(String text) {
  final found = <TextRange>[];
  for (final match in RegExp(r'https?://[^\s<>]+', caseSensitive: false).allMatches(text)) {
    final open = <String>[];
    var end = match.start;
    for (; end < match.end; end++) {
      final char = text[end];
      if (_pairs.containsValue(char)) open.add(char);
      if (_pairs[char] case final opener?) {
        if (open.isEmpty || open.last != opener) break;
        open.removeLast();
      }
    }
    while (text[end - 1] == '.' || text[end - 1] == ',') {
      end--;
    }
    if (Uri.tryParse(text.substring(match.start, end))?.host.isNotEmpty ?? false) found.add(TextRange(start: match.start, end: end));
  }
  return found;
}

/// Text as written, with whole arrows, its lists set in, its web addresses underlined and tappable and its skills marked.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;
  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  late var _shown = withArrows(widget.text);
  var _links = <(TextRange, TapGestureRecognizer)>[];

  void _find() => _links = [
    for (final range in webLinks(_shown))
      (range, TapGestureRecognizer()..onTap = () => openLink(range.textInside(_shown))),
  ];

  void _release() {
    for (final (_, tap) in _links) {
      tap.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(LinkedText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    _shown = withArrows(widget.text);
    _release();
    _find();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parts = listParts(_shown);
    if (parts.length == 1 && parts.single.words == parts.single.start) return _text(0, _shown.length);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (:start, :words, :end) in parts)
          if (words == start)
            _text(start, end)
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // As long as what was written, so that [glyphRect] finds its way.
                Text(_shown.substring(start, words).replaceFirst(RegExp('[-*]'), '•'), style: widget.style),
                Flexible(child: _text(words, end)),
              ],
            ),
      ],
    );
  }

  Widget _text(int start, int end) {
    final text = _shown.substring(start, end);
    final words = Text.rich(TextSpan(children: _spans(start, end)), style: widget.style);
    return mayNameSkill(text) ? SkillTags(text: text, color: widget.style.color!.withValues(alpha: .1), child: words) : words;
  }

  List<TextSpan> _spans(int start, int end) {
    var at = start;
    final spans = <TextSpan>[];
    for (final (range, tap) in _links) {
      if (range.start < start || range.end > end) continue;
      if (range.start > at) spans.add(TextSpan(text: _shown.substring(at, range.start)));
      spans.add(
        TextSpan(
          text: range.textInside(_shown),
          style: TextStyle(decoration: TextDecoration.underline, decorationColor: widget.style.color),
          recognizer: tap,
        ),
      );
      at = range.end;
    }
    if (at < end) spans.add(TextSpan(text: _shown.substring(at, end)));
    return spans;
  }
}

/// Where the characters from [start] to [end] of [text] stand in [root], which draws a [LinkedText] of it.
Rect? glyphRect(RenderBox root, String text, int start, int end) {
  final paragraphs = <RenderParagraph>[];
  void collect(RenderObject node) => node is RenderParagraph ? paragraphs.add(node) : node.visitChildren(collect);
  collect(root);
  final begins = [
    for (final part in listParts(withArrows(text))) ...[part.start, if (part.words > part.start) part.words],
  ];
  if (begins.length != paragraphs.length) return null;
  // An arrow is shorter than what was written.
  final from = withArrows(text.substring(0, start)).length, to = withArrows(text.substring(0, end)).length;
  Rect? found;
  for (final (i, paragraph) in paragraphs.indexed) {
    final length = paragraph.text.toPlainText(includeSemanticsLabels: false).length;
    final a = (from - begins[i]).clamp(0, length), b = (to - begins[i]).clamp(0, length);
    if (b <= a) continue;
    final origin = paragraph.localToGlobal(Offset.zero, ancestor: root);
    for (final box in paragraph.getBoxesForSelection(TextSelection(baseOffset: a, extentOffset: b))) {
      final rect = box.toRect().shift(origin);
      found = found?.expandToInclude(rect) ?? rect;
    }
  }
  return found;
}

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'package:modori/features/chat/domain/arrows.dart';
import 'package:modori/features/chat/domain/commands.dart';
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

/// Text as written, with whole arrows, its web addresses underlined and tappable and its skills marked.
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
  Widget build(BuildContext context) => mayNameSkill(_shown)
      ? SkillTags(text: _shown, color: widget.style.color!.withValues(alpha: .1), child: _text())
      : _text();

  Widget _text() {
    final text = _shown;
    if (_links.isEmpty) return Text(text, style: widget.style);
    var at = 0;
    final spans = <TextSpan>[];
    for (final (range, tap) in _links) {
      if (range.start > at) spans.add(TextSpan(text: text.substring(at, range.start)));
      spans.add(
        TextSpan(
          text: range.textInside(text),
          style: TextStyle(decoration: TextDecoration.underline, decorationColor: widget.style.color),
          recognizer: tap,
        ),
      );
      at = range.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}

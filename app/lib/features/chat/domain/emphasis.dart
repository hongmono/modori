import 'package:markdown/markdown.dart' as md;

/// Joins a bold run to the Korean word it belongs to.
///
/// CommonMark only closes `**` that follows punctuation when whitespace or more
/// punctuation comes after it, so `**캡슐(0.2.16)**은` keeps its stars: a particle
/// sits right behind them. The same holds for an opening `**` after a word and
/// before punctuation, as in `이건**(중요)**`. A zero-width space between the stars
/// and the punctuation counts as a letter to the parser, so the run closes (or
/// opens) as the writer meant, and nothing visible changes.
///
/// Only asterisks are touched: `__` never works inside a word. Fenced code, indented
/// code and inline code stay exactly as written.
String joinKoreanEmphasis(String text) {
  if (!text.contains('**')) return text;
  final lines = text.split('\n');
  String? fence;
  var blankBefore = true, indented = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    final open = fence;
    if (open != null) {
      if (trimmed.startsWith(open) && trimmed.substring(open.length).trim().isEmpty) fence = null;
      continue;
    }
    if (_fence.firstMatch(line) case final m?) {
      fence = m[1]![0] * m[1]!.length;
      continue;
    }
    final blank = trimmed.isEmpty;
    // An indented code block starts after a blank line and continues while indented.
    indented = !blank && _indent.hasMatch(line) && (blankBefore || indented);
    blankBefore = blank;
    if (indented || !line.contains('**')) continue;
    lines[i] = _line(line);
  }
  return lines.join('\n');
}

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');
final _indent = RegExp(r'^( {4}|\t)');
const _zwsp = '\u200B';

/// Hangul syllables and jamo, and the CJK the owner writes beside them.
final _word = RegExp(r'[\u1100-\u11FF\u3130-\u318F\uAC00-\uD7A3\u3040-\u30FF\u4E00-\u9FFF]');

bool _punct(String c) => md.DelimiterRun.unicodePunctuationPattern.hasMatch(c) && c != '*';

String _line(String line) {
  final out = StringBuffer();
  var stars = 0, i = 0;
  while (i < line.length) {
    final c = line[i];
    if (c == '\\' && i + 1 < line.length) {
      out.write(line.substring(i, i + 2));
      i += 2;
      continue;
    }
    if (c == '`') {
      // An inline code span runs to the next run of as many backticks.
      var n = 0;
      while (i + n < line.length && line[i + n] == '`') {
        n++;
      }
      final ticks = '`' * n;
      var end = line.indexOf(ticks, i + n);
      while (end != -1 && end + n < line.length && line[end + n] == '`') {
        end = line.indexOf(ticks, end + n + 1);
      }
      final stop = end == -1 ? i + n : end + n;
      out.write(line.substring(i, stop));
      i = stop;
      continue;
    }
    if (c == '*') {
      var n = 0;
      while (i + n < line.length && line[i + n] == '*') {
        n++;
      }
      if (n != 2) {
        // A single star or a longer run is left to the parser.
        out.write('*' * n);
        i += n;
        continue;
      }
      final before = i == 0 ? '' : line[i - 1];
      final after = i + 2 < line.length ? line[i + 2] : '';
      final closing = stars.isOdd;
      if (closing && before.isNotEmpty && _punct(before) && after.isNotEmpty && _word.hasMatch(after)) {
        out.write('$_zwsp**');
      } else if (!closing && before.isNotEmpty && _word.hasMatch(before) && after.isNotEmpty && _punct(after)) {
        out.write('**$_zwsp');
      } else {
        out.write('**');
      }
      stars++;
      i += 2;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

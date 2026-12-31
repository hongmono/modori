/// A mark at the start of a line: `- `, `* ` or `1. `. Two digits at most, and no
/// second number after it, so that dates stay text.
final _item = RegExp(r'^( *)(?:([-*])|(\d{1,2})\.(?! *\d+\.(?: |$))) +');
final _fence = RegExp(r'^ *(?:```|~~~)');

/// A part of a message from [start] to [end]: an item of a list, whose words
/// begin at [words], or the lines between items, where [words] is [start].
typedef ListPart = ({int start, int words, int end});

/// The parts of [text] in order. The line break between two parts belongs to neither.
List<ListPart> listParts(String text) {
  final parts = <ListPart>[];
  var code = false, at = 0;
  int? plain;
  for (final line in text.split('\n')) {
    if (_fence.hasMatch(line)) code = !code;
    final mark = code ? null : _item.firstMatch(line);
    if (mark == null || mark.end == line.length) {
      plain ??= at;
    } else {
      if (plain != null) parts.add((start: plain, words: plain, end: at - 1));
      plain = null;
      parts.add((start: at, words: at + mark.end, end: at + line.length));
    }
    at += line.length + 1;
  }
  if (plain != null) parts.add((start: plain, words: plain, end: text.length));
  return parts;
}

/// What a line break at [at] in [text] does in a list: it begins the next item,
/// or ends the list on an item without words. [from] is where the text is
/// replaced instead of [at]. Null outside a list.
({int from, String insert})? continueList(String text, int at) {
  final start = text.lastIndexOf('\n', at - 1 < 0 ? 0 : at - 1) + 1;
  if (at < start || text.substring(0, start).split('\n').where(_fence.hasMatch).length.isOdd) return null;
  final before = text.substring(start, at);
  final mark = _item.firstMatch(before);
  if (mark == null) return null;
  final stop = text.indexOf('\n', at);
  final after = text.substring(at, stop < 0 ? text.length : stop);
  if (mark.end == before.length && after.trim().isEmpty) return (from: start, insert: '');
  final number = int.tryParse(mark[3] ?? '');
  if (number == 99) return null;
  return (from: at, insert: '\n${mark[1]}${number == null ? mark[2] : '${number + 1}.'} ');
}

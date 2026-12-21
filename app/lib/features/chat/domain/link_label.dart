import 'package:markdown/markdown.dart' as md;

/// How a bare web address reads in an answer: the site and a short path.
/// `https://github.com/hongmono/modori/releases/tag/v0.2.17` reads
/// `github.com/hongmono/…/v0.2.17`. The link itself keeps the whole address.
String linkLabel(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return url;
  final host = uri.host.startsWith('www.') ? uri.host.substring(4) : uri.host;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  var cut = uri.hasQuery || uri.hasFragment;
  var path = segments.map((s) => '/$s').join();
  if ('$host$path'.length > 32 && segments.length > 2) {
    path = '/${segments.first}/…/${segments.last}';
  }
  if ('$host$path'.length > 40 && segments.isNotEmpty) {
    final last = segments.last;
    final shown = path.substring(0, path.length - last.length);
    path = '$shown${String.fromCharCodes(last.runes.take(16))}';
    cut = cut || last.runes.length > 16;
  }
  return cut ? '$host$path…' : '$host$path';
}

/// A bare `http(s)://` address in an answer becomes a link that shows
/// [linkLabel] and opens the whole address. It replaces the GitHub autolink
/// for web addresses; `www.` and e-mail addresses keep that one.
class ShortLinkSyntax extends md.InlineSyntax {
  ShortLinkSyntax() : super(r'https?://[^\s<]*[^\s<?!.,:*_~]', caseSensitive: false);

  // Same rule as the GitHub extension: a link starts a line or follows a space or one of these.
  static const _before = {'\n', ' ', '\t', '*', '_', '~', '(', '>'};
  static final _escape = RegExp('%[0-9A-Fa-f]{2}');

  @override
  bool tryMatch(md.InlineParser parser, [int? startMatchPos]) {
    final at = startMatchPos ?? parser.pos;
    if (at > 0 && !_before.contains(parser.source[at - 1])) return false;
    final match = pattern.matchAsPrefix(parser.source, at);
    if (match == null) return false;
    parser.writeText();
    return onMatch(parser, match);
  }

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    var url = match[0]!;
    // A closing parenthesis without its opening one belongs to the sentence.
    while (url.endsWith(')') && ')'.allMatches(url).length > '('.allMatches(url).length) {
      url = url.substring(0, url.length - 1);
    }
    final href = url.splitMapJoin(_escape, onMatch: (m) => m[0]!, onNonMatch: Uri.encodeFull);
    parser
      ..addNode(md.Element.text('a', linkLabel(url))..attributes['href'] = href)
      ..consume(url.length);
    return true;
  }
}

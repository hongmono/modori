/// How a bare web address reads in an answer: the site and a short path.
/// `https://github.com/example/project/releases/tag/v1.2.3` reads
/// `github.com/example/…/v1.2.3`. The link itself keeps the whole address.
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

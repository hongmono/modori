/// Chat shows attachments as their kind and number, like image1.png or
/// file2.pdf, instead of the local file names. The stored name stays the
/// same for opening, saving and sharing.
library;

const _images = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'heic', 'heif', 'avif', 'bmp'};
const _videos = {'mp4', 'mov', 'm4v', 'webm', 'mkv'};
const _audio = {'mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'opus', 'flac'};

const _extensions = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/heic': 'heic',
  'image/heif': 'heif',
  'image/avif': 'avif',
  'image/bmp': 'bmp',
  'video/mp4': 'mp4',
  'video/quicktime': 'mov',
  'video/webm': 'webm',
  'audio/mpeg': 'mp3',
  'audio/mp4': 'm4a',
  'audio/aac': 'aac',
  'audio/wav': 'wav',
  'audio/ogg': 'ogg',
  'application/pdf': 'pdf',
  'application/json': 'json',
  'application/zip': 'zip',
  'text/plain': 'txt',
  'text/html': 'html',
  'text/markdown': 'md',
  'text/csv': 'csv',
};

/// The lower-case extension of [name], without a dot, or null.
String? _extension(String? name) {
  if (name == null) return null;
  final base = name.trim().split(RegExp(r'[/\\]')).last;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return null;
  final ext = base.substring(dot + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext) ? ext : null;
}

String _kind(String? ext, String? type) {
  final mime = type?.toLowerCase() ?? '';
  for (final kind in ['image', 'video', 'audio']) {
    if (mime.startsWith('$kind/')) return kind;
  }
  if (_images.contains(ext)) return 'image';
  if (_videos.contains(ext)) return 'video';
  if (_audio.contains(ext)) return 'audio';
  return 'file';
}

/// Labels in order, numbered per kind: image1.png, image2.jpg, file1.pdf.
List<String> attachmentLabels(Iterable<({String? name, String? type})> files) {
  final counts = <String, int>{};
  return [
    for (final file in files)
      () {
        final ext = _extension(file.name) ?? _extensions[file.type?.toLowerCase().split(';').first.trim()];
        final kind = _kind(ext, file.type);
        final number = counts[kind] = (counts[kind] ?? 0) + 1;
        return ext == null ? '$kind$number' : '$kind$number.$ext';
      }(),
  ];
}

/// Labels for attachments as the hub sends them.
List<String> fileLabels(List<Map<String, dynamic>> files) =>
    attachmentLabels([for (final file in files) (name: file['filename'] as String?, type: file['contentType'] as String?)]);

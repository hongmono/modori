import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:modori/core/generated/api.dart' as core;

typedef AttachmentReader = Future<Uint8List> Function(Uri url, bool excerpt, int limit);

Uri fileUri(String base, Object id) => Uri.parse(base).replace(pathSegments: ['v1', 'files', id.toString()]);

Future<Uint8List> readAttachment(Uri url, {bool excerpt = false, int limit = 110 * 1024 * 1024}) {
  final override = Zone.current[AttachmentReader] as AttachmentReader?;
  return override?.call(url, excerpt, limit) ?? core.attachment(url: url.toString(), excerpt: excerpt, limit: limit);
}

/// Pictures of channels stay on this device. What is under one address never changes.
abstract final class KeptIcons {
  /// Null keeps nothing.
  static Directory? folder;

  static File? _file(String id) => folder == null || !RegExp(r'^[\w-]+$').hasMatch(id) ? null : File('${folder!.path}/$id');

  static Future<Uint8List> read(Uri url, {int limit = 10 << 20}) async {
    final file = _file(url.pathSegments.last);
    try {
      if (file != null) return await file.readAsBytes();
    } on FileSystemException {
      // Not here yet.
    }
    final bytes = await readAttachment(url, limit: limit);
    try {
      if (file != null) {
        await file.parent.create(recursive: true);
        // Another window may read it at the same time.
        final part = File('${file.path}.${identityHashCode(bytes)}$pid.part');
        await part.writeAsBytes(bytes, flush: true);
        await part.rename(file.path);
      }
    } on FileSystemException {
      // A full disk must not hide the picture.
    }
    return bytes;
  }

  static Future<void> forget(String id) async {
    try {
      await _file(id)?.delete();
    } on FileSystemException {
      // It was never kept.
    }
  }

  /// Drops what the hub no longer has.
  static Future<void> only(Set<String> ids) async {
    try {
      await for (final file in folder?.list() ?? const Stream<FileSystemEntity>.empty()) {
        final id = file.uri.pathSegments.last;
        if (!ids.contains(id) && !id.endsWith('.part')) await file.delete();
      }
    } on FileSystemException {
      // Nothing was kept yet.
    }
  }
}

/// Why a Rive file must not reach the renderer, in words for the owner.
Future<String?> riveProblem(Uint8List bytes) => core.checkRive(bytes: bytes);

Stream<Uint8List> exportAttachment(Uri url) async* {
  if (Zone.current[AttachmentReader] != null) {
    yield await readAttachment(url);
    return;
  }
  final file = await core.openAttachment(url: url.toString());
  try {
    while (true) {
      final bytes = await file.nextChunk();
      if (bytes == null) break;
      yield bytes;
    }
  } finally {
    file.dispose();
  }
}

/// Seeking and codec negotiation belong to the OS media player.
VideoPlayerController playMedia(Uri url) => VideoPlayerController.networkUrl(url);

class HubImage extends ImageProvider<HubImage> {
  const HubImage(this.url, {this.streamToDisk = false, this.keep = false});
  final bool streamToDisk;

  /// For [KeptIcons].
  final bool keep;
  final String url;
  @override
  Future<HubImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(HubImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);
  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    // Large files otherwise occupy a Vec, a Dart byte array and an engine
    // buffer at once. Map a private temporary file for the bounded decoder.
    if (streamToDisk) {
      final dir = await Directory.systemTemp.createTemp('attachment-');
      try {
        final file = File('${dir.path}/image');
        var total = 0;
        await exportAttachment(Uri.parse(url))
            .map<List<int>>((chunk) {
              total += chunk.length;
              if (total > 110 << 20) throw const FormatException();
              return chunk;
            })
            .pipe(file.openWrite());
        return await decode(await ui.ImmutableBuffer.fromFilePath(file.path));
      } finally {
        await dir.delete(recursive: true);
      }
    }
    final uri = Uri.parse(url);
    final bytes = await (keep ? KeptIcons.read(uri) : readAttachment(uri));
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      if (keep) await KeptIcons.forget(uri.pathSegments.last);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is HubImage && other.url == url;
  @override
  int get hashCode => url.hashCode;
}

Image hubPicture(
  String url, {
  int cacheWidth = 768,
  BoxFit? fit,
  Alignment alignment = Alignment.center,
  String? semanticLabel,
  ImageErrorWidgetBuilder? errorBuilder,
}) => Image(
  image: ResizeImage(HubImage(url), width: cacheWidth, height: cacheWidth, policy: ResizeImagePolicy.fit),
  fit: fit,
  alignment: alignment,
  semanticLabel: semanticLabel,
  errorBuilder: errorBuilder,
);

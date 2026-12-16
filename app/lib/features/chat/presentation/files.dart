import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:modori/core/ui/visible_surface.dart';
import 'package:flutter/services.dart';

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';
import 'package:modori/features/chat/presentation/audio_clip.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/html_card.dart';
import 'package:modori/features/chat/presentation/video_preview.dart';

export 'package:modori/features/chat/presentation/video_preview.dart' show VideoFrame, VideoPreview;

part 'package:modori/features/chat/presentation/image_album.dart';

Uri _url(Json file, String server) => fileUri(server, file['id']);

ImageProvider _image(Json file, String server, int limit) =>
    ResizeImage(
      HubImage(_url(file, server).toString(), streamToDisk: (file['size'] as int? ?? 0) >= 4 << 20),
      width: limit,
      height: limit,
      policy: ResizeImagePolicy.fit,
    );

enum _Action { open, save, share }

Future<void> _export(BuildContext context, Json file, String server, [_Action action = _Action.save]) async {
  const channel = MethodChannel('modori/alerts');
  final name = (file['filename'] as String?)?.trim();
  final type = file['contentType'] as String;
  File? temporary;
  try {
    final bytes = exportAttachment(_url(file, server));
    if (action != _Action.save) {
      temporary = File((await channel.invokeMethod<String>('newShare', {'type': type}))!);
      await bytes.cast<List<int>>().pipe(temporary.openWrite());
      if (!context.mounted) return;
      final args = {'path': temporary.path, 'name': name, 'type': type};
      if (action == _Action.open) {
        await composerChannel.invokeMethod<void>('open', args);
      } else {
        await channel.invokeMethod<void>('shareImage', args);
      }
      temporary = null; // Keep the URI readable while the receiving app imports the file.
    } else {
      final result = await FilePicker.saveFileFromStream(
        fileName: name == null || name.isEmpty ? 'modori-image' : name,
        mimeType: type,
        data: bytes,
      );
      if (context.mounted && result != null) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('파일을 저장했어요.')));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (action) {
            _Action.share => '이미지를 공유하지 못했어요.',
            _Action.open => '이 파일을 열 수 없어요.',
            _Action.save => '파일 저장에 실패했어요. 연결을 확인해 주세요.',
          }),
        ),
      );
    }
  } finally {
    if (temporary != null && await temporary.exists()) await temporary.delete();
  }
}

/// Chat attachments share one block above the caption, aligned with their sender.
/// Each visible preview is also a landing surface for the composer transition.
class AttachmentBundle extends StatelessWidget {
  const AttachmentBundle(
    this.files,
    this.server, {
    super.key,
    required this.mine,
    this.photoAnchor,
    this.fileAnchors = const [],
    this.localPhotos = const [],
  });
  final bool mine;
  final List<Json> files;
  final String server;
  final Key? photoAnchor;
  final List<Key> fileAnchors;
  final List<ImageProvider> localPhotos;

  @override
  Widget build(BuildContext context) {
    final images = <Json>[], docs = <Json>[];
    for (final file in files) {
      ((file['contentType'] as String).startsWith('image/') ? images : docs).add(file);
    }
    final p = context.palette;
    final grouped = docs.isNotEmpty && files.length > 1;
    final album = images.length > 1;
    return Container(
      constraints: album ? null : const BoxConstraints(maxWidth: 292),
      padding: grouped && !album ? const EdgeInsets.all(8) : EdgeInsets.zero,
      decoration: grouped ? BoxDecoration(color: p.botBubble, borderRadius: BorderRadius.circular(22)) : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (images.length > 1)
            ImageAlbum(images, server, photoAnchor: photoAnchor, localPhotos: localPhotos, owner: mine)
          else if (images.isNotEmpty)
            Attachment(images.single, server, photoAnchor: photoAnchor, localPhoto: localPhotos.firstOrNull),
          for (final (i, file) in docs.indexed)
            Padding(
              padding: album
                  ? EdgeInsets.fromLTRB(8, 6, 8, i == docs.length - 1 ? 8 : 0)
                  : EdgeInsets.only(top: i == 0 && images.isEmpty ? 0 : 6),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: grouped ? 276 : 292),
                child: Attachment(file, server, key: i < fileAnchors.length ? fileAnchors[i] : null),
              ),
            ),
        ],
      ),
    );
  }
}

class Attachment extends StatelessWidget {
  const Attachment(this.file, this.server, {super.key, this.photoAnchor, this.localPhoto});
  final Key? photoAnchor;
  final ImageProvider? localPhoto;
  final Json file;
  final String server;
  Uri get url => _url(file, server);

  @override
  Widget build(BuildContext context) {
    final type = file['contentType'] as String;
    final video = type.startsWith('video/');
    final image = type.startsWith('image/');
    final size = file['size'] as int?;
    final name = file['filename'] as String? ?? '첨부 파일';
    final length = size == null
        ? ''
        : size < 1048576
        ? '${(size / 1024).ceil()} KB'
        : '${(size / 1048576).toStringAsFixed(1)} MB';
    void open() => showAttachment(
      context,
      Stack(
        alignment: Alignment.topRight,
        children: [
          InteractiveViewer(
            child: Image(
              image: _image(file, server, 2600),
              fit: BoxFit.contain,
              frameBuilder: (_, child, frame, _) => frame != null
                  ? child
                  : Image(image: _image(file, server, 584), fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              errorBuilder: (_, _, _) => const Text('이미지를 열 수 없어요.'),
            ),
          ),
          if (isMac)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Material(color: context.palette.card, shape: const CircleBorder(), child: const CloseButton()),
            )
          else
            const CloseButton(),
        ],
      ),
    );
    final p = context.palette;
    if (image) {
      return InkWell(
        onTap: file['id'] == null ? null : open,
        borderRadius: BorderRadius.circular(16),
        child: ClipRRect(
          key: photoAnchor,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: 292,
            height: 190,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: file['id'] == null ? localPhoto! : _image(file, server, 584),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  frameBuilder: localPhoto == null || file['id'] == null
                      ? null
                      : (_, child, frame, _) =>
                            frame == null ? Image(image: localPhoto!, fit: BoxFit.cover, errorBuilder: (_, _, _) => child) : child,
                  errorBuilder: (_, _, _) => ColoredBox(color: p.botBubble, child: const Icon(Icons.broken_image_outlined)),
                ),
                Positioned(
                  bottom: 6,
                  left: 6,
                  right: 6,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: DecoratedBox(
                      decoration: const ShapeDecoration(color: Colors.black54, shape: StadiumBorder()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final html = type == 'text/html' || RegExp(r'\.html?$', caseSensitive: false).hasMatch(name);
    final text =
        type.startsWith('text/') ||
        type == 'application/json' ||
        RegExp(r'\.(txt|md|csv|log|json|ya?ml|xml|tsv)$', caseSensitive: false).hasMatch(name);
    final preview = file['htmlPreview'] as Json?;
    final header = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(
            html
                ? Icons.code
                : video
                ? Icons.movie_outlined
                : text
                ? Icons.description_outlined
                : Icons.insert_drive_file_outlined,
            color: p.link,
            size: 22,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.text, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 6),
          Text(length, style: Theme.of(context).textTheme.bodySmall),
          if (html) ...[const SizedBox(width: 6), const Icon(Icons.open_in_full, size: 16)],
        ],
      ),
    );
    final available = file['id'] != null;
    return Material(
      color: p.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: p.text.withValues(alpha: .27)),
      ),
      child: available && audioAttachment(type, name)
          ? AudioClip(url, name, type, key: ValueKey(url))
          : html && available
          ? HtmlCard(
              url: url,
              title: preview?['title'] ?? name,
              size: size,
              summary: preview?['summary'] ?? length,
              thumbnail: preview?['thumbnail'] == null ? null : fileUri(server, preview!['thumbnail']),
            )
          : InkWell(
              onTap: !available
                  ? null
                  : video
                  ? () => showVideo(context, url)
                  : text
                  ? () => showAttachment(context, _TextPreview(url, name, () => _export(context, file, server, _Action.open)))
                  : () => openExternalFile(context, name, () => _export(context, file, server, _Action.open)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (video && available) _VideoCover(url, key: ValueKey(url)),
                  header,
                  if (text && available) _Excerpt(url, key: ValueKey(url)),
                ],
              ),
            ),
    );
  }
}

class _VideoCover extends StatefulWidget {
  const _VideoCover(this.url, {super.key});
  final Uri url;
  @override
  State<_VideoCover> createState() => _VideoCoverState();
}

class _VideoCoverState extends State<_VideoCover> {
  late final thumbnail = composerChannel.invokeMethod<Uint8List>('videoThumbnail', {'url': widget.url.toString()});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => showVideo(context, widget.url, poster: thumbnail),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: const Color(0xff272729),
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            FutureBuilder(
              future: thumbnail,
              builder: (context, snapshot) => snapshot.hasData
                  ? Image.memory(snapshot.data!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())
                  : const SizedBox.shrink(),
            ),
            const Center(
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                radius: 23,
                child: Icon(Icons.play_arrow_rounded, size: 32, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Excerpt extends StatefulWidget {
  const _Excerpt(this.url, {super.key});
  final Uri url;
  @override
  State<_Excerpt> createState() => _ExcerptState();
}

class _ExcerptState extends State<_Excerpt> {
  late final excerpt = fileText(widget.url, excerpt: true);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: excerpt,
    builder: (context, snapshot) {
      final preview = snapshot.data;
      if (preview == null || preview.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(13, 0, 13, 12),
        child: Text(
          preview,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, height: 1.4, color: context.palette.textMuted),
        ),
      );
    },
  );
}

class _TextPreview extends StatefulWidget {
  const _TextPreview(this.url, this.name, this.open);
  final VoidCallback open;
  final Uri url;
  final String name;
  @override
  State<_TextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<_TextPreview> {
  late final text = fileText(widget.url);
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ListTile(
        title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const CloseButton(),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: FutureBuilder(
            future: text,
            builder: (_, snapshot) => snapshot.hasError
                ? TextButton.icon(onPressed: widget.open, icon: const Icon(Icons.open_in_new), label: const Text('다른 앱으로 열기'))
                : snapshot.hasData
                ? SelectableText(snapshot.data!)
                : const CircularProgressIndicator(),
          ),
        ),
      ),
    ],
  );
}

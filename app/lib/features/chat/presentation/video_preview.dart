import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';

Future<void> showVideo(BuildContext context, Uri url, {bool local = false, Future<Uint8List?>? poster}) => showAttachment(
  context,
  Stack(
    alignment: Alignment.topRight,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: VideoPreview(url, local: local, poster: poster),
      ),
      const Positioned(
        top: 14,
        right: 14,
        child: CircleAvatar(
          radius: 20,
          backgroundColor: Colors.black54,
          child: CloseButton(color: Colors.white),
        ),
      ),
    ],
  ),
);

class VideoPreview extends StatefulWidget {
  const VideoPreview(this.url, {super.key, this.poster, this.local = false});
  final Future<Uint8List?>? poster;
  final bool local;
  final Uri url;
  @override
  State<VideoPreview> createState() => _PreviewState();
}

class _PreviewState extends State<VideoPreview> {
  late final VideoPlayerController player = widget.local
      ? VideoPlayerController.file(File.fromUri(widget.url))
      : playMedia(widget.url);
  late final Future<void> ready = player.initialize();
  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: ready,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Padding(padding: EdgeInsets.all(40), child: Text('영상을 재생할 수 없어요.'));
      if (snapshot.connectionState != ConnectionState.done) {
        return VideoFrame(
          loading: widget.poster == null
              ? null
              : FutureBuilder(
                  future: widget.poster,
                  builder: (_, frame) => frame.hasData
                      ? Image.memory(frame.data!, fit: BoxFit.contain, errorBuilder: (_, _, _) => const CircularProgressIndicator())
                      : const CircularProgressIndicator(),
                ),
        );
      }
      return VideoFrame(
        aspectRatio: player.value.aspectRatio,
        video: VideoPlayer(player),
        controls: Row(
          children: [
            ValueListenableBuilder(
              valueListenable: player,
              builder: (_, v, _) =>
                  IconButton(icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow), onPressed: v.isPlaying ? player.pause : player.play),
            ),
            Expanded(
              child: VideoProgressIndicator(
                player,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Reserve the transport row before metadata arrives. Animate the viewport
/// itself so even intermediate frames contain the entire video.
class VideoFrame extends StatelessWidget {
  const VideoFrame({super.key, this.aspectRatio, this.video, this.controls, this.loading});
  final double? aspectRatio;
  final Widget? video, controls, loading;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final ratio = aspectRatio;
            final height = ratio == null ? 112.0 : bounds.maxWidth / ratio;
            return TweenAnimationBuilder<double>(
              tween: Tween(end: math.min(height, bounds.maxHeight)),
              duration: Motion.of(context, Motion.standard),
              curve: Motion.move,
              builder: (_, h, child) => SizedBox(width: bounds.maxWidth, height: h, child: child),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: ratio == null
                        ? loading ?? const CircularProgressIndicator()
                        : AspectRatio(
                            aspectRatio: ratio,
                            child: ClipRect(child: video),
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      SizedBox(height: 48, child: controls),
    ],
  );
}

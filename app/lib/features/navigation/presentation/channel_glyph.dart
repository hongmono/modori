import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:rive/rive.dart' as rive;

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/navigation/presentation/rive_picture.dart';

/// Names are stored on the hub. Keep them when changing the drawn symbol.
const channelIcons = <String, (IconData, String)>{
  'chat': (Symbols.chat_bubble, '말풍선'),
  'home': (Symbols.home, '집'),
  'cooking': (Symbols.cooking, '냄비'),
  'movie': (Symbols.movie, '필름'),
  'book': (Symbols.menu_book, '책'),
  'star': (Symbols.star, '별'),
  'heart': (Symbols.favorite, '하트'),
  'music': (Symbols.music_note, '음표'),
  'camera': (Symbols.photo_camera, '카메라'),
  'bag': (Symbols.shopping_bag, '가방'),
  'plane': (Symbols.flight, '비행기'),
  'dumbbell': (Symbols.fitness_center, '덤벨'),
  'briefcase': (Symbols.work, '서류가방'),
  'calendar': (Symbols.calendar_month, '달력'),
  'chart': (Symbols.monitoring, '차트'),
  'leaf': (Symbols.eco, '잎'),
  'paw': (Symbols.pets, '발바닥'),
  'wand': (Symbols.wand_stars, '마법봉'),
};

/// What a row shows until the owner picks a picture.
Widget defaultGlyph(AppState app, String id, {required String kind, required double size, required Color color}) {
  final look = app.assistant.value.extensionFor(id)?['icon'];
  final picture = extensionPicture(look);
  if (picture != null) return ExtensionPicture(picture, size: size);
  final icon = extensionSymbol(look) ?? switch (kind) {
    'forum' => Symbols.forum,
    'space' => app.boards.summary(id)?.pinned == true ? Symbols.push_pin : Symbols.dashboard,
    'tasks' => Symbols.checklist,
    'screen' => Symbols.dashboard,
    'alerts' => Symbols.notifications,
    'main' => Symbols.chat_bubble,
    _ => Symbols.tag,
  };
  return Icon(icon, color: color, size: size);
}

/// A file picked on this device and not uploaded yet.
typedef PickedPicture = ({String name, String type, Uint8List bytes});

/// Every picture occupies the same square, whatever its source.
class ChannelGlyph extends StatelessWidget {
  const ChannelGlyph(this.icon, {super.key, required this.size, required this.color, required this.fallback, this.picked});
  final ChannelIcon? icon;
  final PickedPicture? picked;
  final double size;
  final Color color;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon, picked = this.picked;
    final known = channelIcons[icon?.name]?.$1;
    final url = icon?.file == null ? null : fileUri(readApp(context).serverUrl, icon!.file!.split('/').last).toString();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: picked != null || url != null
            ? _Upload(
                key: ValueKey(picked ?? url),
                url: url,
                bytes: picked?.bytes,
                rive: (picked?.type ?? icon?.type) == 'riv',
                size: size,
                fallback: fallback,
              )
            : known != null
            ? Icon(known, size: size, color: color)
            : fallback,
      ),
    );
  }
}

class _Upload extends ConsumerStatefulWidget {
  const _Upload({super.key, required this.url, required this.bytes, required this.rive, required this.size, required this.fallback});
  final String? url;
  final Uint8List? bytes;
  final bool rive;
  final double size;
  final Widget fallback;
  @override
  ConsumerState<_Upload> createState() => _UploadState();
}

class _UploadState extends ConsumerState<_Upload> {
  bool failed = false;
  int attempt = 0;

  @override
  Widget build(BuildContext context) {
    // A picture missed while offline is fetched again once the hub answers.
    ref.listen(chatProvider.select((s) => s.error), (before, next) {
      if (before != null && next == null && failed) {
        setState(() {
          failed = false;
          attempt++;
        });
      }
    });
    final bytes = widget.bytes;
    return _Motion(
      key: ValueKey(attempt),
      child: widget.rive
          ? _RivePlayer(url: widget.url, bytes: bytes, size: widget.size, fallback: widget.fallback, onFailed: () => failed = true)
          : _Rounded(
              widget.size,
              Image(
                image: ResizeImage(
                  bytes == null ? HubImage(widget.url!) : MemoryImage(bytes) as ImageProvider,
                  width: 256,
                  height: 256,
                  policy: ResizeImagePolicy.fit,
                ),
                width: widget.size,
                height: widget.size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) {
                  failed = true;
                  return widget.fallback;
                },
              ),
            ),
    );
  }
}

class _Rounded extends StatelessWidget {
  const _Rounded(this.size, this.child);
  final double size;
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(size * .26), child: child);
}

/// Stops its subtree on the current frame whenever nobody can see it move.
class _Motion extends ConsumerStatefulWidget {
  const _Motion({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<_Motion> createState() => _MotionState();
}

class _MotionState extends ConsumerState<_Motion> {
  final _scrolls = <ScrollPosition>[];
  ScrollableState? _outer;
  bool onscreen = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _release();
    var scrollable = context.findAncestorStateOfType<ScrollableState>();
    while (scrollable != null) {
      _outer = scrollable;
      _scrolls.add(scrollable.position..addListener(_measure));
      scrollable = scrollable.context.findAncestorStateOfType<ScrollableState>();
    }
  }

  void _release() {
    for (final scroll in _scrolls) {
      scroll.removeListener(_measure);
    }
    _scrolls.clear();
    _outer = null;
  }

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || _outer?.mounted != true) return;
    final box = context.findRenderObject(), view = _outer!.context.findRenderObject();
    if (box is! RenderBox || view is! RenderBox || !box.hasSize || !view.hasSize) return;
    final visible = (box.localToGlobal(Offset.zero, ancestor: view) & box.size).overlaps(Offset.zero & view.size);
    if (visible != onscreen) setState(() => onscreen = visible);
  });

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    MediaQuery.sizeOf(context); // Resizing moves rows without a scroll event.
    _measure();
    final moving =
        onscreen && ref.watch(foregroundProvider) && !MediaQuery.disableAnimationsOf(context) && ModalRoute.isCurrentOf(context) != false;
    return ValueListenableBuilder(
      valueListenable: CharacterRuntime.powerSaving,
      builder: (_, saving, child) => TickerMode(enabled: moving && !saving, child: child!),
      child: RepaintBoundary(child: widget.child),
    );
  }
}

class _RivePlayer extends StatefulWidget {
  const _RivePlayer({required this.url, required this.bytes, required this.size, required this.fallback, required this.onFailed});
  final String? url;
  final Uint8List? bytes;
  final double size;
  final Widget fallback;
  final VoidCallback onFailed;

  // Reopening the sidebar should not download the same file again.
  static final _recent = <String, Future<Uint8List>>{};
  static Future<Uint8List> _read(String url) {
    final bytes = _recent.remove(url) ?? readAttachment(Uri.parse(url), limit: 4 << 20);
    _recent[url] = bytes;
    if (_recent.length > 8) _recent.remove(_recent.keys.first);
    return bytes;
  }

  @override
  State<_RivePlayer> createState() => _RivePlayerState();
}

class _RivePlayerState extends State<_RivePlayer> {
  RivePicture? picture;
  bool failed = false;
  late final prefs = readApp(context).prefs;

  @override
  void initState() {
    super.initState();
    prefs;
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final url = widget.url;
      final next = url == null
          ? await RivePicture.open(widget.bytes!)
          : await RivePicture.saved(prefs, Uri.parse(url).pathSegments.last, await _RivePlayer._read(url));
      if (!mounted) return next.dispose();
      if (!TickerMode.valuesOf(context).enabled) next.settle();
      setState(() => picture = next);
    } catch (_) {
      _RivePlayer._recent.remove(widget.url);
      if (!mounted) return;
      widget.onFailed();
      setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    picture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (failed) return widget.fallback;
    final picture = this.picture;
    if (picture == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: _Rounded(widget.size, rive.RiveArtboardWidget(artboard: picture.artboard, painter: picture.painter)),
    );
  }
}

/// The pin stays readable on top of any picture.
class PinnedMark extends StatelessWidget {
  const PinnedMark({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -5,
          bottom: -5,
          child: DecoratedBox(
            decoration: BoxDecoration(color: p.sidebar, shape: BoxShape.circle),
            child: Padding(
              padding: const EdgeInsets.all(1),
              child: Icon(Symbols.push_pin, size: 11, fill: 1, color: p.text, semanticLabel: '고정됨'),
            ),
          ),
        ),
      ],
    );
  }
}

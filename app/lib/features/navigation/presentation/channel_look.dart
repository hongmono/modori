import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/rive_picture.dart';

Future<void> editChannelLook(BuildContext context, String id) {
  final app = readApp(context);
  final link = channelEntries(app).expand((e) => e.links).where((link) => link.id == id).firstOrNull;
  final title = id == 'chat' ? app.chat.mainTitle : link?.title ?? app.boards.summary(id)?.title ?? id;
  final kind = id == 'chat' ? 'main' : link?.kind ?? 'space';
  Widget builder(BuildContext context) => ChannelLookEditor(id, title: title, kind: kind);
  return isMac
      ? macSheet(context, builder, width: 420)
      : showModalBottomSheet<void>(context: context, sheetAnimationStyle: Motion.sheet(context), useSafeArea: true, isScrollControlled: true, builder: builder);
}

class PictureRejected implements Exception {
  const PictureRejected(this.message);
  final String message;
}

/// Proves that this device can draw the file before it is uploaded. Still photos are shrunk here,
/// so a camera original or a format the hub does not store (HEIC) can be used as it is.
Future<PickedPicture> preparePicture(String name, Uint8List bytes) async {
  if (bytes.length >= 4 && String.fromCharCodes(bytes, 0, 4) == 'RIVE') {
    if (bytes.length > 4 << 20) throw const PictureRejected('Rive 파일은 4 MB까지 쓸 수 있어요.');
    try {
      await RivePicture.rehearse(bytes);
    } catch (e) {
      throw PictureRejected(e is FormatException && e.message.isNotEmpty ? e.message : '이 Rive 파일을 열 수 없어요.');
    }
    return (name: name, type: 'riv', bytes: bytes);
  }
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final source = await ui.ImageDescriptor.encoded(buffer);
    final side = source.width < source.height ? source.width : source.height;
    if (source.width * source.height > 120000000 || source.width > side * 20 || source.height > side * 20) {
      throw const PictureRejected('그림이 너무 커요. 더 작은 파일을 골라 주세요.');
    }
    // The short side fills the square slot.
    final scale = side > 256 ? 256 / side : 1.0;
    final codec = await source.instantiateCodec(targetWidth: (source.width * scale).round(), targetHeight: (source.height * scale).round());
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        if (codec.frameCount > 1) {
          if (bytes.length > 10 << 20) throw const PictureRejected('움직이는 그림은 10 MB까지 쓸 수 있어요.');
          return (name: name, type: 'gif', bytes: bytes);
        }
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        return (name: 'picture.png', type: 'png', bytes: png);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
      source.dispose();
      buffer.dispose();
    }
  } on PictureRejected {
    rethrow;
  } catch (_) {
    throw const PictureRejected('이 파일은 열 수 없어요. PNG, JPEG, GIF, WebP, Rive 파일을 골라 주세요.');
  }
}

class ChannelLookEditor extends StatefulWidget {
  const ChannelLookEditor(this.id, {super.key, required this.title, required this.kind});
  final String id, title, kind;
  @override
  State<ChannelLookEditor> createState() => _ChannelLookEditorState();
}

class _ChannelLookEditorState extends State<ChannelLookEditor> {
  late final app = readApp(context);
  late final name = TextEditingController(text: widget.title);
  late ChannelIcon? original = app.chat.look(widget.id)?.icon;
  late ChannelIcon? icon = original;
  late int? revision = app.boards.summary(widget.id)?.revision;
  PickedPicture? picked;
  Json? uploaded;
  String? error;
  bool reading = false, saving = false, deleting = false;

  bool get main => widget.id == 'chat';

  @override
  void initState() {
    super.initState();
    app.chat.loadIcons().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void choose(ChannelIcon? next) => setState(() {
    icon = next;
    picked = null;
    uploaded = null;
    error = null;
  });

  Future<void> upload() async {
    setState(() => error = null);
    try {
      final files = await chooseAttachments(context, 1);
      if (files.isEmpty || !mounted) return;
      setState(() => reading = true);
      final file = files.first;
      if ((await file.length() ?? 0) > 60 << 20) throw const PictureRejected('파일이 너무 커요. 더 작은 파일을 골라 주세요.');
      final next = await preparePicture(file.name, await file.readAsBytes());
      if (!mounted) return;
      setState(() {
        picked = next;
        uploaded = null;
        icon = null;
      });
    } catch (problem) {
      if (mounted) setState(() => error = problem is PictureRejected ? problem.message : '파일을 불러오지 못했어요.');
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  Future<void> delete(OwnIcon own) async {
    if (saving || reading || deleting) return;
    final names = [for (final c in own.usedBy.take(3)) '‘${c.title}’'].join(', ');
    final more = own.usedBy.length - 3;
    final confirmed = await openDialog<bool>(
      context: context,
      builder: (context) => ModoriDialog(
        title: const Text('이 아이콘을 지울까요?'),
        content: Text(
          own.usedBy.isEmpty
              ? '쓰는 채널이 없어요. 지우면 되돌릴 수 없어요.'
              : '$names${more > 0 ? ' 외 $more곳' : ''}에서 쓰고 있어요. 지우면 기본 모양으로 돌아가고 되돌릴 수 없어요.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          MetaData(
            metaData: TapImpact.confirm,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: context.palette.danger, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('지우기'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      deleting = true;
      error = null;
    });
    final problem = await app.chat.deleteIcon(own);
    if (!mounted) return;
    setState(() {
      deleting = false;
      error = problem;
      if (problem != null) return;
      if (original == own.icon) original = null;
      if (icon == own.icon) icon = null;
      if (uploaded?['file'] == own.icon.file) uploaded = null;
    });
  }

  Future<void> save() async {
    if (saving || reading || deleting) return;
    final title = name.text.trim();
    final change = <String, dynamic>{
      if (title != widget.title) 'title': title.isEmpty || main && title == '대화' ? null : title,
      if (picked == null && icon != original)
        'icon': switch (icon) {
          null => null,
          final icon => icon.name != null ? {'name': icon.name} : {'file': icon.file, 'type': icon.type},
        },
    };
    if (change.isEmpty && picked == null) return Navigator.pop(context);
    setState(() {
      saving = true;
      error = null;
    });
    String? problem;
    try {
      if (picked case final picked?) {
        final api = app.repository;
        if (api is! LooksApi) throw const HubUnreachable('허브를 업데이트해 주세요.');
        // Keep the uploaded file when only the save has to be repeated.
        change['icon'] = uploaded ??= await (api as LooksApi).uploadIcon(picked.name, null, picked.bytes);
      }
      problem = await app.chat.saveLook(widget.id, {...change, if (change.containsKey('title')) 'revision': ?revision});
    } catch (e) {
      problem = e.toString();
    }
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context);
    setState(() {
      saving = false;
      error = problem;
      revision = app.boards.summary(widget.id)?.revision;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final empty = picked == null && icon == null;
    final busy = reading || saving || deleting;
    final own = app.chat.ownIcons;
    final preview = SizedBox.square(
      dimension: isMac ? 36 : 48,
      child: Center(
        child: empty && main
            ? DecoratedBox(
                decoration: BoxDecoration(color: p.selected, borderRadius: BorderRadius.circular(9)),
                child: const SizedBox.square(dimension: 32),
              )
            : ChannelGlyph(
                icon,
                key: const ValueKey('look-preview'),
                picked: picked,
                size: 32,
                color: p.text,
                fallback: defaultGlyph(app, widget.id, kind: widget.kind, size: 32, color: p.textMuted),
              ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(isMac ? 24 : 22, isMac ? 22 : 26, isMac ? 24 : 22, isMac ? 18 : 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(header: true, child: Text(main ? '대화 꾸미기' : '채널 꾸미기', style: t.titleLarge)),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: AbsorbPointer(
                    absorbing: saving || deleting,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            preview,
                            const SizedBox(width: 12),
                            Expanded(
                              child: LabeledInput(
                                label: null,
                                child: TextField(
                                  key: const ValueKey('look-name'),
                                  controller: name,
                                  maxLength: 60,
                                  buildCounter: LabeledInput.counter,
                                  decoration: InputDecoration(fillColor: p.card, hintText: main ? '대화' : '기본 이름', semanticCounterText: ''),
                                  onSubmitted: (_) => save(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text('아이콘', style: t.bodySmall!.copyWith(color: p.textMuted)),
                        const SizedBox(height: 6),
                        _IconGrid([
                          for (final MapEntry(key: name, value: (symbol, label)) in channelIcons.entries)
                            _IconCell(
                              key: ValueKey('look-$name'),
                              label: label,
                              selected: name == icon?.name,
                              onTap: () => choose((name: name, file: null, type: null)),
                              child: Icon(symbol, size: _IconCell.glyph, color: p.text),
                            ),
                        ]),
                        Unfold(
                          child: own.isEmpty
                              ? null
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    const SizedBox(height: 12),
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      spacing: 12,
                                      children: [
                                        Text('내 아이콘', style: t.bodySmall!.copyWith(color: p.textMuted)),
                                        Text(
                                          isMac ? '오른쪽 클릭으로 지우기' : '길게 눌러 지우기',
                                          style: t.bodySmall!.copyWith(color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    _IconGrid([
                                      for (final (i, item) in own.indexed)
                                        _IconCell(
                                          key: ValueKey('look-${item.icon.file}'),
                                          label: '내 아이콘 ${i + 1}',
                                          selected: item.icon == icon,
                                          onTap: () => choose(item.icon),
                                          onDelete: () => delete(item),
                                          child: ChannelGlyph(
                                            item.icon,
                                            size: _IconCell.glyph,
                                            color: p.text,
                                            fallback: Icon(Symbols.image, size: _IconCell.glyph, color: p.textMuted),
                                          ),
                                        ),
                                    ]),
                                  ],
                                ),
                        ),
                        const SizedBox(height: 10),
                        Material(
                          color: p.card,
                          borderRadius: BorderRadius.circular(isMac ? 10 : 16),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                          key: const ValueKey('look-upload'),
                          onTap: busy ? null : upload,
                          child: Container(
                            constraints: BoxConstraints(minHeight: isMac ? 42 : 54),
                            padding: EdgeInsets.symmetric(horizontal: isMac ? 12 : 16),
                            child: Row(
                              children: [
                                Text('직접 올리기', style: t.bodyLarge!.copyWith(fontSize: isMac ? 13.5 : null)),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    reading ? '확인하는 중' : picked?.name ?? '사진, GIF, WebP, Rive',
                                    textAlign: TextAlign.end,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.bodySmall!.copyWith(color: p.textMuted),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(error!, style: t.bodySmall!.copyWith(color: p.danger)),
                  ),
                ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 4,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: p.textMuted, padding: const EdgeInsets.symmetric(horizontal: 4)),
                    onPressed: empty || busy ? null : () => choose(null),
                    child: const Text('그림 없애기'),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: p.textMuted),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('취소'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: busy ? null : save,
                        child: DialogActionLabel('저장', busy: saving),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconGrid extends StatelessWidget {
  const _IconGrid(this.cells);
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var row = 0; row < cells.length; row += 6)
        Row(
          children: [
            for (var i = row; i < row + 6; i++) Expanded(child: i < cells.length ? cells[i] : const SizedBox.shrink()),
          ],
        ),
    ],
  );
}

class _IconCell extends StatelessWidget {
  const _IconCell({super.key, required this.label, required this.selected, required this.onTap, this.onDelete, required this.child});
  static double get glyph => isMac ? 22 : 28;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Only the owner's own icons can be deleted.
  final VoidCallback? onDelete;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final height = isMac ? 44.0 : 56.0;
    final cell = InkResponse(
      radius: height / 2,
      onTap: onTap,
      onLongPress: onDelete,
      onSecondaryTap: onDelete,
      child: SizedBox(
        height: height,
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: Container(
              margin: const EdgeInsets.all(3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: selected ? Border.all(color: context.palette.accent, width: 2.5) : null,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onLongPressHint: onDelete == null ? null : '지우기',
      // A tooltip would answer the long press itself.
      child: onDelete != null ? cell : Tooltip(message: label, excludeFromSemantics: true, child: cell),
    );
  }
}

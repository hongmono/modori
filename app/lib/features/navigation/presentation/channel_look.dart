import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/rive_picture.dart';

Future<void> editChannelLook(BuildContext context, String id) {
  final app = readApp(context);
  final link = channelLinks(app).where((link) => link.id == id).firstOrNull;
  final title = id == 'chat' ? app.chat.mainTitle : link?.title ?? app.boards.summary(id)?.title ?? id;
  final kind = id == 'chat' ? 'main' : link?.kind ?? 'space';
  Widget builder(BuildContext context) => ChannelLookEditor(id, title: title, kind: kind);
  return isMac
      ? macSheet(context, builder, width: 420)
      : showModalBottomSheet<void>(context: context, useSafeArea: true, isScrollControlled: true, builder: builder);
}

const decorateItem = ('decorate', '꾸미기', Symbols.palette);

/// Menu for rows that have no channel menu of their own.
Future<void> rowMenu(BuildContext context, String title, List<(String, IconData, VoidCallback)> actions, {Offset? at}) async {
  final items = [for (final (i, (label, icon, _)) in actions.indexed) ('$i', label, icon)];
  final picked = at != null
      ? await macMenu(context, at, items)
      : await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                ListTile(title: Text(title, style: Theme.of(context).textTheme.titleLarge)),
                for (final (value, label, icon) in items)
                  ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(context, value)),
              ],
            ),
          ),
        );
  if (picked != null && context.mounted) actions[int.parse(picked)].$3();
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
  late final ChannelIcon? original = app.chat.look(widget.id)?.icon;
  late ChannelIcon? icon = original;
  late int? revision = app.boards.summary(widget.id)?.revision;
  PickedPicture? picked;
  Json? uploaded;
  String? error;
  bool reading = false, saving = false;

  bool get main => widget.id == 'chat';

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

  Future<void> save() async {
    if (saving || reading) return;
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
    final busy = reading || saving;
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
                    absorbing: saving,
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
                        _IconGrid(selected: icon?.name, onPicked: (name) => choose((name: name, file: null, type: null))),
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
  const _IconGrid({required this.selected, required this.onPicked});
  final String? selected;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final height = isMac ? 44.0 : 56.0;
    final icons = channelIcons.entries.toList();
    return Column(
      children: [
        for (var row = 0; row < icons.length; row += 6)
          Row(
            children: [
              for (final MapEntry(key: name, value: (icon, label)) in icons.skip(row).take(6))
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: name == selected,
                    label: label,
                    child: Tooltip(
                      message: label,
                      excludeFromSemantics: true,
                      child: InkResponse(
                        key: ValueKey('look-$name'),
                        radius: height / 2,
                        onTap: () => onPicked(name),
                        child: SizedBox(
                          height: height,
                          child: Center(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: Container(
                                margin: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: name == selected ? Border.all(color: p.accent, width: 2.5) : null,
                                ),
                                child: Icon(icon, size: isMac ? 22 : 28, color: p.text),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/attachment_names.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/domain/lists.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/sharp_photo.dart';
import 'package:modori/features/chat/presentation/video_preview.dart';

const composerChannel = MethodChannel('modori/composer');
/// The Mac's Korean input method writes each syllable at once and keeps the last
/// one in mind. Unless it is told that the text was replaced, it writes that
/// syllable again when the language is switched.
Future<void> forgetSyllable() async {
  if (!isMac) return;
  try {
    await composerChannel.invokeMethod<void>('restartInput');
  } on MissingPluginException {
    // No input method in a widget test.
  }
}

const dropChannel = OptionalMethodChannel('modori/drop');

final class LocalAttachment extends PlatformFile {
  LocalAttachment(this.xFile, [String? label]) : name = label ?? xFile.name;
  @override
  final XFile xFile;
  @override
  final String name;
  @override
  Uri get uri => Uri.file(xFile.path);
  @override
  int? lengthSync() => null;
  @override
  Future<int> length() => xFile.length();
  @override
  Future<Uint8List> readAsBytes() => xFile.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() => xFile.openRead();
}

enum _Source { photos, documents, camera }

Future<List<PlatformFile>> chooseAttachments(BuildContext context, int remaining) async {
  if (defaultTargetPlatform == TargetPlatform.macOS) {
    return FilePicker.pickFiles();
  }
  final choice = await showModalBottomSheet<_Source>(
    context: context,
    sheetAnimationStyle: Motion.sheet(context),
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final (source, icon, title) in [
            (_Source.photos, Symbols.photo_library, '갤러리에서 불러오기'),
            (_Source.documents, Symbols.folder_open, '파일에서 불러오기'),
            (_Source.camera, Symbols.photo_camera, '사진 찍기'),
          ])
            ListTile(leading: Icon(icon), title: Text(title), onTap: () => Navigator.pop(context, source)),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return [];
  if (choice == _Source.documents) return FilePicker.pickFiles();
  final picker = ImagePicker();
  if (choice == _Source.camera) {
    final photo = await picker.pickImage(source: ImageSource.camera);
    return [if (photo != null) LocalAttachment(photo)];
  }
  return (await picker.pickMultiImage(limit: remaining)).map(LocalAttachment.new).toList();
}

Future<List<PlatformFile>> pastedFiles(int remaining, KeyboardInsertedContent? content, {bool drop = false}) async {
  final channel = drop ? dropChannel : composerChannel;
  final rows = await channel.invokeListMethod<dynamic>(
    drop
        ? 'take'
        : content == null
        ? 'paste'
        : 'insert',
    {
      'remaining': remaining,
      if (content != null) ...{'uri': content.uri, 'mime': content.mimeType, 'bytes': content.data},
    },
  );
  return [for (final row in rows ?? []) LocalAttachment(XFile(row['path'] as String), row['name'] as String)];
}

/// Pasted text longer than this goes out as a .txt file instead of the draft.
const longPasteLimit = 4000;

/// The text one edit inserted, when it is longer than [longPasteLimit].
/// Typing adds a few characters at a time, so it never qualifies.
String? longInsertion(TextEditingValue old, TextEditingValue next, {int limit = longPasteLimit}) {
  final a = old.text, b = next.text;
  if (b.length - limit <= 0) return null;
  final shorter = a.length < b.length ? a.length : b.length;
  var start = 0;
  while (start < shorter && a.codeUnitAt(start) == b.codeUnitAt(start)) {
    start++;
  }
  var end = 0;
  while (end < shorter - start && a.codeUnitAt(a.length - 1 - end) == b.codeUnitAt(b.length - 1 - end)) {
    end++;
  }
  // Keep a surrogate pair whole.
  if (start > 0 && start < b.length && _lowSurrogate(b.codeUnitAt(start))) start--;
  if (end > 0 && _lowSurrogate(b.codeUnitAt(b.length - end))) end--;
  if (b.length - start - end <= limit) return null;
  return b.substring(start, b.length - end).replaceAll(LinkedDraft.marker, '');
}

bool _lowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

/// Writes long pasted text to a private temporary file for the tray.
Future<PlatformFile> pastedText(String text, Iterable<PlatformFile> attached) async {
  final names = {for (final file in attached) file.name};
  var name = '붙여넣은 글.txt';
  for (var i = 2; names.contains(name); i++) {
    name = '붙여넣은 글 $i.txt';
  }
  final dir = await Directory.systemTemp.createTemp('attachment-');
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsString(text, flush: true);
  return LocalAttachment(XFile(file.path), name);
}

/// Draft attachments as chat shows them, like image1.png, in tray order.
List<String> draftLabels(List<PlatformFile> files) => attachmentLabels([for (final file in files) (name: file.name, type: null)]);

Future<void> previewDraft(BuildContext context, PlatformFile file, {String? label}) async {
  final shown = label ?? file.name;
  if (file.path != null && RegExp(r'\.(mp4|webm|m4v|mov|mkv)$', caseSensitive: false).hasMatch(file.name)) {
    return showVideo(context, Uri.file(file.path!), local: true);
  }
  if (draftPhoto(file) == null) {
    try {
      await openExternalFile(context, shown, () => composerChannel.invokeMethod<void>('open', {'path': file.path, 'name': file.name}));
    } catch (_) {
      if (context.mounted) showNotice(context, '이 파일을 열 수 없어요.');
    }
    return;
  }
  await showAttachment(
    context,
    SafeArea(
      child: Column(
        children: [
          MacOverlayHeader(
            middle: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                shown,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ),
            trailing: const [CloseButton(color: Colors.white)],
          ),
          Expanded(
            child: ZoomPhoto(
              FileImage(File(file.path!)),
              thumbnail: draftPhoto(file),
              error: const Center(
                child: Text('사진을 열 수 없어요.', style: TextStyle(color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    ),
    fullscreen: true,
    chrome: false,
  );
}

// Each WidgetSpan occupies exactly one UTF-16 position in EditableText.
// Keep those positions out of saved drafts, IME composition and the wire text.
class LinkedDraft extends TextEditingController implements TextInputFormatter {
  static const marker = fileMarker;
  List<PlatformFile> _files = const [];

  /// Names that are removed as a whole from behind.
  Set<String> Function() skills = () => const {};
  String get plain => text.replaceAll(marker, '');

  // The tray and the markers use the same order, even when a second
  // paste occurs to the left of the first one.
  int insertFiles(List<PlatformFile> files, TextSelection at) {
    final caret = at.isValid && at.end <= text.length ? at : TextSelection.collapsed(offset: text.length);
    final index = marker.allMatches(text.substring(0, caret.start)).length;
    _files = List.of(_files)..insertAll(index, files);
    final retained = marker.allMatches(caret.textInside(text)).length;
    value = TextEditingValue(
      text: text.replaceRange(caret.start, caret.end, marker * (files.length + retained)),
      selection: TextSelection.collapsed(offset: caret.start + files.length),
    );
    return index;
  }

  void sync(String draft, List<PlatformFile> files, {String? linked}) {
    if (listEquals(_files, files) && plain == draft) return;
    if (plain == draft && _files.length > files.length && files.isNotEmpty) {
      var index = 0;
      for (final match in marker.allMatches(text).toList().reversed) {
        final file = _files[_files.length - 1 - index++];
        if (!files.contains(file)) value = value.replaced(TextRange(start: match.start, end: match.end), '');
      }
      _files = List.of(files);
      return;
    }
    _files = List.of(files);
    final valid = linked != null && linked.replaceAll(marker, '') == draft && marker.allMatches(linked).length == files.length;
    final next = valid ? linked : draft + marker * files.length;
    value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    forgetSyllable();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    newValue = _continueList(oldValue, _deleteName(oldValue, newValue));
    final count = marker.allMatches(newValue.text).length;
    if (count == _files.length) return newValue;
    // IMEs can replace the entire buffer, omitting object placeholders.
    // Keep the links until their corresponding tray items are removed.
    var next = newValue;
    for (final match in marker.allMatches(newValue.text).toList().reversed) {
      next = next.replaced(TextRange(start: match.start, end: match.end), '');
    }
    for (final match in marker.allMatches(oldValue.text)) {
      final index = match.start.clamp(0, next.text.length);
      next = next.replaced(TextRange.collapsed(index), marker);
    }
    return next;
  }

  /// A line break in a list begins the next item, or ends the list on an empty one.
  TextEditingValue _continueList(TextEditingValue old, TextEditingValue next) {
    final at = old.selection;
    if (!at.isValid || next.selection != TextSelection.collapsed(offset: at.start + 1)) return next;
    if (next.text != old.text.replaceRange(at.start, at.end, '\n')) return next;
    final kept = old.text.replaceRange(at.start, at.end, '');
    final item = continueList(kept, at.start);
    if (item == null) return next;
    return TextEditingValue(
      text: kept.replaceRange(item.from, at.start, item.insert),
      selection: TextSelection.collapsed(offset: item.from + item.insert.length),
    );
  }

  // Compares the texts, because a keyboard on the phone sends no key.
  TextEditingValue _deleteName(TextEditingValue old, TextEditingValue next) {
    final caret = old.selection.extentOffset, left = next.selection.extentOffset;
    if (!old.selection.isValid || !old.selection.isCollapsed || left < 0 || left >= caret) return next;
    if (next.text != old.text.replaceRange(left, caret, '')) return next;
    for (final (start, end) in skillNames(old.text, skills())) {
      if (end != caret || left < start) continue;
      return TextEditingValue(
        text: old.text.replaceRange(start, end, ''),
        selection: TextSelection.collapsed(offset: start),
      );
    }
    return next;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (_files.isEmpty) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    final range = value.composing;
    final spans = <InlineSpan>[];
    void words(int start, int end) {
      if (start >= end) return;
      if (!withComposing || !value.isComposingRangeValid || range.end <= start || range.start >= end) {
        spans.add(TextSpan(text: text.substring(start, end)));
        return;
      }
      final a = range.start.clamp(start, end), b = range.end.clamp(start, end);
      spans.addAll([
        TextSpan(text: text.substring(start, a)),
        TextSpan(
          text: text.substring(a, b),
          style: const TextStyle(decoration: TextDecoration.underline),
        ),
        TextSpan(text: text.substring(b, end)),
      ]);
    }

    var start = 0;
    final labels = draftLabels(_files);
    for (final (i, match) in marker.allMatches(text).indexed) {
      words(start, match.start);
      final file = _files[i], label = labels[i];
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              link: true,
              child: Builder(
                builder: (link) => GestureDetector(
                  onTap: () => previewDraft(link, file, label: label),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 172),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style?.copyWith(color: context.palette.link, decoration: TextDecoration.underline),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      start = match.end;
    }
    words(start, text.length);
    return TextSpan(style: style, children: spans);
  }
}

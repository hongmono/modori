import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/keyboard_swipe.dart';
import 'package:modori/features/tasks/domain/tasks.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';

/// The field at the bottom of the tasks ("작업 추가…") and of one task ("작업에
/// 답하기"). What is written goes to the assistant as a message of the main chat.
class ReplyField extends StatefulWidget {
  const ReplyField({super.key, this.id, this.task, this.lines = 5});

  /// The task that is answered. Without one the text asks for a new task.
  final String? id;

  /// Null while the task is still being read: nothing can be sent until then.
  final Task? task;

  /// How many lines show before the text scrolls.
  final int lines;

  @override
  State<ReplyField> createState() => _ReplyFieldState();
}

class _ReplyFieldState extends State<ReplyField> {
  final _focus = FocusNode();
  final _text = TextEditingController();
  TaskNote? _note;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(ReplyField old) {
    super.didUpdateWidget(old);
    _follow();
  }

  void _follow() {
    final note = readApp(context).work.note(widget.id);
    if (note == _note) return;
    _note?.removeListener(_changed);
    _note = note..addListener(_changed);
    _text.text = note.text;
  }

  void _changed() {
    if (_text.text != _note!.text) _text.text = _note!.text;
    setState(() {});
  }

  @override
  void dispose() {
    _note?.removeListener(_changed);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _ready => (widget.id == null || widget.task != null) && !_note!.sending && _note!.text.trim().isNotEmpty;

  Future<void> _send() async {
    if (!_ready) return;
    // The page may be closed before the answer comes.
    final notices = Notices.maybeOf(context);
    final said = await readApp(context).work.say(widget.task);
    if (said != null) notices?.show(said);
  }

  void _insert(String text) {
    final at = _text.selection.isValid ? _text.selection : TextSelection.collapsed(offset: _text.text.length);
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(at.start, at.end, text),
      selection: TextSelection.collapsed(offset: at.start + text.length),
    );
    _note!.write(_text.text);
  }

  Future<void> _dictate() async {
    final notices = Notices.maybeOf(context);
    try {
      final words = await composerChannel.invokeMethod<String>('dictate');
      if (mounted && !_note!.sending && words != null && words.isNotEmpty) _insert(words);
    } catch (_) {
      notices?.show('음성 입력을 시작할 수 없어요.');
    }
  }

  // The same keys as in the chat's composer.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!isMac || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey, keys = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.escape) {
      _focus.unfocus();
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.enter && key != LogicalKeyboardKey.numpadEnter) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent || _note!.sending) return KeyEventResult.handled;
    final enterSends = readApp(context).settings.enterSends;
    if (keys.isShiftPressed || keys.isControlPressed || (enterSends ? keys.isMetaPressed : !keys.isMetaPressed)) {
      _insert('\n');
    } else if (_text.value.isComposingRangeValid && !_text.value.composing.isCollapsed) {
      _text.clearComposing();
    } else {
      _send();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, note = _note!;
    final height = isMac ? 46.0 : 56.0, button = isMac ? 30.0 : 44.0;
    final gap = (height - button) / 2;
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(fontSize: isMac ? 15 : 17);
    return TextFieldTapRegion(
      groupId: _focus,
      child: KeyboardSwipeDismiss(
        child: Container(
          constraints: BoxConstraints(minHeight: height),
          padding: EdgeInsets.only(left: isMac ? 18 : 22, right: gap),
          decoration: FloatDecoration(
            color: p.circle,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(height / 2)),
            shadows: p.floatShadow,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Focus(
                        canRequestFocus: false,
                        onKeyEvent: _key,
                        child: TextField(
                          key: ValueKey(widget.id == null ? 'task-add' : 'task-reply'),
                          controller: _text,
                          focusNode: _focus,
                          groupId: _focus,
                          readOnly: note.sending,
                          onChanged: note.write,
                          onTapOutside: (down) => afterTap(down, () {
                            if (mounted && _focus.hasPrimaryFocus) _focus.unfocus();
                          }),
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          minLines: 1,
                          maxLines: widget.lines,
                          style: note.sending ? style.copyWith(color: p.textMuted) : style,
                          decoration: InputDecoration(
                            hintText: widget.id == null ? '작업 추가…' : '작업에 답하기',
                            hintMaxLines: 1,
                            hintStyle: style.copyWith(color: p.textMuted),
                            border: InputBorder.none,
                            isCollapsed: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Only Android can take dictation from here. Other keyboards have their own.
              if (defaultTargetPlatform == TargetPlatform.android)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: IconButton(
                    tooltip: '음성 입력',
                    onPressed: note.sending ? null : _dictate,
                    icon: const Icon(Symbols.mic, size: 24),
                  ),
                )
              else
                const SizedBox(width: 8),
              Padding(
                padding: EdgeInsets.symmetric(vertical: gap),
                child: SendButton(
                  key: ValueKey(widget.id == null ? 'task-add-send' : 'task-reply-send'),
                  size: button,
                  busy: note.sending,
                  onTap: _ready ? _send : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

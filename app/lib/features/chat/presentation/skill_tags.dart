import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/chat/domain/commands.dart';

/// Draws a soft shape behind the names of skills in the text of [child].
///
/// The text itself stays what it is. A widget in its place would count as one
/// character and break the caret, selection, composing and copying.
class SkillTags extends StatelessWidget {
  const SkillTags({super.key, required this.color, this.text, this.repaint, required this.child});
  final Color color;

  /// What [child] says, when it is not an editor. It decides whether the list of skills is needed.
  final String? text;

  /// Scrolling inside an editor does not repaint what is around it.
  final Listenable? repaint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = readApp(context);
    if (text case final text?) s.chat.commands.expect(text, s.repository);
    return ListenableBuilder(
      listenable: s.chat.commands,
      child: child,
      builder: (_, child) => _Tags(
        names: s.chat.commands.skills.difference(s.assistant.value.hiddenCommands),
        color: color,
        radius: isMac ? 5 : 7,
        repaint: repaint,
        child: child,
      ),
    );
  }
}

class _Tags extends SingleChildRenderObjectWidget {
  const _Tags({required this.names, required this.color, required this.radius, required this.repaint, super.child});
  final Set<String> names;
  final Color color;
  final double radius;
  final Listenable? repaint;

  @override
  _RenderTags createRenderObject(BuildContext context) => _RenderTags(this);
  @override
  void updateRenderObject(BuildContext context, _RenderTags renderObject) => renderObject.widget = this;
}

class _RenderTags extends RenderProxyBox {
  _RenderTags(this._widget);
  _Tags _widget;
  set widget(_Tags value) {
    if (attached && value.repaint != _widget.repaint) {
      _widget.repaint?.removeListener(markNeedsPaint);
      value.repaint?.addListener(markNeedsPaint);
    }
    _widget = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _widget.repaint?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _widget.repaint?.removeListener(markNeedsPaint);
    super.detach();
  }

  static RenderBox? _text(RenderObject root) {
    if (root is RenderEditable || root is RenderParagraph) return root as RenderBox;
    RenderBox? found;
    root.visitChildren((child) => found ??= _text(child));
    return found;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_widget.names.isNotEmpty) _paintTags(context.canvas, offset);
    super.paint(context, offset);
  }

  void _paintTags(Canvas canvas, Offset offset) {
    final box = _text(this);
    if (box == null || !box.hasSize) return;
    final text = switch (box) {
      RenderEditable(:final text?) => text.toPlainText(includeSemanticsLabels: false),
      RenderParagraph(:final text) => text.toPlainText(includeSemanticsLabels: false),
      _ => '',
    };
    final tags = skillNames(text, _widget.names);
    if (tags.isEmpty) return;
    final origin = offset + box.localToGlobal(Offset.zero, ancestor: this);
    final paint = Paint()..color = _widget.color;
    canvas.save();
    // A long draft scrolls inside its field. The shapes may reach into the padding beside it.
    canvas.clipRect((origin & box.size).inflate(4));
    for (final (start, end) in tags) {
      final at = TextSelection(baseOffset: start, extentOffset: end);
      final boxes = box is RenderEditable ? box.getBoxesForSelection(at) : (box as RenderParagraph).getBoxesForSelection(at);
      // A name that is wider than the line has one shape per line.
      final lines = <Rect>[];
      for (final part in boxes.map((b) => b.toRect())) {
        if (lines.isNotEmpty && (lines.last.center.dy - part.center.dy).abs() < part.height / 2) {
          lines.last = lines.last.expandToInclude(part);
        } else {
          lines.add(part);
        }
      }
      for (final line in lines) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(line.left - 3, line.top, line.right + 3, line.bottom).shift(origin),
            Radius.circular(_widget.radius),
          ),
          paint,
        );
      }
    }
    canvas.restore();
  }
}

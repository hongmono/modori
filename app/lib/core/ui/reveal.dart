import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Says how much of the scroll view below is covered by things floating over
/// its edges, such as a header and a composer it scrolls under.
class CoveredEdges extends InheritedWidget {
  const CoveredEdges({super.key, required this.covered, required super.child});

  /// Asked when something scrolls into view. The covered part changes while the keyboard opens.
  final EdgeInsets Function() covered;

  @override
  bool updateShouldNotify(CoveredEdges old) => old.covered != covered;
}

/// Scrolls all of [child] into view when anything in it asks to be seen. A text
/// field alone asks only for its caret, within a viewport it thinks is uncovered.
class RevealWhole extends SingleChildRenderObjectWidget {
  const RevealWhole({super.key, required super.child});

  static EdgeInsets Function()? _covered(BuildContext context) => context.dependOnInheritedWidgetOfExactType<CoveredEdges>()?.covered;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRevealWhole(_covered(context));

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderRevealWhole).covered = _covered(context);
}

class _RenderRevealWhole extends RenderProxyBox {
  _RenderRevealWhole(this.covered);
  EdgeInsets Function()? covered;
  static const _margin = 8.0;

  @override
  void showOnScreen({RenderObject? descendant, Rect? rect, Duration duration = Duration.zero, Curve curve = Curves.ease}) {
    final insets = covered?.call() ?? EdgeInsets.zero;
    var target = (Offset.zero & size).inflate(_margin);
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport is RenderBox && target.height > (viewport as RenderBox).size.height - insets.vertical) {
      // Too tall to fit, so what asked comes first: the line being typed.
      final from = descendant ?? this;
      target = MatrixUtils.transformRect(from.getTransformTo(this), rect ?? from.paintBounds);
    }
    super.showOnScreen(descendant: this, rect: insets.inflateRect(target), duration: duration, curve: curve);
  }
}

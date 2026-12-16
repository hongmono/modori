import 'package:flutter/widgets.dart';

/// Keep the route, its draft and the navigation stack. Dispose expensive
/// platform views and decoders while covered by an opaque route or minimized.
class VisibleSurface extends StatelessWidget {
  const VisibleSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      TickerMode.valuesOf(context).enabled ? child : const SizedBox.shrink();
}

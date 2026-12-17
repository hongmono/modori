import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/visible_surface.dart';
import 'package:modori/core/ui/attachment_motion.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';

export 'package:modori/core/ui/attachment_motion.dart';

Future<void> showAttachment(BuildContext context, Widget child, {bool fullscreen = false, bool chrome = true}) {
  final origin = AttachmentOrigin(context);
  final duration = Motion.of(context, Motion.page);
  FocusScope.of(context).unfocus();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: duration,
    transitionBuilder: (_, _, _, page) => page,
    pageBuilder: (context, animation, _) {
      final surface = EscapeCloses(
        child: AttachmentMotion(
          origin: origin,
          animation: animation,
          child: Material(
            color: fullscreen ? Colors.black : DialogTheme.of(context).backgroundColor ?? Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(fullscreen ? 0 : isMac ? 14 : 28),
            clipBehavior: Clip.antiAlias,
            child: VisibleSurface(
              child: RepaintBoundary(child: fullscreen && chrome ? MacWindowPage(color: Colors.black, child: child) : child),
            ),
          ),
        ),
      );
      if (fullscreen) return surface;
      if (!isMac) {
        return SafeArea(
          child: Dialog(backgroundColor: Colors.transparent, elevation: 0, child: surface),
        );
      }
      return ValueListenableBuilder<bool>(
        valueListenable: MacWindow.fullScreen,
        builder: (_, fullScreen, child) => SafeArea(
          child: Dialog(
            insetPadding: MacWindow.dialogInset(fullScreen),
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: child,
          ),
        ),
        child: surface,
      );
    },
  );
}

/// Escape closes the route this is in, and only that one.
///
/// The keys of the page are heard here, also when nothing in it has the focus.
class EscapeCloses extends StatelessWidget {
  const EscapeCloses({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusScope(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      // Holding the key must not go on to what is below.
      if (event is KeyDownEvent && ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
      return KeyEventResult.handled;
    },
    child: child,
  );
}

/// The Android viewer owns the actual file. Keep the source card visible
/// through the handoff and return to it when the other app closes.
Future<void> openExternalFile(BuildContext context, String name, Future<void> Function() launch) async {
  final lifecycle = WidgetsBinding.instance;
  final nav = Navigator.of(context, rootNavigator: true);
  ModalRoute<void>? route;
  final shown = showAttachment(
    context,
    Builder(
      builder: (context) {
        route = ModalRoute.of(context);
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.insert_drive_file_outlined, size: 54),
              const SizedBox(height: 16),
              Text(name, maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
          ),
        );
      },
    ),
  );
  void dismiss() {
    if (nav.mounted && route?.isCurrent == true) nav.pop();
  }

  final listener = AppLifecycleListener(onResume: dismiss);
  shown.whenComplete(listener.dispose);
  try {
    await launch();
  } finally {
    // Some document handlers don't pause the activity.
    Future<void>.delayed(const Duration(milliseconds: 650), () {
      if (lifecycle.lifecycleState != AppLifecycleState.paused && lifecycle.lifecycleState != AppLifecycleState.hidden) dismiss();
    });
  }
}

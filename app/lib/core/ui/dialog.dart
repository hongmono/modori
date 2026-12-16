import 'package:flutter/material.dart';

import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/reveal.dart';
import 'package:modori/core/ui/theme.dart';

/// Keep actions outside the scrollable area, including while the IME is open.
class ModoriDialog extends StatelessWidget {
  const ModoriDialog({super.key, required this.title, required this.content, required this.actions, this.form = false});

  final Widget title, content;
  final List<Widget> actions;
  final bool form;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = context.palette;
    Widget dialog(EdgeInsets insetPadding) => TextButtonTheme(
      data: TextButtonThemeData(
        style:
            theme.textButtonTheme.style?.copyWith(foregroundColor: WidgetStatePropertyAll(p.textMuted)) ??
            TextButton.styleFrom(foregroundColor: p.textMuted),
      ),
      child: AlertDialog(
        scrollable: true,
        constraints: BoxConstraints.tightFor(width: isMac ? 360 : 342),
        insetPadding: insetPadding,
        title: title,
        titleTextStyle: theme.textTheme.titleLarge,
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        content: content,
        contentTextStyle: theme.textTheme.bodyMedium!.copyWith(color: p.textMuted),
        contentPadding: EdgeInsets.fromLTRB(24, form ? 20 : 8, 24, 0),
        actionsPadding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        actionsOverflowButtonSpacing: 4,
        actions: actions,
      ),
    );
    if (!isMac) return dialog(const EdgeInsets.symmetric(horizontal: 16, vertical: 12));
    return ValueListenableBuilder<bool>(
      valueListenable: MacWindow.fullScreen,
      builder: (_, fullScreen, _) => dialog(MacWindow.dialogInset(fullScreen, horizontal: 16, bottom: 12)),
    );
  }
}

class LabeledInput extends StatelessWidget {
  const LabeledInput({super.key, required this.label, required this.child});
  final String? label;
  final Widget child;

  static Widget? counter(BuildContext context, {required int currentLength, required bool isFocused, required int? maxLength}) {
    if (maxLength == null || currentLength < maxLength * .9) return null;
    return Text('$currentLength/$maxLength', style: Theme.of(context).textTheme.labelSmall);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = context.palette;
    final height = isMac ? 36.0 : 48.0;
    OutlineInputBorder outline(BorderSide side) =>
        OutlineInputBorder(borderSide: side, borderRadius: BorderRadius.circular(isMac ? 8 : 12));
    return RevealWhole(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            Text(
              label!,
              style: theme.textTheme.bodySmall!.copyWith(color: p.text, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
          ],
          InputDecorationTheme(
            data: InputDecorationThemeData(
              visualDensity: VisualDensity.standard,
              filled: true,
              fillColor: p.inputFill,
              isDense: true,
              constraints: BoxConstraints(minHeight: height),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: isMac ? 7.5 : 12),
              suffixIconConstraints: BoxConstraints.tightFor(width: height, height: height),
              suffixIconColor: p.textMuted,
              border: outline(BorderSide.none),
              enabledBorder: outline(BorderSide.none),
              focusedBorder: outline(BorderSide(color: p.link, width: 2)),
              errorBorder: outline(BorderSide(color: p.danger)),
              focusedErrorBorder: outline(BorderSide(color: p.danger, width: 2)),
              errorStyle: theme.textTheme.bodySmall!.copyWith(color: p.danger),
              errorMaxLines: 4,
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

class DialogActionLabel extends StatelessWidget {
  const DialogActionLabel(this.text, {super.key, required this.busy});
  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Visibility.maintain(visible: !busy, child: Text(text)),
      if (busy)
        SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: context.palette.text, semanticsLabel: text),
        ),
    ],
  );
}

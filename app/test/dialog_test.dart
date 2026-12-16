import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';

import 'support/fake_hub.dart';

void main() {
  const targets = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.macOS});
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Dialog roles, field size and counter $mode', (t) async {
      await pumpApp(t, isMac ? const Size(1024, 720) : const Size(390, 844), theme: mode);
      final context = t.element(find.byKey(const ValueKey('draft')));
      showDialog<void>(
        context: context,
        builder: (c) => ModoriDialog(
          title: const Text('이름 변경'),
          form: true,
          content: const LabeledInput(
            label: '이름',
            child: TextField(maxLength: 60, buildCounter: LabeledInput.counter),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
            FilledButton(onPressed: () {}, child: const Text('저장')),
          ],
        ),
      );
      await t.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      final field = find.descendant(of: dialog, matching: find.byType(TextField));
      final material = find.descendant(of: dialog, matching: find.byType(Material)).first;
      final card = t.widget<Material>(material);
      expect(card.color, context.palette.card);
      final shape = card.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(isMac ? 14 : 28));
      expect(shape.side.style, mode == ThemeMode.dark ? BorderStyle.solid : BorderStyle.none);
      final title = t.widget<AlertDialog>(dialog).titleTextStyle!;
      expect(title.fontSize, isMac ? 17 : 20);
      expect(title.fontWeight, FontWeight.w600);
      expect(t.getSize(field).height, closeTo(isMac ? 36 : 48, 1));
      expect(find.text('0/60'), findsNothing);
      await t.enterText(field, '가' * 54);
      await t.pumpAndSettle();
      expect(find.text('54/60'), findsOneWidget);
      await t.enterText(field, '가' * 61);
      await t.pumpAndSettle();
      expect(find.text('60/60'), findsOneWidget);
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
    }, variant: targets);
  }

  testWidgets('Long forms scroll above the keyboard and preserve validation at 130%', (t) async {
    await pumpApp(t, const Size(360, 720));
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final form = GlobalKey<FormState>();
    showDialog<void>(
      context: t.element(find.byKey(const ValueKey('draft'))),
      builder: (c) => ModoriDialog(
        title: Text('긴 제목을 표시합니다. ' * 6),
        form: true,
        content: Form(
          key: form,
          child: LabeledInput(
            label: '메모',
            child: TextFormField(minLines: 3, maxLines: 8, validator: (v) => '내용을 입력해 주세요'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          FilledButton(onPressed: () => form.currentState!.validate(), child: const Text('요청 보내기')),
        ],
      ),
    );
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 330);
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text('요청 보내기')).dy, lessThan(390));
    await t.tap(find.text('요청 보내기'));
    await t.pumpAndSettle();
    expect(find.text('내용을 입력해 주세요'), findsOneWidget);
    await t.ensureVisible(find.byType(TextFormField));
    await t.enterText(find.byType(TextFormField), '긴 내용입니다.\n' * 100);
    await t.pumpAndSettle();
    expect(find.text('취소').hitTestable(), findsOneWidget);
    expect(find.text('요청 보내기').hitTestable(), findsOneWidget);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Date and time pickers use Korean controls and card surfaces', (t) async {
    await pumpApp(t, isMac ? const Size(1024, 720) : const Size(390, 844));
    final context = t.element(find.byKey(const ValueKey('draft')));
    final theme = Theme.of(context);
    expect(theme.popupMenuTheme.color, context.palette.card);
    expect(theme.timePickerTheme.backgroundColor, context.palette.card);
    expect(theme.datePickerTheme.backgroundColor, context.palette.card);
    showDatePicker(context: context, initialDate: DateTime(2026), firstDate: DateTime(2025), lastDate: DateTime(2027));
    await t.pumpAndSettle();
    expect(find.text('날짜 선택'), findsOneWidget);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
    showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    await t.pumpAndSettle();
    expect(find.text('시간 선택'), findsOneWidget);
    expect(find.text('확인'), findsOneWidget);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
  }, variant: targets);
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';

import 'commands_test.dart' show CommandsHub;
import 'support/fake_hub.dart';

void main() {
  for (final (size, platform) in [
    (const Size(340, 780), TargetPlatform.android),
    (const Size(880, 920), TargetPlatform.android),
    (const Size(920, 410), TargetPlatform.android),
    (const Size(1100, 800), TargetPlatform.macOS),
  ]) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('focus expands the empty editor once, border never reflows $size ${theme.name}', (t) async {
        final app = await pumpApp(t, size, hub: CommandsHub()..fillChat(2), theme: theme);
        final field = find.byKey(const ValueKey('draft'));
        final shell = find.byKey(t.widget<Composer>(find.byType(Composer)).shellKey!);
        final chip = find.byKey(const ValueKey('engine-chip'));
        final send = find.byKey(const ValueKey('send'));
        final focus = t.widget<TextField>(field).focusNode!;
        List<Rect> bounds() => [
          for (final f in [shell, field, chip, send]) t.getRect(f),
        ];
        Future<void> check(String reason) async {
          expect(focus.hasFocus, isFalse);
          final before = bounds();
          await t.showKeyboard(field);
          await t.pump();
          expect(focus.hasPrimaryFocus, isTrue);
          expect(bounds(), before, reason: reason);
          await t.pumpAndSettle();
          expect(bounds(), before, reason: reason);
          focus.unfocus();
          await t.pumpAndSettle();
          expect(bounds(), before, reason: reason);
        }

        final compact = bounds();
        final padding = t.widget<Container>(shell).decoration!.padding;
        expect(compact[2].right, lessThan(compact[1].left));
        await t.tap(field);
        await t.pump();
        await t.pump(const Duration(milliseconds: 65));
        final mid = bounds();
        await t.pumpAndSettle();
        final open = bounds();
        expect(t.widget<Container>(shell).decoration!.padding, padding);
        expect(mid.first.height, inExclusiveRange(compact.first.height, open.first.height));
        expect(open[1].width, greaterThan(compact[1].width + 100));
        expect(open[1].bottom, lessThanOrEqualTo(open[2].top));
        expect(open.first.bottom, compact.first.bottom);
        expect(open.last.center.dy, compact.last.center.dy);
        focus.unfocus();
        await t.pumpAndSettle();
        expect(bounds(), compact);
        await t.enterText(field, '첫 줄');
        focus.unfocus();
        await t.pumpAndSettle();
        expect(bounds().first, open.first);
        await check('one line draft');
        await t.enterText(field, '첫 줄\n두 번째 줄');
        focus.unfocus();
        await t.pumpAndSettle();
        await check('two lines');
        app.chat.attach([LocalAttachment(XFile(File('assets/images/app-icon.png').absolute.path))]);
        await t.pumpAndSettle();
        expect(find.byType(DraftPhoto), findsOneWidget);
        await check('photo preview');
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}

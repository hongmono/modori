// Renders every screen at phone and unfolded sizes in both themes, for design review.
// Not part of `flutter test`. Run: flutter test tool/review_test.dart --dart-define=OUT_DIR=<output>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/state/app_state.dart';

import '../test/support/fake_hub.dart';

const outDir = String.fromEnvironment('OUT_DIR');

const sizes = {'phone': Size(410, 920), 'open': Size(880, 900)};
const screens = ['chat', 'tasks', 'all', 'detail', 'done', 'settings', 'drawer', 'search', 'nosidebar'];

void main() {
  for (final MapEntry(key: sizeName, value: size) in sizes.entries) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final screen in screens) {
        if (screen == 'drawer' && sizeName != 'phone') continue;
        if (screen == 'nosidebar' && sizeName == 'phone') continue;
        testWidgets('$sizeName $screen ${theme.name}', (tester) async {
          final s = await pumpApp(tester, size, theme: theme);
          switch (screen) {
            case 'tasks':
              s.selectTab(AppTab.tasks);
            case 'all':
              s.selectTab(AppTab.tasks);
              s.work.setTaskScope(TaskScope.all);
            case 'detail':
              s.selectTab(AppTab.tasks);
              s.work.selectTask('mcp:lane-photo');
            case 'done':
              s.selectTab(AppTab.tasks);
              s.work.setTaskScope(TaskScope.all);
              await tester.pumpAndSettle();
              if (sizeName == 'phone') await tester.tap(find.byKey(const ValueKey('lane-done')));
            case 'settings':
              if (sizeName == 'phone') {
                await tester.tap(find.byTooltip('메뉴').first);
                await tester.pumpAndSettle();
              }
              await tester.tap(find.byTooltip('설정').last);
            case 'search':
              s.selectTab(AppTab.tasks);
              s.work.setTaskQuery('큰 파일');
            case 'nosidebar':
              s.settings.toggleSidebar();
            case 'drawer':
              await tester.tap(find.byTooltip('메뉴').first);
          }
          await tester.pumpAndSettle();
          final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
          await tester.runAsync(() async {
            final img = await layer.toImage(Offset.zero & size);
            final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
            Directory(outDir).createSync(recursive: true);
            File('$outDir/$sizeName-$screen-${theme.name}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        });
      }
    }
  }
}

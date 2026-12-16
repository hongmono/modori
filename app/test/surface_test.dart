import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

void main() {
  test('text keeps 4.5:1 on every surface, behind glass too', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      for (final brightness in Brightness.values) {
        final p = buildTheme(brightness).extension<Palette>()!;
        // The worst backdrop a float sits on is the owner's bubble.
        final glass = Color.alphaBlend(p.circle.withValues(alpha: p.glass), p.userBubble);
        final surfaces = {
          'page': p.background, 'sidebar': p.sidebar, 'card': p.card, 'float': p.circle, //
          'raised': p.raised, 'field': p.inputFill, 'selected': p.selected, 'glass': glass,
        };
        for (final MapEntry(key: name, value: surface) in surfaces.entries) {
          for (final (role, color) in [('text', p.text), ('muted', p.textMuted)]) {
            expect(contrast(color, surface), greaterThanOrEqualTo(4.5), reason: '$platform $brightness $role on $name');
          }
        }
        for (final name in ['page', 'sidebar', 'card', 'float']) {
          expect(contrast(p.link, surfaces[name]!), greaterThanOrEqualTo(4.5), reason: '$platform $brightness link on $name');
        }
        expect(contrast(p.userBubbleText, p.userBubble), greaterThanOrEqualTo(4.5));
        expect(contrast(p.onSend, p.send), greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('a float is glass only where the platform and the settings allow it', (tester) async {
    addTearDown(() => reduceTransparency.value = false);
    Future<void> pump({bool highContrast = false}) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: highContrast),
          child: SurfaceSettings(child: child!),
        ),
        home: const Center(child: FloatSurface(child: SizedBox.square(dimension: 44))),
      ),
    );
    final fill = find.descendant(of: find.byType(FloatSurface), matching: find.byType(Material));
    void expectGlass(bool glass) {
      expect(find.byType(BackdropFilter), glass ? findsOneWidget : findsNothing);
      expect(tester.widget<Material>(fill).color!.a, glass ? lessThan(1) : 1);
    }

    await pump();
    expectGlass(defaultTargetPlatform != TargetPlatform.android);
    await pump(highContrast: true);
    expectGlass(false);
    await pump();
    reduceTransparency.value = true;
    await tester.pump();
    expectGlass(false);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}));
}

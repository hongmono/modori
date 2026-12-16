import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/ui/theme.dart';

void main() {
  test('uses the product names for the device locale', () {
    expect(productName(const Locale('ko', 'KR')), productNameKo);
    expect(productName(const Locale('en', 'US')), productNameEn);
  });

  test('the configured accent is used on Android and toned for Mac material', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(buildTheme(Brightness.light).extension<Palette>()!.accent, const Color(brandColor));
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    for (final brightness in Brightness.values) {
      final theme = buildTheme(brightness);
      final accent = theme.extension<Palette>()!.accent;
      final shift = brightness == Brightness.light ? -32 : 44;
      for (final bits in [0, 8, 16]) {
        expect((accent.toARGB32() >> bits) & 255, (((brandColor >> bits) & 255) + shift).clamp(0, 255));
      }
      const custom = Color(0xff0066cc);
      expect(buildTheme(brightness, accent: custom).extension<Palette>()!.accent, custom);
    }
  });
}

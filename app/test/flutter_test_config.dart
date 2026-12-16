import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:modori/core/runtime.dart';

// Goldens render with the bundled fonts (Pretendard, Material icons) instead of the Ahem test font,
// so the images are readable screenshots of each fold posture.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final name = Platform.isMacOS
      ? 'libmodori_core.dylib'
      : Platform.isWindows
      ? 'modori_core.dll'
      : 'libmodori_core.so';
  final library = File('../target/debug/$name');
  if (!library.existsSync()) {
    final build = await Process.run('cargo', ['build', '--locked', '-p', 'modori-core'], workingDirectory: '..');
    if (build.exitCode != 0) throw StateError(build.stderr.toString());
  }
  await initializeCore(testLibrary: library.absolute.path);
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  await testMain();
}

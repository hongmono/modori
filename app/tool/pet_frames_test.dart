// Native check of the desktop character's frames.
// flutter test tool/pet_frames_test.dart --dart-define=OUT_DIR=/tmp/pet
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/features/chat/presentation/pet_frames.dart';

const output = String.fromEnvironment('OUT_DIR');

void main() {
  testWidgets('every mood draws and moves', (t) async {
    await t.runAsync(() async {
      const side = 200;
      final artist = await PetFrames.open(null);
      final recorder = ui.PictureRecorder();
      final sheet = ui.Canvas(recorder)..drawColor(const ui.Color(0xff8899aa), ui.BlendMode.src);
      for (final mood in CharacterMood.values) {
        int? before;
        var changed = false, ink = 0;
        for (var i = 0; i < 40; i++) {
          final data = (await artist.draw(mood, i == 0 ? 0 : .05, side))!;
          expect(data.lengthInBytes, side * side * 4);
          final sum = Object.hashAll(data.buffer.asUint32List());
          ink = data.buffer.asUint32List().where((v) => v != 0).length;
          changed |= before != null && before != sum;
          before = sum;
          if (i % 5 != 4) continue;
          final buffer = await ui.ImmutableBuffer.fromUint8List(data.buffer.asUint8List());
          final codec = await ui.ImageDescriptor.raw(
            buffer,
            width: side,
            height: side,
            pixelFormat: ui.PixelFormat.rgba8888,
          ).instantiateCodec();
          sheet.drawImage(
            (await codec.getNextFrame()).image,
            ui.Offset(i ~/ 5 * side.toDouble(), mood.index * side.toDouble()),
            ui.Paint(),
          );
        }
        expect(changed, isTrue, reason: '${mood.name} moves');
        expect(ink, greaterThan(side * side ~/ 10), reason: '${mood.name} is drawn');
      }
      artist.dispose();
      if (output.isEmpty) return;
      final image = await recorder.endRecording().toImage(side * 8, side * CharacterMood.values.length);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(output).createSync(recursive: true);
      File('$output/moods.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  // The window keeps one round of these poses and shows it again: whichever pose came before,
  // the same time since the timeline began must give the same picture.
  testWidgets('no dots stand over the head while the bubble says it is thinking', (t) async {
    await t.runAsync(() async {
      const side = 200;
      final artist = await PetFrames.open(null);
      for (var i = 0; i < 40; i++) {
        final pixels = (await artist.draw(CharacterMood.thinking, i == 0 ? 0 : .1, side))!.buffer.asUint8List();
        // Before the pose has settled they fade. The head begins below a quarter of the frame.
        for (var at = 0; at < side * (side ~/ 5) * 4; at += 4) {
          expect(pixels[at + 3], lessThan(30), reason: 'picture $i, row ${at ~/ 4 ~/ side}');
        }
      }
      artist.dispose();
    });
  });

  testWidgets('a pose at rest repeats after its round', (t) async {
    await t.runAsync(() async {
      const side = 200;
      final artist = await PetFrames.open(null);
      expect(artist.rounds.keys, ['idle', 'sleeping']);
      for (final (mood, before) in [
        (CharacterMood.idle, CharacterMood.thinking),
        (CharacterMood.idle, CharacterMood.sleeping),
        (CharacterMood.sleeping, CharacterMood.idle),
      ]) {
        final round = artist.rounds[mood.name]!;
        await artist.draw(before, 0, side);
        await artist.draw(before, 1.37, side);
        await artist.draw(mood, .02, side);
        await artist.draw(mood, .98, side);
        final once = <Uint8List>[];
        for (var i = 0; i < 40; i++) {
          final picture = (await artist.draw(mood, round / 20, side))!.buffer.asUint8List();
          if (i < 20) {
            once.add(Uint8List.fromList(picture));
            continue;
          }
          var most = 0;
          for (var at = 0; at < picture.length; at++) {
            most = math.max(most, (picture[at] - once[i - 20][at]).abs());
          }
          expect(most, lessThan(4), reason: '${mood.name} after ${before.name}, step ${i - 20}');
        }
      }
      artist.dispose();
    });
  });
}

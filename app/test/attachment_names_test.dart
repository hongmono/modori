import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:modori/features/chat/domain/attachment_names.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';

import 'conversations_test.dart' show ChatHub;
import 'support/fake_hub.dart';

Map<String, dynamic> _file(String id, String name, String type) => {'id': id, 'filename': name, 'size': 2048, 'contentType': type};

void main() {
  group('labels', () {
    test('count each kind in order and keep the real extension', () {
      expect(
        fileLabels([
          _file('a', '01-launch.png', 'image/png'),
          _file('b', '/Users/me/Downloads/very/long/path/스크린샷 2026-12-18 오후 3.14.15.JPG', 'image/jpeg'),
          _file('c', '제안서 최종_v3.pdf', 'application/pdf'),
          _file('d', 'screen-recording.mov', 'video/quicktime'),
          _file('e', '회의.m4a', 'audio/mp4'),
          _file('f', 'notes.txt', 'text/plain'),
          _file('g', 'capture.png', 'image/png'),
        ]),
        ['image1.png', 'image2.jpg', 'file1.pdf', 'video1.mov', 'audio1.m4a', 'file2.txt', 'image3.png'],
      );
    });

    test('fall back to the content type, then to no extension', () {
      expect(
        fileLabels([
          _file('a', 'photo', 'image/jpeg'),
          _file('b', 'README', 'application/octet-stream'),
          _file('c', 'archive.tar.gz', 'application/gzip'),
          {'id': 'd', 'contentType': 'application/pdf'},
          _file('e', '.env', 'text/plain'),
        ]),
        ['image1.jpg', 'file1', 'file2.gz', 'file3.pdf', 'file4.txt'],
      );
    });

    test('draft files without a type use the extension', () {
      final files = [
        for (final name in ['붙여넣은 글.txt', 'IMG_0001.HEIC', 'clip.mp4', 'IMG_0002.png']) LocalAttachment(XFile('/tmp/$name'), name) as PlatformFile,
      ];
      expect(draftLabels(files), ['file1.txt', 'image1.heic', 'video1.mp4', 'image2.png']);
    });

    test('a file-only message previews with its label', () {
      ChatMessage message(List<Map<String, dynamic>> files, [String text = '']) => ChatMessage.fromJson({
        'seq': 1,
        'id': 'm1',
        'channelId': 'chat',
        'text': text,
        'author': 'owner',
        'timestamp': '2026-12-18T00:00:00Z',
        'reactions': const <String>[],
        'attachments': files,
      });
      expect(message([_file('a', '01-launch.png', 'image/png')]).preview, 'image1.png');
      expect(message([_file('a', '01-launch.png', 'image/png')], '봐 줘').preview, '봐 줘');
      expect(message([]).preview, '첨부 파일');
    });
  });

  testWidgets('bubbles and reply previews show labels, not local names', (tester) async {
    final hub = ChatHub()..fillChat(2);
    final messages = hub.contract['pages']['chat']['messages'] as List;
    final reply = messages.first, original = messages.last;
    original
      ..['text'] = ''
      ..['attachments'] = [
        _file('a', '01-launch.png', 'image/png'),
        _file('b', 'IMG_2041.jpg', 'image/jpeg'),
        _file('c', '/var/mobile/tmp/제안서 최종_v3.pdf', 'application/pdf'),
        _file('d', 'screen-recording-2026.mp4', 'video/mp4'),
      ];
    // The hub stores the quoted file's own name.
    reply
      ..['replyTo'] = original['id']
      ..['replyPreview'] = '01-launch.png';
    await pumpApp(tester, const Size(410, 920), hub: hub);
    for (final local in ['01-launch.png', 'IMG_2041.jpg', '/var/mobile/tmp/제안서 최종_v3.pdf', 'screen-recording-2026.mp4']) {
      expect(find.textContaining(local), findsNothing);
    }
    expect(find.text('file1.pdf'), findsOneWidget);
    expect(find.text('video1.mp4'), findsOneWidget);
    expect(find.text('image1.png'), findsOneWidget, reason: 'the reply preview');
  });
}

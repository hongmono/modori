import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';

/// Listen before the first pull. Android may already have received a share
/// before the Flutter engine or the navigator was ready.
class ShareInbox {
  static const channel = MethodChannel('modori/shares');
  Future<void> _pending = Future.value();
  bool _closed = false;

  void start(AppState state, void Function(String? error) show) {
    Future<void> check() => _pending = _pending.then((_) async {
      while (!_closed) {
        await state.chat.readyForDraft;
        if (_closed) return;
        try {
          final item = await channel.invokeMapMethod<String, dynamic>('take', {'remaining': state.chat.chatSlots});
          if (item == null || _closed) return;
          final files = [for (final row in item['files']) LocalAttachment(XFile(row['path']), row['name'])];
          await state.chat.readyForDraft;
          if (_closed) return;
          show(state.chat.prepareChatDraft(item['text'], files));
        } on MissingPluginException {
          return;
        } on PlatformException catch (error) {
          show(error.message ?? '공유한 내용을 가져올 수 없어요.');
          return;
        }
      }
    });
    channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await check();
    });
    unawaited(check());
  }

  void dispose() {
    _closed = true;
    channel.setMethodCallHandler(null);
  }
}

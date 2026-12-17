import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';

Future<void> confirmExternalLink(BuildContext context, String raw) async {
  final url = Uri.tryParse(raw);
  if (url == null || !['https', 'http'].contains(url.scheme) || url.host.isEmpty || url.userInfo.isNotEmpty || raw.length > 2048) return;
  final ok = await openDialog<bool>(
    context: context,
    builder: (context) => ModoriDialog(
      title: const Text('브라우저에서 열까요?'),
      content: Text(url.toString(), textDirection: TextDirection.ltr),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('열기')),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (context.mounted) showNotice(context, '링크를 열 수 없어요.');
  }
}

import 'character_preview.dart';
import 'character_studio.dart';

import 'package:flutter/material.dart';

import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/progress.dart';

const accents = <int, String>{
  0: '기본',
  0xffd97757: '살구',
  0xffb14c76: '장미',
  0xff7656bc: '보라',
  0xff336fc0: '파랑',
  0xff147a74: '청록',
  0xff508442: '풀빛',
};

Future<void> showProfile(BuildContext context) => isMac
    ? macSheet(context, (_) => const ProfileEditor(), width: 620)
    : Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const ProfileEditor()));

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key});
  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final app = readApp(context);
  late final api = app.repository as ProfileApi;
  late final profile = app.assistant.value;
  late final name = TextEditingController(text: profile.name),
      address = TextEditingController(text: profile.address),
      tone = TextEditingController(text: profile.tone);
  late int selected = profile.color?.toARGB32() ?? 0;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    address.dispose();
    tone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || name.text.trim().isEmpty || !identical(app.repository, api)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final changes = <String, dynamic>{
        if (name.text.trim() != profile.name) 'name': name.text.trim(),
        if (address.text.trim() != profile.address) 'address': address.text.trim(),
        if (tone.text.trim() != profile.tone) 'tone': tone.text.trim(),
        if (selected != (profile.color?.toARGB32() ?? 0))
          'color': selected == 0 ? null : '#${selected.toRadixString(16).substring(2).toUpperCase()}',
      };
      if (changes.isNotEmpty) await api.updateProfile(changes);
      await app.refreshChannels();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => error = '프로필을 저장하지 못했어요. 연결을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('비서 프로필'),
        actions: [TextButton(onPressed: busy || name.text.trim().isEmpty ? null : save, child: const Text('저장'))],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: busy,
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null) Text(error!, style: TextStyle(color: context.palette.danger)),
              const CharacterPreview(),
              if (api is CharacterApi)
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('대화 캐릭터'),
                  subtitle: const Text('설명이나 그림으로 만들기'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CharacterStudio())),
                ),
              const SizedBox(height: 12),
              LabeledInput(
                label: '이름',
                child: TextField(
                  buildCounter: LabeledInput.counter,
                  key: const ValueKey('profile-name'),
                  controller: name,
                  onChanged: (_) => setState(() {}),
                  maxLength: 100,
                ),
              ),
              const SizedBox(height: 16),
              LabeledInput(
                label: '나를 부르는 호칭',
                child: TextField(buildCounter: LabeledInput.counter, controller: address, maxLength: 100),
              ),
              const SizedBox(height: 16),
              LabeledInput(
                label: '말투',
                child: TextField(
                  buildCounter: LabeledInput.counter,
                  controller: tone,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(hintText: '짧고 편안한 존댓말'),
                ),
              ),
              const SizedBox(height: 16),
              Text('비서 색상', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final e in accents.entries)
                    ChoiceChip(
                      selected: selected == e.key,
                      onSelected: (_) => setState(() => selected = e.key),
                      avatar: e.key == 0 ? null : CircleAvatar(backgroundColor: Color(e.key)),
                      label: Text(e.value),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text('같은 허브에 연결한 모든 기기에 적용돼요.', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> setReceipt(BuildContext context, String style) async {
  final app = readApp(context), api = app.repository as ProfileApi;
  final profile = app.assistant.value;
  if (!receiptStyles.containsKey(style) || profile.receiptIcon == style) return;
  try {
    await api.updateProfile({'receiptIcon': style});
    await app.refreshChannels();
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('전달 표시를 저장하지 못했어요.')));
  }
}

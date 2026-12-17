import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/character/character_session.dart';

import 'character_preview.dart';

typedef ProfilePhoto = ({String name, Uint8List bytes});
Future<ProfilePhoto?> pickProfilePhoto({bool pngOnly = false}) async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: pngOnly ? ['png'] : ['png', 'jpg', 'jpeg', 'webp', 'gif'],
  );
  if (result.isEmpty) return null;
  final picked = result.single;
  final size = await picked.length();
  if (size == null || size > 10 * 1024 * 1024) throw const FormatException();
  return (name: picked.name, bytes: await picked.readAsBytes());
}

class CharacterStudio extends StatefulWidget {
  const CharacterStudio({super.key});
  @override
  State<CharacterStudio> createState() => _CharacterStudioState();
}

class _CharacterStudioState extends State<CharacterStudio> {
  late final app = readApp(context);
  late final api = app.repository as CharacterApi;
  final prompt = TextEditingController();
  CharacterRig? candidate;
  ProfilePhoto? photo;
  Timer? timer;
  bool _visible = true;
  String? error;
  bool loading = true, working = false, enabled = false, hasActive = false;
  bool get valid => mounted && identical(app.repository, api);
  bool get busy => loading || working;
  @override
  void initState() {
    super.initState();
    unawaited(read());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (_visible == visible) return;
    _visible = visible;
    if (!visible) {
      timer?.cancel();
    } else if (working) {
      unawaited(read());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    prompt.dispose();
    candidate?.retire();
    super.dispose();
  }

  Future<void> read() async {
    timer?.cancel();
    try {
      final data = await api.character();
      if (!valid) return;
      if (data == null) throw const FormatException();
      working = data['busy'] == true;
      enabled = data['enabled'] == true;
      hasActive = data['current'] != null;
      error = data['failed'] == true ? '생성에 실패했어요. 기존 캐릭터는 그대로예요.' : null;
      if (working) {
        if (_visible) timer = Timer(const Duration(seconds: 3), read);
      } else if (data['preview'] != candidate?.id) {
        final id = data['preview'] as String?;
        final rig = id == null ? null : await CharacterRig.load(app.serverUrl, id);
        if (!valid) {
          rig?.retire();
          return;
        }
        candidate?.retire();
        candidate = rig;
      }
    } catch (_) {
      working = false;
      error = '캐릭터를 확인하지 못했어요. 다시 조회해 주세요.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> pick() async {
    try {
      final file = await pickProfilePhoto(pngOnly: !enabled);
      if (valid && file != null) setState(() => photo = file);
    } catch (_) {
      if (mounted) setState(() => error = '10 MB 이하의 이미지 파일을 골라 주세요.');
    }
  }

  Future<void> generate({bool local = false}) async {
    if (busy || !valid || (local ? photo == null : !enabled)) return;
    final accepted = await openDialog<bool>(
      context: context,
      builder: (c) => ModoriDialog(
        title: Text(local ? '그림에 동작을 입힐까요?' : '캐릭터를 만들까요?'),
        content: local
            ? const Text('눈과 입이 없는 투명 PNG를 사용해 주세요. 허브에서 무료로 처리하고 이전 미리보기를 교체해요.')
            : const Text(
                '설명과 선택한 그림을 Google에 보내 이미지 한 장을 만들어요. 입력과 생각 토큰에 따라 요금이 달라지며 이전 예시는 약 US\$0.056이에요. 새 미리보기가 완성되면 이전 미리보기는 교체돼요.',
              ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(local ? '동작 입히기' : '한 번 생성')),
        ],
      ),
    );
    if (!valid || accepted != true || busy) return;
    setState(() {
      error = null;
      loading = true;
    });
    try {
      final reference = photo == null ? null : await (api as ProfileApi).avatar(photo!.name, null, photo!.bytes);
      if (!valid) return;
      await api.character(
        local
            ? {'action': 'import', 'reference': reference!}
            : {'action': 'generate', 'prompt': prompt.text.trim(), 'reference': ?reference},
      );
      if (valid) await read();
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = '요청 결과를 확인하지 못했어요. 다시 생성하기 전에 상태를 조회해 주세요.';
        });
      }
    }
  }

  Future<void> apply({bool reset = false}) async {
    if (busy || !valid) return;
    setState(() => loading = true);
    try {
      final result = await api.character(reset ? {'action': 'reset'} : {'action': 'apply', 'id': candidate!.id});
      if (!valid) return;
      if (result == null || result['current'] != (reset ? null : candidate!.id)) throw const FormatException();
      app.character.replace(reset ? null : candidate);
      if (!reset) candidate = null;
      app.character.refresh();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = '적용하지 못했어요. 최신 미리보기를 다시 조회해 주세요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('대화 캐릭터'),
        actions: [IconButton(onPressed: loading ? null : read, tooltip: '상태 다시 조회', icon: const Icon(Icons.refresh_rounded))],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: [
                CharacterPreview(key: ObjectKey(candidate), candidate: candidate),
                if (busy) ...[
                  const SizedBox(height: 14),
                  const LinearProgressIndicator(),
                  if (working) const Padding(padding: EdgeInsets.only(top: 8), child: Text('캐릭터를 만들고 있어요. 이 화면을 닫아도 계속 진행돼요.')),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error!, style: TextStyle(color: palette.danger)),
                  ),
                if (candidate != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FilledButton.icon(
                      onPressed: busy ? null : apply,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('모든 기기에 적용'),
                    ),
                  ),
                if (hasActive) TextButton(onPressed: busy ? null : () => apply(reset: true), child: const Text('기본 캐릭터로 돌아가기')),
                const SizedBox(height: 20),
                Text('어떤 캐릭터로 바꿀까요?', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                if (enabled)
                  TextField(
                    controller: prompt,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 600,
                    enabled: enabled && !busy,
                    onChanged: (_) => setState(() {}),
                    decoration: floatField(context, const InputDecoration(hintText: '예를 들어, 작은 노란 스카프를 두른 하늘색 수달'), radius: 16),
                  ),
                if (photo == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : pick,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(enabled ? '참고 이미지 고르기' : '투명 PNG 고르기'),
                    ),
                  )
                else
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Image.memory(photo!.bytes, width: 48, height: 48, fit: BoxFit.cover, cacheWidth: 128),
                    title: Text(photo!.name, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      tooltip: '이미지 빼기',
                      onPressed: busy ? null : () => setState(() => photo = null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  !loading && !enabled
                      ? '그림에 무료로 동작을 입힐 수 있어요. 눈과 입이 없는 정면 캐릭터를 투명 PNG로 준비해 주세요. 설명이나 사진으로 새 그림을 만들려면 허브에 생성 키가 필요해요.'
                      : '설명이나 사진 중 하나만 있어도 돼요. 기존 사진은 그대로 두고, 대화에서 쓸 캐릭터를 만들어요.',
                  style: TextStyle(color: palette.textMuted),
                ),
                const SizedBox(height: 12),
                if (enabled)
                  FilledButton.icon(
                    icon: const Icon(Icons.auto_awesome),
                    onPressed: !enabled || busy || prompt.text.trim().isEmpty && photo == null ? null : generate,
                    label: const Text('미리보기 만들기'),
                  ),
                if (photo != null && photo!.name.toLowerCase().endsWith('.png'))
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => generate(local: true),
                    icon: const Icon(Icons.animation),
                    label: const Text('PNG에 동작만 입히기 · 무료'),
                  ),
                if (!enabled && photo != null && !photo!.name.toLowerCase().endsWith('.png')) const Text('투명 PNG를 선택해 주세요.'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

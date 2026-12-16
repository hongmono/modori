import 'package:flutter/material.dart';
import 'package:modori/features/library/presentation/library.dart';
import 'package:modori/features/spaces/presentation/space_settings.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';

class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({super.key});
  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

class _ExtensionsScreenState extends State<ExtensionsScreen> {
  bool busy = false;
  Future<void> change(String id, bool enabled) async {
    setState(() => busy = true);
    try {
      await readApp(context).toggleExtension(id, enabled);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('변경 내용을 확인하지 못했어요. 다시 시도해 주세요.')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final registry = context.assistant.registry
        .where((e) => e['id'] != 'watchers')
        .where((e) => !context.assistant.unified || e['surfaces'] is! List || (e['surfaces'] as List).isNotEmpty || e['id'] != 'approvals')
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('채널 관리')),
      body: registry.isEmpty
          ? const Center(child: Text('허브가 제공하는 채널이 없어요.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('채널을 끄면 연결된 모든 기기에서 해당 화면이 숨겨져요.'),
                if (canOpenAutomations(context.assistant, readApp(context).repository))
                  const Text('‘$automationTitle’에서 시간을 정해 둔 일과 계속 지켜보는 항목을 확인할 수 있어요.'),
                if (readApp(context).boards.supportsSpaces)
                  ListTile(
                    title: const Text('채널 배치 및 예약'),
                    leading: const Icon(Icons.tune),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => manageSpaces(context, null),
                  ),
                const SizedBox(height: 12),
                for (final item in registry)
                  SwitchListTile(
                    title: Text((item['name'] ?? item['id']).toString().replaceAll('스페이스', '채널')),
                    value: item['enabled'] != false,
                    onChanged: busy || item['enabled'] is! bool ? null : (value) => change(item['id'], value),
                    subtitle: Text(
                      [
                        if (item['id'] == 'library')
                          '$automationTitle · 기억 보기'
                        else if (item['description'] is String)
                          (item['description'] as String).replaceAll('스페이스', '채널').replaceAll('확장', '채널'),
                        if (item['surfaces'] is List && item['surfaces'].isNotEmpty)
                          (item['surfaces'] as List).map((e) => e['title'] ?? e['id']).join(', '),
                        for (final (key, title) in [
                          if (item['surfaces'] == null) ...[('channels', '채널'), ('spaces', '화면')],
                          ('commands', '명령'),
                        ])
                          if (item[key] is List && item[key].isNotEmpty)
                            '$title  ·  ${(item[key] as List).map((e) => e is Map ? e["title"] ?? e["id"] : e).join(", ")}',
                      ].join('\n'),
                    ),
                  ),
              ],
            ),
    );
  }
}

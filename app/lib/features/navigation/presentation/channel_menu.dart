import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/channel_look.dart';

typedef MenuAction = (String label, IconData icon, VoidCallback run);

const deleteIcon = Symbols.delete;

/// A sheet on the phone, a menu at the pointer on the Mac.
Future<void> rowMenu(BuildContext context, String title, List<MenuAction> actions, {Widget? glyph, Offset? at}) async {
  if (actions.isEmpty) return;
  final danger = context.palette.danger;
  final picked = at != null
      ? await macMenu(context, at, [
          for (final (i, (label, icon, _)) in actions.indexed) ('$i', label, icon),
        ], danger: {for (final (i, (_, icon, _)) in actions.indexed) if (icon == deleteIcon) '$i'})
      : await showModalBottomSheet<String>(
          context: context,
          sheetAnimationStyle: Motion.sheet(context),
          useSafeArea: true,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                ListTile(leading: glyph, title: Text(title, style: Theme.of(context).textTheme.titleLarge)),
                for (final (i, (label, icon, _)) in actions.indexed)
                  ListTile(
                    textColor: icon == deleteIcon ? danger : null,
                    iconColor: icon == deleteIcon ? danger : null,
                    leading: Icon(icon),
                    title: Text(label),
                    onTap: () => Navigator.pop(context, '$i'),
                  ),
              ],
            ),
          ),
        );
  if (picked != null && context.mounted) actions[int.parse(picked)].$3();
}

/// The same actions for every channel. The sidebar passes [onArrange]. The full
/// list has a handle and a switch of its own, so there the menu is [short].
Future<void> channelMenu(BuildContext context, String id, {Offset? at, VoidCallback? onArrange, bool short = false}) async {
  final app = readApp(context);
  final entry = channelEntries(app).where((e) => e.links.any((l) => l.id == id)).firstOrNull;
  final link = entry?.links.firstWhere((l) => l.id == id);
  if (entry == null || link == null) return;
  final space = app.boards.summary(id);
  return rowMenu(
    context,
    short ? entry.title : link.title,
    at: at,
    glyph: channelGlyph(app, link, size: 24, color: context.palette.text),
    [
      if (app.chat.supportsLooks)
        for (final l in short ? entry.links : [link])
          (short && entry.links.length > 1 ? '‘${l.title}’ 꾸미기' : '꾸미기', Symbols.palette, () => editChannelLook(context, l.id))
      else if (space != null || app.chat.channels.any((c) => c.id == id))
        // A hub that cannot save pictures still renames.
        ('이름 변경', Symbols.edit, () => _rename(context, id, link.title, space: space != null || link.kind == 'forum', revision: space?.revision)),
      if (onArrange != null) ('순서 바꾸기', Symbols.swap_vert, onArrange),
      if (!short && entry.on != null) ('끄기', Symbols.visibility_off, () => setChannel(context, () => app.toggleExtension(entry.owner, false))),
      if (app.assistant.value.deletes && entry.owner.isNotEmpty) ('삭제', deleteIcon, () => _delete(context, entry)),
    ],
  );
}

/// Runs a change to a channel and says so when it did not go through.
Future<void> setChannel(BuildContext context, Future<void> Function() change) async {
  final notices = Notices.of(context);
  try {
    await change();
  } catch (_) {
    notices.show('변경 내용을 확인하지 못했어요. 다시 시도해 주세요.');
  }
}

Future<void> _delete(BuildContext context, ChannelEntry entry) async {
  final app = readApp(context);
  final lines = [
    if (entry.links.length > 1) '채널 ${entry.links.length}개가 함께 목록에서 사라져요. 대화는 남아 있어요.' else '목록에서 사라져요. 대화는 남아 있어요.',
    if (entry.links.any((l) => l.kind == 'tasks')) '진행 중인 작업은 멈추지 않아요.',
    '채널 관리의 ‘삭제한 채널’에서 되돌릴 수 있어요.',
  ];
  final confirmed = await openDialog<bool>(
    context: context,
    builder: (context) => ModoriDialog(
      title: Text('‘${entry.title}’ 채널을 삭제할까요?'),
      content: Text(lines.join('\n')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
        MetaData(
          metaData: TapImpact.confirm,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.palette.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
          ),
        ),
      ],
    ),
  );
  if (confirmed == true && context.mounted) await setChannel(context, () => app.deleteExtension(entry.owner, true));
}

class ChannelMenuButton extends StatelessWidget {
  const ChannelMenuButton(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: '채널 메뉴',
    icon: const Icon(Symbols.more_horiz),
    onPressed: () => channelMenu(context, id, at: menuPosition(context)),
  );
}

/// Below the button that opened it. The phone shows a sheet instead.
Offset? menuPosition(BuildContext context) {
  if (!isMac) return null;
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset(0, box.size.height));
}

Future<void> _rename(BuildContext context, String id, String title, {required bool space, int? revision}) async {
  final state = readApp(context);
  final name = await openDialog<String>(context: context, builder: (_) => _RenameDialog(title));
  if (name == null || !context.mounted) return;
  final notices = Notices.of(context);
  final error = await state.chat.saveNavigation({'kind': space ? 'space' : 'chat', 'id': id, 'title': name, 'revision': ?revision});
  if (error != null) notices.show(error);
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.title);
  final String title;
  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late String value = widget.title;
  @override
  Widget build(BuildContext context) {
    final valid = value.isNotEmpty && value != widget.title && value.length <= 60;
    return ModoriDialog(
      title: const Text('채널 이름 변경'),
      form: true,
      content: LabeledInput(
        label: '이름',
        child: TextFormField(
          buildCounter: LabeledInput.counter,
          key: const ValueKey('rename-input'),
          initialValue: widget.title,
          autofocus: true,
          maxLength: 60,
          onChanged: (text) => setState(() => value = text.trim()),
          onFieldSubmitted: (_) {
            if (valid) Navigator.pop(context, value);
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: valid ? () => Navigator.pop(context, value) : null, child: const Text('저장')),
      ],
    );
  }
}

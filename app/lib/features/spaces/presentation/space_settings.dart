import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/navigation/presentation/arrange_list.dart';
import 'package:modori/features/navigation/presentation/channel_look.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';

const _days = ['월', '화', '수', '목', '금', '토', '일'];
String _clock(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
TimeOfDay _time(String t) => TimeOfDay(hour: int.parse(t.substring(0, 2)), minute: int.parse(t.substring(3)));

Future<void> _rename(BuildContext context, String id, String title, {required bool space, int? revision}) async {
  final state = readApp(context);
  final name = await showDialog<String>(context: context, builder: (_) => _RenameDialog(title));
  if (name == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final error = await state.chat.saveNavigation({'kind': space ? 'space' : 'chat', 'id': id, 'title': name, 'revision': ?revision});
  if (error != null && messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(error)));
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

/// 꾸미기 covers the name too. A hub that cannot save pictures still renames.
(String, String, IconData) _nameItem(BuildContext context) =>
    readApp(context).chat.supportsLooks ? decorateItem : const ('rename', '이름 변경', Symbols.edit);

Future<void> channelMenu(BuildContext context, Channel channel, {Offset? at}) async {
  final name = _nameItem(context);
  final action = at != null
      ? await macMenu(context, at, [name])
      : await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                ListTile(title: Text(channel.title, style: Theme.of(context).textTheme.titleLarge)),
                ListTile(leading: Icon(name.$3), title: Text(name.$2), onTap: () => Navigator.pop(context, name.$1)),
              ],
            ),
          ),
        );
  if (!context.mounted) return;
  if (action == 'rename') return _rename(context, channel.id, channel.title, space: channel.isForum);
  if (action == 'decorate') return editChannelLook(context, channel.id);
}

class SpaceMenuButton extends StatelessWidget {
  const SpaceMenuButton(this.space, {super.key, this.onArchived});
  final VoidCallback? onArchived;
  final Space space;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: '채널 메뉴',
    icon: const Icon(Symbols.more_horiz),
    onPressed: () => spaceMenu(context, space, onArchived: onArchived),
  );
}

Future<void> spaceMenu(BuildContext context, Space space, {VoidCallback? onArchived, Offset? at}) async {
  if (isMac && at == null) {
    final box = context.findRenderObject()! as RenderBox;
    at = box.localToGlobal(Offset(0, box.size.height));
  }
  final name = _nameItem(context);
  final action = at != null
      ? await macMenu(context, at, [name, ('place', '배치 및 예약', Symbols.tune), ('archive', '삭제', Symbols.delete_outline)])
      : await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                ListTile(title: Text(space.title, style: Theme.of(context).textTheme.titleLarge)),
                ListTile(leading: Icon(name.$3), title: Text(name.$2), onTap: () => Navigator.pop(context, name.$1)),
                ListTile(leading: const Icon(Symbols.tune), title: const Text('배치 및 예약'), onTap: () => Navigator.pop(context, 'place')),
                ListTile(
                  textColor: context.palette.danger,
                  iconColor: context.palette.danger,
                  leading: const Icon(Symbols.delete_outline),
                  title: const Text('삭제'),
                  onTap: () => Navigator.pop(context, 'archive'),
                ),
              ],
            ),
          ),
        );
  if (!context.mounted || action == null) return;
  if (action == 'rename') return _rename(context, space.id, space.title, space: true, revision: space.revision);
  if (action == 'decorate') return editChannelLook(context, space.id);
  if (action == 'place') return editPlacement(context, space);
  final s = readApp(context);
  final forum = space.forum || s.chat.threads(space.id).isNotEmpty;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => ModoriDialog(
      title: Text('‘${space.title}’ 채널을 삭제할까요?'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (forum) ...[
            Text(
              '포럼 전체가 목록에서 사라져요. 글과 대화는 보존됩니다.',
              style: TextStyle(color: context.palette.danger, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
          ],
          Text(forum ? '다시 보려면 ${context.assistant.name}에게 복원을 요청해 주세요.' : '대화 기록은 보존됩니다. 다시 보려면 ${context.assistant.name}에게 복원을 요청해 주세요.'),
        ],
      ),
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
  if (!context.mounted || confirmed != true) return;
  final messenger = ScaffoldMessenger.of(context);
  final error = await s.archiveSpace(space);
  if (error != null) {
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(error)));
  } else if (context.mounted) {
    onArchived?.call();
  }
}

Future<void> editPlacement(BuildContext context, Space space) => isMac
    ? macSheet(context, (_) => _Placement(space))
    : showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _Placement(space));

class _Placement extends ConsumerStatefulWidget {
  const _Placement(this.space);
  final Space space;
  @override
  ConsumerState<_Placement> createState() => _PlacementState();
}

class _PlacementState extends ConsumerState<_Placement> {
  late String place = widget.space.placement;
  late final Json? window = widget.space.schedule;
  late bool enabled = window != null;
  late final days = Set<int>.from(window?['days'] ?? [1, 2, 3, 4, 5]);
  late TimeOfDay start = _time(window?['from'] ?? '09:00');
  late TimeOfDay end = _time(window?['to'] ?? '18:00');
  String? error;
  Future<void> pick(bool from) async {
    final t = await showTimePicker(context: context, initialTime: from ? start : end);
    if (t != null && mounted) {
      setState(() {
        if (from) {
          start = t;
        } else {
          end = t;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(spaceProvider);

    final s = readApp(context);
    final limit = place == 'pinned' && s.boards.spaces.where((x) => x.pinned && x.id != widget.space.id).length >= 3;
    final invalid = enabled && (days.isEmpty || start == end);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.space.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'sidebar', label: Text('사이드바')),
                ButtonSegment(value: 'pinned', label: Text('맨 위에 고정')),
                ButtonSegment(value: 'hidden', label: Text('숨김')),
              ],
              selected: {place},
              onSelectionChanged: (v) => setState(() => place = v.single),
            ),
            if (limit) const Text('고정은 최대 3개예요. 다른 채널의 고정을 먼저 풀어 주세요.'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('노출 예약'),
              subtitle: const Text('한국 시간 기준'),
              value: enabled,
              onChanged: (v) => setState(() => enabled = v),
            ),
            if (enabled) ...[
              Wrap(
                spacing: 4,
                children: [
                  for (int i = 1; i <= 7; i++)
                    FilterChip(
                      showCheckmark: false,
                      label: Text(_days[i - 1]),
                      selected: days.contains(i),
                      onSelected: (v) => setState(() {
                        if (v) {
                          days.add(i);
                        } else {
                          days.remove(i);
                        }
                      }),
                    ),
                ],
              ),
              Wrap(
                spacing: 12,
                children: [
                  TextButton(onPressed: () => pick(true), child: Text('시작  ${_clock(start)}')),
                  TextButton(
                    onPressed: () => pick(false),
                    child: Text('${_clock(start).compareTo(_clock(end)) > 0 ? "다음 날 " : ""}종료  ${_clock(end)}'),
                  ),
                ],
              ),
              if (invalid) const Text('요일을 선택하고 시작과 종료 시각을 다르게 설정해 주세요.'),
            ],
            if (error != null) Text(error!, style: TextStyle(color: context.palette.danger)),
            FilledButton(
              onPressed: limit || invalid || s.boards.spaceBusy
                  ? null
                  : () async {
                      final problem = await s.boards.writeSpace(widget.space, 'place', {
                        'placement': place,
                        'schedule': enabled ? {'days': days.toList()..sort(), 'from': _clock(start), 'to': _clock(end)} : null,
                      });
                      if (!context.mounted) return;
                      if (problem == null) {
                        Navigator.pop(context);
                      } else {
                        setState(() => error = problem);
                      }
                    },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> manageSpaces(BuildContext context, VoidCallback? closeDrawer) {
  Widget builder(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      ref.watch(spaceProvider);
      final s = readApp(context);
      VoidCallback? closeIfSelected(Space space) {
        if (s.tab != AppTab.chat || (s.chat.roomId != space.id && s.chat.room?.forum != space.id)) return null;
        return () {
          if (!context.mounted || ModalRoute.isCurrentOf(context) != true) return;
          Navigator.pop(context);
          closeDrawer?.call();
        };
      }

      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              title: Text('채널 배치', style: Theme.of(context).textTheme.titleLarge),
              trailing: TextButton.icon(
                icon: const Icon(Symbols.add),
                label: const Text('만들기'),
                onPressed: () {
                  Navigator.pop(context);
                  closeDrawer?.call();
                  _requestSpace(context, s);
                },
              ),
            ),
            if (s.boards.spaces.isEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text('${context.assistant.name}에게 원하는 화면을 설명해 주세요.')),
            ArrangeList(
              ids: s.boards.spaces.map((x) => x.id).toList(),
              spaces: true,
              menu: (id, at) {
                final space = s.boards.summary(id)!;
                spaceMenu(context, space, onArchived: closeIfSelected(space), at: at);
              },
              item: (id) {
                final space = s.boards.summary(id)!;
                return ListTile(
                  leading: Icon(space.pinned ? Symbols.push_pin : Symbols.dashboard),
                  title: Text(space.title),
                  subtitle: Text(
                    [
                      if (space.placement == 'hidden') '숨김' else if (space.pinned) '맨 위에 고정' else '사이드바',
                      if (space.schedule case final window?)
                        '${[for (final i in window["days"]) _days[i - 1]].join()} ${window["from"]}–${window["to"]}',
                    ].join(' · '),
                  ),
                  trailing: SpaceMenuButton(space, onArchived: closeIfSelected(space)),
                  onTap: () {
                    Navigator.pop(context);
                    closeDrawer?.call();
                    s.chat.openRoom(space.id);
                  },
                );
              },
            ),
          ],
        ),
      );
    },
  );

  return isMac
      ? macSheet(context, builder)
      : showModalBottomSheet<void>(context: context, useSafeArea: true, isScrollControlled: true, builder: builder);
}

Future<void> _requestSpace(BuildContext context, AppState s) async {
  var description = '';
  var sending = false;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, redraw) => ModoriDialog(
        title: const Text('새 채널 요청'),
        form: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LabeledInput(
              label: '요청 내용',
              child: TextField(
                autofocus: true,
                readOnly: sending,
                minLines: 2,
                maxLines: 6,
                onChanged: (v) => redraw(() => description = v.trim()),
                decoration: const InputDecoration(hintText: '예를 들어, 제주 여행 일정과 준비물 체크리스트를 한눈에 보고 싶어.'),
              ),
            ),
            if (error != null) Text(error!, style: TextStyle(color: context.palette.danger)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(
            onPressed: sending || description.isEmpty
                ? null
                : () async {
                    redraw(() => sending = true);
                    try {
                      await s.chat.conversations!.action('chat', 'send', {'text': '채널 만들어줘. $description'});
                      if (!context.mounted) return;
                      Navigator.pop(context);
                      s.chat.openRoom('chat', conversation: true);
                    } catch (e) {
                      if (context.mounted) {
                        redraw(() {
                          sending = false;
                          error = e.toString();
                        });
                      }
                    }
                  },
            child: DialogActionLabel('${context.assistant.name}에게 보내기', busy: sending),
          ),
        ],
      ),
    ),
  );
}

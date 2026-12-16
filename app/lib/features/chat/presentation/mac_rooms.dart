import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/task_attention.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart';

/// Command-K searches channels, individual forum posts and the tasks screen.
class MacRooms extends ConsumerStatefulWidget {
  const MacRooms({super.key});
  @override
  ConsumerState<MacRooms> createState() => _MacRoomsState();
}

class _MacRoomsState extends ConsumerState<MacRooms> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    ref.watch(chatProvider.select((c) => (c.roomId, c.directory, c.seen)));

    final s = readApp(context);
    final p = context.palette;
    String name(Room r) => switch (r.id) {
      'chat' => s.chat.mainTitle,
      'alerts' => s.assistant.value.alertsTitle,
      _ => r.title,
    };
    final rooms =
        s.chat.rooms
            .where(
              (r) =>
                  s.assistant.value.hasChannel(r.forum ?? r.id) &&
                  (s.assistant.value.unified || r.id != 'design') &&
                  name(r).toLowerCase().contains(query),
            )
            .toList()
          ..sort((a, b) => b.activity.compareTo(a.activity));
    void select(String id) {
      Navigator.pop(context);
      s.chat.openRoom(id, conversation: true);
    }

    // Listed first, but Enter on an empty search still opens the latest room.
    bool findsTasks() => s.assistant.value.tasks && s.assistant.value.tasksTitle.toLowerCase().contains(query);
    final tasks = findsTasks();
    final waiting = waitingTasks(context, ref);
    void openTasks() {
      Navigator.pop(context);
      s.selectTab(AppTab.tasks);
    }

    ListTile row({
      required String title,
      String? subtitle,
      required bool selected,
      bool strong = false,
      Widget? trailing,
      required VoidCallback onTap,
    }) => ListTile(
      minTileHeight: 42,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      titleTextStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: strong || selected ? FontWeight.w600 : FontWeight.w400),
      subtitleTextStyle: Theme.of(context).textTheme.bodySmall,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      selected: selected,
      selectedTileColor: p.selected,
      selectedColor: p.text,
      title: Text(title, overflow: TextOverflow.ellipsis, maxLines: 2),
      subtitle: subtitle == null ? null : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      onTap: onTap,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: TextField(
            autofocus: true,
            decoration: macSearch(context, '방 이름 검색'),
            onChanged: (text) => setState(() => query = text.trim().toLowerCase()),
            onSubmitted: (_) {
              if (query.isNotEmpty && findsTasks()) {
                openTasks();
              } else if (rooms.isNotEmpty) {
                select(rooms.first.id);
              }
            },
          ),
        ),
        Expanded(
          child: rooms.isEmpty && !tasks
              ? MacEmpty(icon: Icons.search_off, title: query.isEmpty ? '표시할 방이 없어요' : '검색 결과가 없어요')
              : ListView.builder(
                  key: const PageStorageKey('mac-rooms'),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: rooms.length + (tasks ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (tasks && i == 0) {
                      return MacRow(
                        secondary: (at) => channelMenu(context, s.assistant.value.tasksId, at: at),
                        child: row(
                          title: s.assistant.value.tasksTitle,
                          selected: s.tab == AppTab.tasks,
                          trailing: waiting == 0
                              ? null
                              : Semantics(
                                  label: waitingTasksLabel(waiting),
                                  child: CircleAvatar(radius: 4, backgroundColor: p.needsInput),
                                ),
                          onTap: openTasks,
                        ),
                      );
                    }
                    final r = rooms[i - (tasks ? 1 : 0)];
                    final parent = s.chat.channels.where((c) => c.id == r.forum).firstOrNull;
                    final count = s.chat.unreadCount(r);
                    return MacRow(
                      secondary: r.forum != null || r.id == 'chat' ? null : (at) => channelMenu(context, r.id, at: at),
                      child: row(
                        title: name(r),
                        subtitle: parent?.title,
                        selected: s.tab == AppTab.chat && s.chat.roomId == r.id,
                        strong: count > 0,
                        trailing: count == 0 ? null : Badge(label: Text('$count'), backgroundColor: p.link),
                        onTap: () => select(r.id),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

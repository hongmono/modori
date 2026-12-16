import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/spaces/presentation/space_settings.dart';

/// Command-K searches both channels and individual forum posts.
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
    final rooms =
        s.chat.rooms
            .where(
              (r) =>
                  s.assistant.value.hasChannel(r.forum ?? r.id) &&
                  (s.assistant.value.unified || (r.id != 'design' && r.id != 'alerts')) &&
                  r.title.toLowerCase().contains(query),
            )
            .toList()
          ..sort((a, b) => b.activity.compareTo(a.activity));
    void select(String id) {
      Navigator.pop(context);
      s.chat.openRoom(id, conversation: true);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: TextField(
            autofocus: true,
            decoration: macSearch(context, '방 이름 검색'),
            onChanged: (text) => setState(() => query = text.trim().toLowerCase()),
            onSubmitted: (_) {
              if (rooms.isNotEmpty) select(rooms.first.id);
            },
          ),
        ),
        Expanded(
          child: rooms.isEmpty
              ? MacEmpty(icon: Icons.search_off, title: query.isEmpty ? '표시할 방이 없어요' : '검색 결과가 없어요')
              : ListView.builder(
                  key: const PageStorageKey('mac-rooms'),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: rooms.length,
                  itemBuilder: (context, i) {
                    final r = rooms[i];
                    final parent = s.chat.channels.where((c) => c.id == r.forum).firstOrNull;
                    final count = s.chat.unreadCount(r);
                    final channel = s.chat.channels.where((c) => c.id == r.id).firstOrNull;
                    return MacRow(
                      secondary: channel == null ? null : (at) => channelMenu(context, channel, at: at),
                      child: ListTile(
                        minTileHeight: 42,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        titleTextStyle: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontWeight: count > 0 || r.id == s.chat.roomId ? FontWeight.w600 : FontWeight.w400),
                        subtitleTextStyle: Theme.of(context).textTheme.bodySmall,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        selected: s.chat.roomId == r.id,
                        selectedTileColor: p.selected,
                        selectedColor: p.text,
                        title: Text(r.title, overflow: TextOverflow.ellipsis, maxLines: 2),
                        subtitle: parent == null ? null : Text(parent.title, maxLines: 1, overflow: TextOverflow.ellipsis),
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

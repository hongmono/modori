import 'package:flutter/material.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';

/// A detail or board represents the room itself. Acknowledge its opening
/// snapshot only. Later replies must become visible in the conversation.
/// A channel's own screen has no conversation to show them in, so it reads
/// whatever arrives while it is on the screen.
void readRoomOnOpen(BuildContext context, String id) {
  final s = readApp(context);
  final room = s.chat.room;
  if (DrawerCover.of(context) || room == null || room.id != id || !s.chat.tracksReads(room) || ModalRoute.isCurrentOf(context) != true) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted || DrawerCover.of(context) || ModalRoute.isCurrentOf(context) != true) return;
    if (s.chat.takeRoomOpen(id) || s.chat.showingForum) s.chat.sawMessage(id, room.lastReply);
  });
}

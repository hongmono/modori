import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/spaces/presentation/spaces.dart';

class ForumList extends StatelessWidget {
  const ForumList({super.key, required this.channel, required this.onMenu});
  final Channel channel;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final s = readApp(context);
    final screen = s.boards.summary(channel.id);
    if (screen != null && s.boards.detail(screen.id)?.screen?['schemaVersion'] == 1) {
      return SpaceBoard(screen, onMenu: onMenu);
    }
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final posts = s.chat.threads(channel.id).toList();
    // The board's own cards are on their way. Its plain list would only flash before them.
    // A board seen before in this session is kept, so only its first visit waits.
    final waiting = screen != null && s.boards.detail(screen.id) == null && s.boards.spaceError == null;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            children: [
              if (!isMac) Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  children: [
                    if (onMenu != null) ...[
                      MenuCircle(onTap: onMenu!),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(channel.title, style: t.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
              if (waiting)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: screen.htmlVersion != null
                        ? const Skeleton(key: ValueKey('html-skeleton'), shape: SkeletonShape.cards, label: '화면 불러오는 중')
                        : Skeleton(
                            key: const ValueKey('forum-skeleton'),
                            shape: s.boards.gridBoard(screen.id) ? SkeletonShape.grid : SkeletonShape.posts,
                            label: '글 불러오는 중',
                          ),
                  ),
                )
              else
              Expanded(
                child: ScrollEdge(child: RefreshIndicator(
                  onRefresh: () => s.chat.syncChat(force: true),
                  child: ListView.builder(
                    key: PageStorageKey('forum-${channel.id}'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    itemCount: 1 + (posts.isEmpty ? 1 : posts.length),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Column(
                          children: [
                            SectionTitle(
                              '글 ${posts.length}개',
                              top: 4,
                              trailing: Text('최근 활동순', style: t.bodySmall!.copyWith(color: p.textMuted)),
                            ),
                            if (s.chat.chatError != null)
                              TextButton.icon(
                                onPressed: () => s.chat.syncChat(force: true),
                                icon: const Icon(Symbols.refresh),
                                label: const Text('목록 다시 불러오기'),
                              ),
                          ],
                        );
                      }
                      if (posts.isEmpty) {
                        return const EmptyNote(icon: Symbols.forum, title: '아직 글이 없어요', body: '새 글이 올라오면 여기에 표시돼요.');
                      }
                      final post = posts[index - 1];
                      final selected = s.chat.roomId == post.id;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SoftCard(
                          raised: selected,
                          child: ListTile(
                            selected: selected,
                            key: ValueKey('post-${post.id}'),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                            title: Text(post.title, style: t.titleMedium!.copyWith(color: selected ? p.link : null), maxLines: 3, overflow: TextOverflow.ellipsis),
                            subtitle: post.tags.isEmpty && !post.typing
                                ? null
                                : Text(
                                    [?post.status, ...post.tags].join(' · '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.bodySmall!.copyWith(color: p.readable(p.accent)),
                                  ),
                            trailing: Badge(
                              isLabelVisible: s.chat.unread(post),
                              backgroundColor: p.accent,
                              child: Icon(Symbols.chevron_right, color: p.textMuted, size: 20),
                            ),
                            onTap: () => s.chat.openRoom(post.id),
                          ),
                        ),
                      );
                    },
                  ),
                )),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

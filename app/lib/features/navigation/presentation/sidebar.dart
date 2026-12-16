import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/library/presentation/library.dart';
import 'package:modori/features/navigation/presentation/arrange_list.dart';
import 'package:modori/features/navigation/presentation/navigation_controller.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/spaces/presentation/space_settings.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';

import 'package:modori/features/navigation/presentation/channel_links.dart';

import 'package:modori/features/settings/presentation/extensions.dart';

List<String> desktopChannels(AppState app) => ['chat', for (final link in channelLinks(app)) link.id];

void openChannel(BuildContext context, String id, {VoidCallback? dismiss}) {
  final app = readApp(context);
  final kind = channelLinks(app).where((link) => link.id == id).firstOrNull?.kind;
  if (kind == 'tasks') {
    app.selectTab(AppTab.tasks);
  } else {
    app.chat.openRoom(id);
  }
  dismiss?.call();
}

void openLibrary(BuildContext context, bool memories, VoidCallback? dismiss) {
  final s = readApp(context);
  final nav = Navigator.of(context);
  final screen = LibraryScreen(api: s.repository as LibraryApi, memories: memories);
  dismiss?.call();
  if (!isMac) s.goHome();
  s.container
      .read(outsideChannelProvider.notifier)
      .show(
        () => isMac
            ? macSheet(nav.context, (_) => screen, width: 720)
            : nav.push<void>(MaterialPageRoute(builder: (_) => DrawerDestination(child: screen))),
      );
}

class Sidebar extends ConsumerWidget {
  const Sidebar({super.key, this.onPicked, this.onDismiss});
  final VoidCallback? onPicked, onDismiss;

  bool get _drawer => onPicked != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(tabProvider);
    ref.watch(spaceProvider);
    ref.watch(chatProvider.select((c) => (c.roomId, c.directory, c.seen)));

    final s = readApp(context);
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final compact = isMac || !_drawer && MediaQuery.sizeOf(context).height < 480;
    final title = t.bodyLarge!.copyWith(fontSize: isMac ? 13.5 : 17, fontWeight: _drawer && !isMac ? FontWeight.w700 : FontWeight.w400);
    final sub = t.bodySmall!.copyWith(color: p.textMuted);

    final api = s.repository;
    Widget library(bool memories) => ListTile(
      contentPadding: EdgeInsets.symmetric(horizontal: isMac ? 10 : 12),
      leading: Icon(memories ? Symbols.auto_stories : Symbols.calendar_month, size: isMac ? 18 : 22),
      title: Text(memories ? '기억 보기' : automationTitle),
      onTap: () => openLibrary(context, memories, onPicked),
    );

    Widget badgedIcon(String id, Widget icon) {
      final unread = s.chat.channelUnreadCount(id);
      return Badge(
        isLabelVisible: unread > 0,
        label: s.repository is OwnerReads ? Text(unread > 99 ? '99+' : '$unread') : null,
        backgroundColor: isMac ? p.link : p.accent,
        child: icon,
      );
    }

    void editAssistant() {
      final nav = Navigator.of(context);
      onPicked?.call();
      s.container
          .read(outsideChannelProvider.notifier)
          .show(
            () => isMac
                ? macSheet(nav.context, (_) => const ProfileEditor(), width: 620)
                : nav.push<void>(MaterialPageRoute(builder: (_) => const ProfileEditor())),
          );
    }

    Widget channel(Channel c, {String? kind}) {
      final active = kind == 'tasks' ? s.tab == AppTab.tasks : s.tab == AppTab.chat && (s.chat.activeChannel?.id ?? s.chat.roomId) == c.id;
      final look = context.assistant.extensionFor(c.id)?['icon'];
      final picture = extensionPicture(look);
      final icon = c.isForum
          ? extensionSymbol(look) ?? Symbols.forum
          : extensionSymbol(look) ?? switch (kind) {
              'tasks' => Symbols.checklist,
              'screen' => Symbols.dashboard,
              'alerts' => Symbols.notifications,
              _ => Symbols.tag,
            };
      final shape = isMac
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
          : StadiumBorder(side: BorderSide(color: active ? p.tabSelectedBorder : Colors.transparent));
      return Material(
        key: ValueKey('channel-${c.id}'),
        color: active ? p.selected : Colors.transparent,
        shape: shape,
        child: ListTile(
          shape: shape,
          dense: compact,
          minTileHeight: isMac
              ? 34
              : compact
              ? 42
              : null,
          minVerticalPadding: compact ? 2 : null,
          leading: badgedIcon(
            c.id,
            c.id == 'chat'
                ? Character.profile(size: isMac ? 24 : 30)
                : picture != null
                ? ExtensionPicture(picture, size: isMac ? 18 : 22)
                : Icon(icon, color: active ? p.accent : p.textMuted, size: isMac ? 18 : 22),
          ),
          minLeadingWidth: isMac ? 18 : 22,
          horizontalTitleGap: isMac ? 9 : 12,
          title: Text(
            c.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: active ? title.copyWith(fontWeight: FontWeight.w700) : title,
          ),
          onTap: () => openChannel(context, c.id, dismiss: onPicked),
          onLongPress: c.id == 'chat' && s.repository is ProfileApi ? editAssistant : null,
        ),
      );
    }

    final links = channelLinks(s);
    final ids = links.map((e) => e.id).toList();
    final byId = {for (final link in links) link.id: link};
    final channels = {for (final c in s.chat.channels) c.id: c};
    final main = Channel('chat', context.assistant.name, isForum: false);
    Widget hint(String id, Widget child) {
      final index = id == 'chat' ? 1 : ids.indexOf(id) + 2;
      return isDesktop && index <= 9 ? Tooltip(message: shortcutHint('이동', '$index'), child: child) : child;
    }

    void manage() {
      if (!context.assistant.unified && s.boards.supportsSpaces) {
        manageSpaces(context, onPicked);
        return;
      }
      final nav = Navigator.of(context);
      onPicked?.call();
      s.container
          .read(outsideChannelProvider.notifier)
          .show(
            () => isMac
                ? macSheet(nav.context, (_) => const ExtensionsScreen(), width: 620)
                : nav.push<void>(MaterialPageRoute(builder: (_) => const DrawerDestination(child: ExtensionsScreen()))),
          );
    }

    Widget entries() => ArrangeList(
      ids: ids,
      spaces: false,
      save: (order) => saveLinks(s, order, links),
      menu: (id, at) {
        final space = s.boards.summary(id);
        if (space != null) {
          spaceMenu(context, space, onArchived: onPicked, at: at);
        } else if (channels[id] != null && !const {'alerts', 'design'}.contains(id)) {
          channelMenu(context, channels[id]!, at: at);
        } else {
          manage();
        }
      },
      item: (id) {
        final link = byId[id]!;
        if (link.kind != 'space') return hint(id, channel(Channel(id, link.title, isForum: link.kind == 'forum'), kind: link.kind));
        final space = s.boards.summary(id);
        return hint(
          id,
          ListTile(
            key: ValueKey('space-$id'),
            shape: isMac ? null : const StadiumBorder(),
            dense: compact,
            selected: s.chat.roomId == id && s.tab == AppTab.chat,
            selectedTileColor: p.selected,
            selectedColor: p.text,
            leading: badgedIcon(
              id,
              Icon(space?.pinned == true ? Symbols.push_pin : Symbols.dashboard, size: isMac ? 18 : 21, color: p.textMuted),
            ),
            title: Text(link.title, style: title, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => openChannel(context, id, dismiss: onPicked),
          ),
        );
      },
    );

    final navigation = <Widget>[
      hint(
        'chat',
        isMac
            ? MacRow(
                secondary: (at) {
                  if (s.repository is ProfileApi) editAssistant();
                },
                child: channel(main),
              )
            : channel(main),
      ),
      if (ids.isNotEmpty || s.boards.supportsSpaces || context.assistant.unified)
        ExpansionTile(
          key: const PageStorageKey('channels-heading'),
          initiallyExpanded: true,
          shape: const Border(),
          collapsedShape: const Border(),
          dense: true,
          tilePadding: EdgeInsets.only(left: isMac ? 10 : 12, right: 6),
          minTileHeight: compact ? 34 : 44,
          iconColor: p.textMuted,
          collapsedIconColor: p.textMuted,
          title: Row(
            children: [
              Expanded(
                child: Text('채널', style: sub.copyWith(fontWeight: FontWeight.w600)),
              ),
              if (s.boards.supportsSpaces || context.assistant.unified)
                IconButton(
                  tooltip: context.assistant.unified ? '채널 관리' : '채널 배치',
                  icon: Icon(Symbols.tune, size: isMac ? 17 : 20),
                  onPressed: manage,
                ),
            ],
          ),
          children: [entries()],
        ),
      if (canOpenAutomations(context.assistant, api)) ...[
        const Divider(height: 22),
        library(false),
        if (context.assistant.library) library(true),
      ],
    ];
    if (isMac) {
      return Material(
        key: const ValueKey('sidebar'),
        color: _drawer ? p.sidebar : Colors.transparent,
        child: FocusTraversalGroup(
          child: ListTileTheme(
            data: ListTileThemeData(
              minTileHeight: 34,
              minLeadingWidth: 18,
              horizontalTitleGap: 9,
              titleTextStyle: t.bodyMedium!.copyWith(fontSize: 13.5),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              selectedColor: p.text,
              selectedTileColor: p.selected,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Column(
              children: [
                MacTitleRow(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        key: const ValueKey('sidebar-menu'),
                        tooltip: '사이드바 숨기기  ⌘B',
                        onPressed: onDismiss ?? onPicked ?? s.settings.toggleSidebar,
                        icon: const Icon(Symbols.dock_to_left, size: 20),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      ...navigation,
                      if (s.chat.chatError != null)
                        TextButton.icon(onPressed: s.chat.syncChat, icon: const Icon(Symbols.refresh), label: const Text('다시 연결')),
                    ],
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: MacRow(
                    child: ListTile(
                      leading: const Icon(Symbols.settings, size: 19),
                      title: const Tooltip(message: '설정  ⌘,', child: Text('설정')),
                      onTap: () {
                        onPicked?.call();
                        showSettings(context);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final top = _drawer
        ? Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Character.profile(size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        productName(View.of(context).platformDispatcher.locale),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleLarge!.copyWith(fontSize: 24, fontWeight: FontWeight.w600),
                      ),
                    ),
                    CloseButton(onPressed: onDismiss ?? onPicked),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: p.line),
              ],
            ),
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: ShapeDecoration(
                color: p.circle,
                shape: StadiumBorder(side: BorderSide(color: p.circle == p.sidebar ? p.line : Colors.transparent)),
                shadows: [BoxShadow(color: p.shadow, blurRadius: 12, offset: const Offset(0, 2))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const ValueKey('sidebar-menu'),
                    tooltip: shortcutHint('사이드바 숨기기', 'B'),
                    onPressed: s.settings.toggleSidebar,
                    icon: const Icon(Symbols.menu),
                  ),
                  if (compact)
                    IconButton(
                      tooltip: shortcutHint('설정', ','),
                      onPressed: () => showSettings(context),
                      icon: const Icon(Symbols.settings),
                    ),
                ],
              ),
            ),
          );

    return Material(
      key: const ValueKey('sidebar'),
      color: p.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(14, (compact ? 4 : 10) + MediaQuery.paddingOf(context).top, 14, compact ? 4 : 16),
              children: [
                top,
                if (!compact) const SizedBox(height: 10),
                if (s.chat.channels.isEmpty && s.chat.chatError != null)
                  TextButton.icon(
                    onPressed: () => s.chat.syncChat(force: true),
                    icon: const Icon(Symbols.refresh),
                    label: const Text('채널 다시 불러오기'),
                  ),
                ...navigation,
              ],
            ),
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: FloatCircle(
                size: 52,
                tooltip: shortcutHint('설정', ','),
                onTap: () {
                  final nav = Navigator.of(context);
                  onPicked?.call();
                  showSettings(nav.context);
                },
                child: const Icon(Symbols.settings),
              ),
            ),
        ],
      ),
    );
  }
}

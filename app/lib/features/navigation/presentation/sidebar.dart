import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/task_attention.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart' show OwnerReads;
import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/library/presentation/library.dart';
import 'package:modori/features/navigation/presentation/arrange_list.dart';
import 'package:modori/features/navigation/presentation/navigation_controller.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/navigation/presentation/sidebar_row.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/spaces/presentation/space_settings.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';

import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/channel_look.dart';

import 'package:modori/features/settings/presentation/extensions.dart';

const _tasks = (id: 'tasks', title: '작업');
const _alerts = 'alerts';

/// In sidebar order, for the number shortcuts.
List<String> desktopChannels(AppState app) => [
  'chat',
  if (app.assistant.value.tasks) _tasks.id,
  if (app.assistant.value.alerts) _alerts,
  for (final link in channelLinks(app)) link.id,
];

void openChannel(BuildContext context, String id, {VoidCallback? dismiss}) {
  final app = readApp(context);
  if (id == _tasks.id && app.assistant.value.tasks) {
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
  isMac
      ? macSheet(nav.context, (_) => screen, width: 720)
      : nav.push<void>(MaterialPageRoute(builder: (_) => DrawerDestination(child: screen)));
}

/// The Mac sidebar floats as one panel inside the window.
const macSidebarRadius = 18.0;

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
    final waiting = waitingTasks(context, ref);
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final compact = isMac || !_drawer && MediaQuery.sizeOf(context).height < 480;
    final sub = t.bodySmall!.copyWith(color: p.textMuted);

    final api = s.repository;
    Widget library(bool memories) => ListTile(
      contentPadding: EdgeInsets.symmetric(horizontal: isMac ? 10 : 12),
      leading: Icon(memories ? Symbols.auto_stories : Symbols.calendar_month, size: isMac ? 18 : 22),
      title: Text(memories ? '기억 보기' : automationTitle),
      onTap: () => openLibrary(context, memories, onPicked),
    );

    void editAssistant() {
      final nav = Navigator.of(context);
      onPicked?.call();
      showProfile(nav.context);
    }

    void mainMenu(Offset? at) {
      final profile = s.repository is ProfileApi;
      if (!s.chat.supportsLooks) {
        if (profile) editAssistant();
        return;
      }
      rowMenu(context, s.chat.mainTitle, at: at, [
        (decorateItem.$2, decorateItem.$3, () => editChannelLook(context, 'chat')),
        if (profile) ('비서 프로필', Symbols.face, editAssistant),
      ]);
    }

    Widget channel(String id, String name, String kind, {VoidCallback? onLongPress}) {
      final main = id == 'chat';
      final active = kind == 'tasks' ? s.tab == AppTab.tasks : s.tab == AppTab.chat && (s.chat.activeChannel?.id ?? s.chat.roomId) == id;
      final icon = s.chat.look(id)?.icon;
      Widget? glyph;
      if (!main || icon != null) {
        glyph = ChannelGlyph(
          icon,
          size: SidebarRow.slot,
          color: active ? p.accent : p.text,
          fallback: defaultGlyph(s, id, kind: kind, size: SidebarRow.slot, color: active ? p.accent : p.textMuted),
        );
        if (icon != null && s.boards.summary(id)?.pinned == true) glyph = PinnedMark(child: glyph);
      }
      return SidebarRow(
        key: ValueKey('${kind == 'space' ? 'space' : 'channel'}-$id'),
        title: name,
        glyph: glyph,
        active: active,
        compact: compact,
        bold: _drawer && !isMac,
        unread: s.chat.channelUnreadCount(id),
        counted: s.repository is OwnerReads,
        trailing: kind == 'tasks' && waiting > 0
            ? Semantics(
                label: waitingTasksLabel(waiting),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: CircleAvatar(key: const ValueKey('task-dot'), radius: 4, backgroundColor: p.needsInput),
                ),
              )
            : null,
        onTap: () => openChannel(context, id, dismiss: onPicked),
        onLongPress: main && !isMac && (s.chat.supportsLooks || s.repository is ProfileApi) ? () => mainMenu(null) : onLongPress,
      );
    }

    final links = channelLinks(s);
    final ids = links.map((e) => e.id).toList();
    final byId = {for (final link in links) link.id: link};
    final channels = {for (final c in s.chat.channels) c.id: c};
    final main = channel('chat', s.chat.mainTitle, 'main');
    final shortcuts = desktopChannels(s);
    Widget hint(String id, Widget child) {
      final index = shortcuts.indexOf(id) + 1;
      return isDesktop && index <= 9 ? Tooltip(message: shortcutHint('이동', '$index'), child: child) : child;
    }

    void manage() {
      if (!context.assistant.unified && s.boards.supportsSpaces) {
        manageSpaces(context, onPicked);
        return;
      }
      final nav = Navigator.of(context);
      onPicked?.call();
      isMac
          ? macSheet(nav.context, (_) => const ExtensionsScreen(), width: 620)
          : nav.push<void>(MaterialPageRoute(builder: (_) => const DrawerDestination(child: ExtensionsScreen())));
    }

    void rowOptions(String id, String title, Offset? at) => s.chat.supportsLooks
        ? rowMenu(context, title, at: at, [
            (decorateItem.$2, decorateItem.$3, () => editChannelLook(context, id)),
            (context.assistant.unified ? '채널 관리' : '채널 배치', Symbols.tune, manage),
          ])
        : manage();

    Widget entries() => ArrangeList(
      ids: ids,
      spaces: false,
      save: (order) => saveLinks(s, order, links),
      menu: (id, at) {
        final space = s.boards.summary(id);
        if (space != null) {
          spaceMenu(context, space, onArchived: onPicked, at: at);
        } else if (channels[id] != null && id != 'design') {
          channelMenu(context, channels[id]!, at: at);
        } else {
          rowOptions(id, byId[id]!.title, at);
        }
      },
      item: (id) {
        final link = byId[id]!;
        return hint(id, channel(id, link.title, link.kind));
      },
    );

    final navigation = <Widget>[
      hint('chat', isMac ? MacRow(secondary: mainMenu, child: main) : main),
      if (context.assistant.tasks)
        () {
          final row = channel(_tasks.id, _tasks.title, 'tasks');
          return hint(_tasks.id, isMac ? MacRow(child: row) : row);
        }(),
      if (context.assistant.alerts)
        () {
          final title = context.assistant.alertsTitle;
          void options([Offset? at]) => rowOptions(_alerts, title, at);
          final row = channel(_alerts, title, 'alerts', onLongPress: isMac ? null : options);
          return hint(_alerts, isMac ? MacRow(secondary: options, child: row) : row);
        }(),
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
        const SizedBox(height: 22),
        library(false),
        if (context.assistant.library) library(true),
      ],
    ];
    if (isMac) {
      return Material(
        key: const ValueKey('sidebar'),
        color: p.sidebar,
        borderRadius: BorderRadius.circular(macSidebarRadius),
        clipBehavior: Clip.antiAlias,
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
                const MacTitleRow(child: SizedBox.shrink()),
                Expanded(
                  child: ScrollEdge(
                    color: p.sidebar,
                    bottom: true,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        ...navigation,
                        if (s.chat.chatError != null)
                          TextButton.icon(onPressed: s.chat.syncChat, icon: const Icon(Symbols.refresh), label: const Text('다시 연결')),
                      ],
                    ),
                  ),
                ),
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
                    const Character.profile(size: 32, still: true),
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
              ],
            ),
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: FloatSurface(
              child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 4),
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
            ),
          );

    return Material(
      key: const ValueKey('sidebar'),
      color: p.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ScrollEdge(
              color: p.sidebar,
              bottom: true,
              extent: 28,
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

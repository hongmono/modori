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
import 'package:modori/features/knowledge/presentation/knowledge.dart';
import 'package:modori/features/library/presentation/library.dart';
import 'package:modori/features/navigation/presentation/arrange_list.dart';
import 'package:modori/features/navigation/presentation/navigation_controller.dart';
import 'package:modori/features/plans/presentation/plans.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/navigation/presentation/sidebar_row.dart';
import 'package:modori/features/settings/presentation/hub_status.dart';
import 'package:modori/features/settings/presentation/server_update.dart';
import 'package:modori/features/settings/presentation/settings.dart';
import 'package:modori/features/settings/presentation/profile.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';

import 'package:modori/features/navigation/presentation/channel_glyph.dart';
import 'package:modori/features/navigation/presentation/channel_links.dart';
import 'package:modori/features/navigation/presentation/channel_look.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart';
import 'package:modori/features/navigation/presentation/channels_screen.dart';

/// In sidebar order, for the number shortcuts.
List<String> desktopChannels(AppState app) => ['chat', for (final link in channelLinks(app)) link.id];

void openChannel(BuildContext context, String id, {VoidCallback? dismiss}) {
  final app = readApp(context);
  if (id == app.assistant.value.tasksId && app.assistant.value.tasks) {
    app.selectTab(AppTab.tasks);
  } else {
    app.chat.openRoom(id);
  }
  dismiss?.call();
}

void openKnowledge(BuildContext context, VoidCallback? dismiss) => _openPages(context, const KnowledgeScreen(), dismiss);
void openPlans(BuildContext context, VoidCallback? dismiss) => _openPages(context, const PlansScreen(), dismiss);

void _openPages(BuildContext context, Widget page, VoidCallback? dismiss) {
  final s = readApp(context);
  final nav = Navigator.of(context);
  dismiss?.call();
  if (!isMac) s.goHome();
  isMac
      ? macSheet(nav.context, (_) => page, width: 620)
      : nav.push<void>(MaterialPageRoute(builder: (_) => DrawerDestination(child: page)));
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

    final api = s.repository;
    Widget library(bool memories) => ListTile(
      contentPadding: EdgeInsets.symmetric(horizontal: isMac ? 10 : 12),
      leading: Icon(memories ? Symbols.auto_stories : Symbols.calendar_month, size: isMac ? 18 : 22),
      title: Text(memories ? '기억 보기' : automationTitle),
      onTap: () => openLibrary(context, memories, onPicked),
    );

    final knows = canOpenKnowledge(context.assistant, api), plans = canOpenPlans(context.assistant, api);
    Widget counted(String id, String title, IconData icon, int count, String what, VoidCallback open) => ListTile(
      key: ValueKey('sidebar-$id'),
      contentPadding: EdgeInsets.symmetric(horizontal: isMac ? 10 : 12),
      leading: Badge(
        isLabelVisible: count > 0,
        label: Text('$count', semanticsLabel: '$what $count개'),
        backgroundColor: isMac ? p.link : p.accent,
        offset: Offset(isMac ? 4 : 7, -8),
        child: Icon(icon, size: isMac ? 18 : 22),
      ),
      title: Text(title),
      onTap: open,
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
        ('꾸미기', Symbols.palette, () => editChannelLook(context, 'chat')),
        if (profile) ('비서 프로필', Symbols.face, editAssistant),
      ]);
    }

    Widget channel(ChannelLink link, {Widget? handle}) {
      final (:id, owner: _, :kind, :title) = link;
      final main = id == 'chat';
      final active = kind == 'tasks' ? s.tab == AppTab.tasks : s.tab == AppTab.chat && (s.chat.activeChannel?.id ?? s.chat.roomId) == id;
      return SidebarRow(
        key: ValueKey('${kind == 'space' ? 'space' : 'channel'}-$id'),
        title: title,
        glyph: main && s.chat.look(id)?.icon == null
            ? null
            : channelGlyph(s, link, size: SidebarRow.slot, color: active ? p.accent : p.text, fallback: active ? p.accent : p.textMuted),
        active: active,
        compact: compact,
        bold: _drawer && !isMac,
        unread: s.chat.channelUnreadCount(id),
        counted: s.repository is OwnerReads,
        trailing:
            handle ??
            (kind == 'tasks' && waiting > 0
                ? Semantics(
                    label: waitingTasksLabel(waiting),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: CircleAvatar(key: const ValueKey('task-dot'), radius: 4, backgroundColor: p.needsInput),
                    ),
                  )
                : null),
        onTap: handle != null ? null : () => openChannel(context, id, dismiss: onPicked),
        onLongPress: main && !isMac && (s.chat.supportsLooks || s.repository is ProfileApi) ? () => mainMenu(null) : null,
      );
    }

    final links = channelLinks(s);
    final main = channel((id: 'chat', owner: '', kind: 'main', title: s.chat.mainTitle));
    final shortcuts = desktopChannels(s);
    Widget hint(String id, Widget child) {
      final index = shortcuts.indexOf(id) + 1;
      return isDesktop && index <= 9 ? Tooltip(message: shortcutHint('이동', '$index'), child: child) : child;
    }

    void manage() {
      final nav = Navigator.of(context);
      onPicked?.call();
      isMac
          ? macSheet(nav.context, (_) => const ChannelsScreen(), width: 620)
          : nav.push<void>(MaterialPageRoute(builder: (_) => const DrawerDestination(child: ChannelsScreen())));
    }

    final update = ref.watch(serverUpdateProvider.select((v) => v.notify));
    final buttons = <_FooterButton>[
      (id: 'settings', tooltip: shortcutHint('설정', ','), icon: Symbols.settings, dot: false, open: showSettings),
      if (api is MachineApi) (id: 'hub', tooltip: '허브 상태', icon: Symbols.dns, dot: update, open: showHubStatus),
      if (api is QuotaApi && context.assistant.supports('usage'))
        (id: 'usage', tooltip: 'AI 남은 사용량', icon: Symbols.bar_chart, dot: false, open: showUsage),
    ];
    void open(_FooterButton button) {
      final nav = Navigator.of(context);
      onPicked?.call();
      button.open(nav.context);
    }

    Widget circles(double size) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        for (final button in buttons)
          _dotted(
            context,
            button,
            inset: size * .2 - 4,
            child: FloatCircle(
              key: ValueKey('sidebar-${button.id}'),
              size: size,
              tooltip: button.tooltip,
              onTap: () => open(button),
              child: Icon(button.icon),
            ),
          ),
      ],
    );

    final navigation = <Widget>[
      hint('chat', isMac ? MacRow(secondary: mainMenu, child: main) : main),
      if (links.isNotEmpty || s.boards.supportsSpaces || context.assistant.unified)
        _Channels(
          links: links,
          compact: compact,
          onManage: s.boards.supportsSpaces || context.assistant.unified ? manage : null,
          item: (link, handle) => hint(link.id, channel(link, handle: handle)),
        ),
      if (canOpenAutomations(context.assistant, api)) ...[
        const SizedBox(height: 22),
        library(false),
        if (context.assistant.library && !knows) library(true),
      ],
      if (plans || knows) ...[
        if (!canOpenAutomations(context.assistant, api)) const SizedBox(height: 22),
        if (plans)
          counted('plans', plansTitle, Symbols.event_available, context.assistant.today!, '오늘 할 일', () => openPlans(context, onPicked)),
        if (knows)
          counted(
            'knowledge',
            knowledgeTitle,
            Symbols.person_book,
            context.assistant.waiting!,
            '확인할 기억',
            () => openKnowledge(context, onPicked),
          ),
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
                  child: Row(
                    spacing: 2,
                    children: [
                      for (final button in buttons)
                        _dotted(
                          context,
                          button,
                          inset: 5,
                          child: IconButton(
                            key: ValueKey('sidebar-${button.id}'),
                            tooltip: button.tooltip,
                            onPressed: () => open(button),
                            icon: Icon(button.icon, size: 19),
                          ),
                        ),
                    ],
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
        // The menu button stays at the screen's top left, so the docked column
        // keeps only the room for that row. A short window has no settings
        // button at the bottom; it takes that place instead.
        : compact
        ? Align(
            alignment: Alignment.centerLeft,
            child: circles(46),
          )
        : const SizedBox(height: 46);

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
              child: circles(52),
            ),
        ],
      ),
    );
  }
}

/// One of the round buttons at the end of the sidebar.
typedef _FooterButton = ({String id, String tooltip, IconData icon, bool dot, Future<void> Function(BuildContext) open});

/// A dot at the top right of a button that has something new.
Widget _dotted(BuildContext context, _FooterButton button, {required double inset, required Widget child}) => !button.dot
    ? child
    : Stack(
        children: [
          child,
          Positioned(
            top: inset,
            right: inset,
            child: Semantics(
              label: '새 버전 있음',
              child: IgnorePointer(
                child: CircleAvatar(key: ValueKey('sidebar-${button.id}-dot'), radius: 4, backgroundColor: context.palette.accent),
              ),
            ),
          ),
        ],
      );

/// The heading with its rows. The menu's 순서 바꾸기 adds a handle to each row.
class _Channels extends StatefulWidget {
  const _Channels({required this.links, required this.compact, required this.onManage, required this.item});
  final List<ChannelLink> links;
  final bool compact;
  final VoidCallback? onManage;
  final Widget Function(ChannelLink link, Widget? handle) item;
  @override
  State<_Channels> createState() => _ChannelsState();
}

class _ChannelsState extends State<_Channels> {
  bool arranging = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final byId = {for (final link in widget.links) link.id: link};
    return ExpansionTile(
      key: const PageStorageKey('channels-heading'),
      initiallyExpanded: true,
      shape: const Border(),
      collapsedShape: const Border(),
      dense: true,
      tilePadding: EdgeInsets.only(left: isMac ? 10 : 12, right: 6),
      minTileHeight: widget.compact ? 34 : 44,
      iconColor: p.textMuted,
      collapsedIconColor: p.textMuted,
      title: Row(
        children: [
          Expanded(
            child: Text('채널', style: Theme.of(context).textTheme.bodySmall!.copyWith(color: p.textMuted, fontWeight: FontWeight.w600)),
          ),
          if (arranging)
            TextButton(onPressed: () => setState(() => arranging = false), child: const Text('완료'))
          else if (widget.onManage != null)
            IconButton(
              tooltip: '채널 관리',
              icon: Icon(Symbols.tune, size: isMac ? 17 : 20),
              onPressed: widget.onManage,
            ),
        ],
      ),
      children: [
        ArrangeList(
          ids: byId.keys.toList(),
          arranging: arranging,
          save: (order) => saveChannelOrder(readApp(context), {for (final id in order) byId[id]!.owner}.toList()),
          menu: (id, at) => channelMenu(context, id, at: at, onArrange: () => setState(() => arranging = true)),
          item: (id, handle) => widget.item(byId[id]!, handle),
        ),
      ],
    );
  }
}

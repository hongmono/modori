import 'package:modori/features/chat/presentation/character.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'sidebar.dart' show desktopChannels, openChannel;

import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/overview_controller.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/approvals/presentation/approvals.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/chat/presentation/forum.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';
import 'package:modori/features/chat/presentation/share_inbox.dart';
import 'package:modori/features/navigation/presentation/navigation_controller.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/screens/channel_screen.dart';
import 'package:modori/features/spaces/presentation/post_detail.dart';
import 'package:modori/features/spaces/presentation/space_settings.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';
import 'package:modori/features/spaces/presentation/spaces.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/tasks/presentation/tasks.dart';

const _tabs = [
  (AppTab.chat, Symbols.chat_bubble, '채팅'),
  (AppTab.tasks, Symbols.checklist, '작업'),
  (AppTab.approvals, Symbols.approval, '승인'),
];

List<(AppTab, IconData, String)> _visibleTabs(Assistant profile) => [
  _tabs.first,
  if (profile.tasks) _tabs[1],
  if (profile.approvals) _tabs[2],
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  // One bucket above every layout, so a list keeps its scroll offset when fold/unfold moves it.
  final _bucket = PageStorageBucket();
  final _drawer = GlobalKey<RevealDrawerState>();

  final _inbox = ShareInbox();
  static const _desktop = MethodChannel('modori/desktop');
  AppState? _macState;
  bool _fullScreen = false;

  void _toggleSidebar() => _drawer.currentState?.toggle();

  void _reveal() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _drawer.currentState?.closeDrawer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isMac) return;
    final s = readApp(context);
    if (s == _macState) return;
    _macState?.revealRoom = null;
    _macState = s;
    s.revealRoom = _reveal;
    _desktop.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'fullScreen') {
        setState(() => _fullScreen = call.arguments == true);
      } else {
        _perform(call.method);
      }
    });
  }

  KeyEventResult _key(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keys.isAltPressed || keys.isShiftPressed || keys.isMetaPressed != isMac || keys.isControlPressed == isMac) {
      return KeyEventResult.ignored;
    }
    final action =
        {
          LogicalKeyboardKey.comma: 'settings',
          LogicalKeyboardKey.keyB: 'toggleSidebar',
          LogicalKeyboardKey.keyK: 'rooms',
          LogicalKeyboardKey.keyU: 'attach',
          LogicalKeyboardKey.keyR: 'refresh',
          LogicalKeyboardKey.slash: 'commands',
          LogicalKeyboardKey.arrowUp: 'top',
          LogicalKeyboardKey.arrowDown: 'bottom',
        }[key] ??
        (RegExp(r'^[1-9]$').hasMatch(key.keyLabel) ? 'channel${key.keyLabel}' : null);
    if (action == null || !_perform(action)) return KeyEventResult.ignored;
    return KeyEventResult.handled;
  }

  bool _perform(String action) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    final focus = FocusManager.instance.primaryFocus?.context;
    final editor = focus?.findAncestorStateOfType<EditableTextState>();
    if (editor != null && !editor.widget.controller.value.composing.isCollapsed) return false;
    final s = readApp(context);
    switch (action) {
      case 'settings':
        _reveal();
        showSettings(context);
      case 'toggleSidebar':
        _toggleSidebar();
      case 'rooms':
        _reveal();
        showDialog<void>(
          context: context,
          builder: (_) => const Dialog(
            insetPadding: EdgeInsets.fromLTRB(18, 50, 18, 18),
            child: SizedBox(width: 420, height: 460, child: MacRooms()),
          ),
        );
      case 'refresh':
        s.refresh();
      case 'compose':
        _reveal();
        s.chat.openRoom('chat', conversation: true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) s.compose.value++;
        });
      case 'top':
      case 'bottom':
        if (s.tab != AppTab.chat || s.chat.showingForum) return false;
        s.jumpChat?.call(action == 'top');
      case 'attach':
      case 'commands':
        if (s.tab != AppTab.chat || s.chat.showingForum || (action == 'commands' && !s.atHome)) return false;
        s.composerShortcut?.call(action == 'attach');
      default:
        if (!action.startsWith('channel')) return false;
        final index = int.tryParse(action.substring(7));
        final ids = desktopChannels(s);
        if (index == null || index < 1 || index > ids.length) return false;
        _reveal();
        openChannel(context, ids[index - 1]);
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    if (isDesktop) FocusManager.instance.addEarlyKeyEventHandler(_key);
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _inbox.start(readApp(context), (error) {
          if (!mounted) return;
          if (error != null) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
            return;
          }
          Navigator.of(context).popUntil((route) => route.isFirst);
          _drawer.currentState?.closeDrawer();
        });
      });
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    if (_macState != null) {
      _macState!.revealRoom = null;
      _desktop.setMethodCallHandler(null);
    }
    if (Platform.isAndroid) _inbox.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(foregroundProvider);
    ref.watch(tabProvider);
    ref.watch(settingsProvider.select((s) => s.sidebarOpen));
    ref.watch(spaceProvider);
    ref.watch(chatProvider.select((c) => (c.roomId, c.directory, c.seen)));
    ref.watch(taskProvider.select((w) => w.selectedTaskId));
    ref.watch(overviewProvider.select((o) => o.dashboard?.counts["needsInput"]));

    final s = readApp(context);
    final showTabs = _visibleTabs(context.assistant).length > 1 && s.inHomeChannel && ref.watch(outsideChannelProvider) == 0;
    final layout = WindowLayout.of(MediaQuery.sizeOf(context));
    final p = context.palette;
    // Read above the Scaffold: it strips the keyboard inset from what its body sees.
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final useDrawer =
        layout.phone ||
        !isMac &&
            (s.tab == AppTab.chat && s.boards.currentSpace != null && !s.chat.showingForum && !layout.lowHeight && !layout.splitDetail);
    final VoidCallback? openMenu = !useDrawer && s.settings.sidebarOpen ? null : () => _drawer.currentState?.open();
    // Keyed by tab only: a fold/unfold must not replay the transition or rebuild what fold_test protects.
    final content = PageStorage(
      bucket: _bucket,
      child: AnimatedSwitcher(
        key: const ValueKey('channel-content'),
        duration: Motion.of(context, const Duration(milliseconds: 180)),
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        layoutBuilder: (current, previous) => Stack(
          fit: StackFit.expand,
          children: [
            for (final pane in [...previous, ?current])
              ExcludeSemantics(
                key: pane.key,
                excluding: pane != current,
                child: IgnorePointer(
                  ignoring: pane != current,
                  child: ExcludeFocus(excluding: pane != current, child: pane),
                ),
              ),
          ],
        ),
        child: KeyedSubtree(key: ValueKey(s.tab), child: _content(s, layout, isMac ? null : openMenu)),
      ),
    );

    if (isMac) {
      return MacTraversal(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: RevealDrawer(
            key: _drawer,
            modal: useDrawer,
            docked: s.settings.sidebarOpen,
            width: layout.macSidebarWidth,
            toggleDock: s.settings.toggleSidebar,
            child: Column(
              children: [
                _MacToolbar(state: s, showTabs: showTabs, fullScreen: _fullScreen, onMenu: openMenu == null ? null : _toggleSidebar),
                Expanded(
                  key: const ValueKey('mac-workspace'),
                  child: FocusTraversalGroup(child: content),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final pane = LayoutBuilder(
      builder: (_, pane) => Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, body) => BottomTabInset(height: (pane.maxHeight - body.maxHeight).clamp(0, pane.maxHeight), child: content),
            ),
          ),
          if (showTabs && layout.bottomTabs)
            _KeyboardHides(
              hidden: keyboardUp,
              child: _TabBar(state: s, compact: layout.lowHeight),
            ),
        ],
      ),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    // The status bar stays on top of the panes; its icons take the colour that reads on our background.
    return _RootBack(
      drawer: _drawer,
      keyboardUp: keyboardUp,
      atHome: s.atHome,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: p.background,
        ),
        child: Scaffold(
          body: RevealDrawer(
            key: _drawer,
            modal: useDrawer,
            docked: s.settings.sidebarOpen,
            width: layout.sidebarWidth,
            swipeEnabled: switch (s.tab) {
              AppTab.chat => s.chat.room?.forum == null && !(s.boards.currentSpace != null && s.boards.spaceChat),
              AppTab.tasks => s.workState.selectedTaskId == null,
              AppTab.approvals => true,
            },
            toggleDock: s.settings.toggleSidebar,
            child: SafeArea(
              top: false,
              child: Stack(
                children: [
                  Row(
                    children: [
                      Expanded(key: const ValueKey('workspace'), child: pane),
                      if (showTabs && !layout.bottomTabs) _Rail(state: s),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(AppState s, WindowLayout layout, VoidCallback? openMenu) {
    // The editor must stay mounted for an Android picker returning a file.
    final resting = !TickerMode.valuesOf(context).enabled;
    if (resting && s.tab != AppTab.chat) return const SizedBox.shrink();
    switch (s.tab) {
      case AppTab.chat:
        final id = s.chat.roomId;
        final title = s.assistant.value.screenTitle(id);
        if (title != null && s.repository is ScreensApi) {
          if (resting) return const SizedBox.shrink();
          return ChannelScreen(
            key: ValueKey(id),
            id: id,
            title: title,
            api: s.repository as ScreensApi,
            server: s.serverUrl,
            revision: s.screenRevision,
            onMenu: openMenu,
          );
        }
        final space = s.boards.currentSpace;
        if (space != null && !s.chat.showingForum) {
          if (resting) return const SizedBox.shrink();
          return SpacePane(space, key: ValueKey(space.id), layout: layout, onMenu: openMenu);
        }
        final channel = s.chat.activeChannel;
        final split = layout.splitDetail && s.chat.room?.forum != null;
        final parent = s.chat.room?.forum;
        final doc = parent == null ? null : s.boards.detail(parent);
        final post = doc == null ? null : s.boards.postFor(doc, s.chat.roomId);
        final hasDetail = doc?.screen?['detail'] != null && post?['detail'] != null;
        if (resting && (s.chat.showingForum || hasDetail && !s.boards.spaceChat)) return const SizedBox.shrink();
        Widget pane = hasDetail && !s.boards.spaceChat
            ? PostDetail(doc!, post!, key: ValueKey(s.chat.roomId), layout: layout)
            : ChatScreen(
                key: ValueKey(s.chat.roomId),
                layout: layout,
                onMenu: split ? null : openMenu,
                onBoard: hasDetail ? () => s.boards.showSpaceChat(false) : null,
              );
        if (channel != null && channel.isForum) {
          final list = ForumList(channel: channel, onMenu: openMenu);
          if (s.chat.showingForum) {
            pane = list;
          } else if (split) {
            pane = Row(
              children: [
                SizedBox(width: 300, child: RepaintBoundary(child: list)),
                VerticalDivider(width: 1, color: context.palette.line),
                Expanded(key: const ValueKey('workspace'), child: pane),
              ],
            );
          }
        }
        return pane;
      default:
        return Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: _pane(s, layout, openMenu),
        );
    }
  }

  Widget _pane(AppState s, WindowLayout layout, VoidCallback? openMenu) {
    final edge = layout.edge;
    switch (s.tab) {
      case AppTab.chat:
        throw StateError('the chat handles the status bar itself');
      case AppTab.approvals:
        return ApprovalsScreen(edge: edge, onMenu: openMenu);
      case AppTab.tasks:
        return TaskWorkspace(edge: edge, onMenu: openMenu, layout: layout);
    }
  }
}

Widget _tabButton(
  BuildContext context,
  AppState state,
  AppTab tab,
  IconData icon, {
  String? label,
  double size = 44,
  bool fillSelected = true,
}) {
  final p = context.palette;
  final t = Theme.of(context).textTheme;
  final on = state.tab == tab;
  final d = Motion.of(context, Motion.standard);
  final waiting = tab == AppTab.tasks && (state.dashboard?.counts['needsInput'] ?? 0) > 0;
  return Semantics(
    selected: on,
    label: label == null ? _tabs[tab.index].$3 : null,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const StadiumBorder(),
        key: ValueKey('tab-${tab.name}'),
        onTap: () => state.selectTab(tab),
        child: SizedBox(
          width: label == null ? size : null,
          height: size,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: waiting,
                backgroundColor: p.needsInput,
                smallSize: 8,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: on && fillSelected ? 1 : 0),
                  duration: d,
                  builder: (_, fill, _) => Icon(icon, size: 24, fill: fill, color: p.text),
                ),
              ),
              if (label != null)
                AnimatedDefaultTextStyle(
                  duration: d,
                  style: t.labelSmall!.copyWith(fontWeight: on ? FontWeight.w700 : FontWeight.w400, color: p.text),
                  child: Text(label),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _MacToolbar extends StatelessWidget {
  const _MacToolbar({required this.state, required this.showTabs, required this.fullScreen, required this.onMenu});
  final bool showTabs, fullScreen;
  final VoidCallback? onMenu;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final count = state.chat.channelUnreadCount('alerts');
    final tabs = !showTabs
        ? const SizedBox.shrink()
        : CupertinoSlidingSegmentedControl<AppTab>(
            key: const ValueKey('mac-channel-tabs'),
            groupValue: state.tab,
            backgroundColor: p.selected,
            thumbColor: p.circle,
            onValueChanged: (tab) {
              if (tab != null) state.selectTab(tab);
            },
            children: {
              for (final (tab, _, label) in _visibleTabs(context.assistant))
                tab: Padding(
                  key: ValueKey('tab-${tab.name}'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  child: Badge(
                    isLabelVisible: tab == AppTab.tasks && (state.dashboard?.counts['needsInput'] ?? 0) > 0,
                    backgroundColor: p.needsInput,
                    offset: const Offset(4, 0),
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelLarge!
                          .copyWith(color: p.text, fontWeight: tab == state.tab ? FontWeight.w700 : FontWeight.w400),
                    ),
                  ),
                ),
            },
          );
    final channel = state.chat.activeChannel;
    final space = state.boards.summary(state.chat.room?.forum ?? state.chat.roomId);
    final title = state.chat.roomId == 'chat'
        ? context.assistant.name
        : state.assistant.value.screenTitle(state.chat.roomId) ??
              channel?.title ??
              space?.title ??
              state.chat.room?.title ??
              context.assistant.name;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: MacTitleRow(
        child: Padding(
          // Account for the five-point inset of the content surface.
          padding: const EdgeInsets.only(right: 12, bottom: 10),
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < (onMenu == null ? 460 : 560);
              final showChatSwitch =
                  space != null &&
                  !space.forum &&
                  state.chat.room?.forum == null &&
                  !WindowLayout.macSplitSpace(box.maxWidth + 12, MediaQuery.sizeOf(context).height);
              return Row(
                children: [
                  SizedBox(
                    width: onMenu == null
                        ? 16
                        : fullScreen
                        ? 4
                        : 80,
                  ),
                  if (onMenu != null)
                    IconButton(
                      key: const ValueKey('mac-open-sidebar'),
                      tooltip: '사이드바 보기  ⌘B',
                      onPressed: onMenu,
                      icon: const Icon(Symbols.dock_to_left, size: 20),
                    ),
                  if (state.atHome && box.maxWidth > (onMenu == null ? 320 : 435)) const CharacterHeader(size: 34),
                  if (!showTabs || !compact)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: onMenu == null ? 0 : 8),
                        child: IgnorePointer(
                          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                        ),
                      ),
                    ),
                  if (showTabs) ...[
                    if (!compact) ...[
                      tabs,
                      const Spacer(),
                    ] else
                      Expanded(
                        child: Center(
                          child: FittedBox(fit: BoxFit.scaleDown, child: tabs),
                        ),
                      ),
                    if (context.assistant.hasChannel('alerts'))
                      IconButton(
                        tooltip: '알림',
                        onPressed: () => state.chat.openRoom('alerts'),
                        icon: Badge(
                          isLabelVisible: count > 0,
                          backgroundColor: p.link,
                          label: Text(count > 99 ? '99+' : '$count'),
                          child: const Icon(Symbols.notifications),
                        ),
                      ),
                  ] else if (state.chat.alerts)
                    IconButton(tooltip: '대화로', onPressed: state.chat.backToParent, icon: const Icon(Symbols.close)),
                  if (space != null) ...[
                    if (showChatSwitch)
                      IconButton(
                        tooltip: state.boards.spaceChat ? '화면으로' : '채널 대화',
                        icon: Icon(state.boards.spaceChat ? Symbols.dashboard : Symbols.chat_bubble),
                        onPressed: () => state.boards.showSpaceChat(!state.boards.spaceChat),
                      ),
                    if (!space.attached || space.forum || space.htmlVersion != null) SpaceMenuButton(space),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

Widget _pin(BuildContext context, AppState s, Space space, int index, {double size = 44, bool rail = false, bool compact = false}) {
  final p = context.palette;
  return Tooltip(
    message: space.title,
    child: InkWell(
      key: ValueKey('pin-${space.id}'),
      customBorder: const StadiumBorder(),
      onTap: () => s.chat.openRoom(space.id),
      child: SizedBox(
        width: rail ? size : null,
        height: size,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon([Symbols.dashboard, Symbols.grid_view, Symbols.widgets][index], size: 22, color: p.text),
            if (!compact) Text(space.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    ),
  );
}

// A single scope stays mounted above outgoing and incoming tab animations.
// Keep the IME and drawer ahead of route navigation, including hardware keyboards.
class _RootBack extends StatefulWidget {
  const _RootBack({required this.drawer, required this.atHome, required this.keyboardUp, required this.child});
  final GlobalKey<RevealDrawerState> drawer;
  final bool atHome, keyboardUp;
  final Widget child;
  @override
  State<_RootBack> createState() => _RootBackState();
}

class _RootBackState extends State<_RootBack> {
  bool _editing = false;
  void _focusChanged() {
    final focus = FocusManager.instance.primaryFocus?.context;
    final editing = focus?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (_editing != editing && mounted) setState(() => _editing = editing);
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.atHome && !widget.keyboardUp && !_editing,
    onPopInvokedWithResult: (popped, _) {
      if (popped || widget.drawer.currentState?.covering == true) return;
      if (widget.keyboardUp || _editing) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else if (!widget.atHome) {
        readApp(context).goHome();
      }
    },
    child: widget.child,
  );
}

Widget _highlight(Palette p) => DecoratedBox(
  decoration: ShapeDecoration(
    color: p.tabSelected,
    shape: StadiumBorder(side: BorderSide(color: p.tabSelectedBorder, width: 1.5)),
  ),
);

BoxDecoration _pillDecoration(Palette p, {bool translucent = false}) => BoxDecoration(
  color: translucent ? p.circle.withValues(alpha: 0.64) : p.circle,
  borderRadius: BorderRadius.circular(999),
  border: Border.all(color: p.line),
  boxShadow: [BoxShadow(color: p.shadow, blurRadius: 16, offset: const Offset(0, 4))],
);

// Phones and unfolded portrait centre the tabs under the active pane.
class _TabBar extends StatelessWidget {
  const _TabBar({required this.state, required this.compact});
  final AppState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pins = state.boards.pins;
    final h = compact ? 50.0 : 58.0;
    return Padding(
      key: const ValueKey('tabbar'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Container(
              width: _visibleTabs(context.assistant).length * 100.0 + pins.length * 76.0,
              height: h,
              padding: const EdgeInsets.all(4),
              decoration: _pillDecoration(p, translucent: true),
              child: SlidingHighlight(
                count: _visibleTabs(context.assistant).length + pins.length,
                selected: _visibleTabs(context.assistant).indexWhere((item) => item.$1 == state.tab),
                highlight: _highlight(p),
                child: Row(
                  children: [
                    for (final (tab, icon, label) in _visibleTabs(context.assistant))
                      Expanded(
                        child: _tabButton(context, state, tab, icon, label: compact ? null : label, size: h - 8),
                      ),
                    for (final (i, pin) in pins.indexed)
                      Expanded(
                        child: _pin(context, state, pin, i, size: h - 8, compact: compact),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Wide landscape keeps the same tabs on the right.
class _Rail extends StatelessWidget {
  const _Rail({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pins = state.boards.pins;
    return SizedBox(
      key: const ValueKey('rail'),
      width: 72,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Container(
                width: 52,
                padding: const EdgeInsets.all(4),
                decoration: _pillDecoration(p),
                child: SlidingHighlight(
                  axis: Axis.vertical,
                  count: _visibleTabs(context.assistant).length + pins.length,
                  selected: _visibleTabs(context.assistant).indexWhere((item) => item.$1 == state.tab),
                  highlight: Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: _highlight(p)),
                  child: Column(
                    children: [
                      for (final (tab, icon, _) in _visibleTabs(context.assistant))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: _tabButton(context, state, tab, icon, fillSelected: false),
                        ),
                      for (final (i, pin) in pins.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: _pin(context, state, pin, i, rail: true, compact: true),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
            ],
          ),
        ),
      ),
    );
  }
}

// While the keyboard is up the tab bar slides down and fades out, so the field sits right
// on the keyboard; it slides back when the keyboard goes. Follows the keyboard, not focus, so a
// hardware keyboard or a dismissed IME brings the tabs straight back.
class _KeyboardHides extends StatelessWidget {
  const _KeyboardHides({required this.hidden, required this.child});
  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      excluding: hidden,
      child: IgnorePointer(
        ignoring: hidden,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: hidden ? 0 : 1),
          duration: Motion.of(context, const Duration(milliseconds: 220)),
          curve: Motion.move,
          child: child,
          builder: (_, shown, child) => ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: shown,
              child: Opacity(
                opacity: shown,
                child: Transform.translate(offset: Offset(0, (1 - shown) * 28), child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

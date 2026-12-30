import 'package:modori/features/call/presentation/call_controller.dart';
import 'package:modori/features/call/presentation/call_screen.dart';
import 'package:modori/features/chat/presentation/assistant_face.dart';
import 'package:modori/features/settings/presentation/settings.dart';

import 'profile_panel.dart';
import 'sidebar.dart' show desktopChannels, openChannel;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';
import 'package:modori/features/chat/presentation/chat.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/chat/presentation/forum.dart';
import 'package:modori/features/chat/presentation/mac_rooms.dart';
import 'package:modori/features/chat/presentation/share_inbox.dart';
import 'package:modori/features/navigation/presentation/navigation_controller.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';
import 'package:modori/features/screens/channel_screen.dart';
import 'package:modori/features/spaces/presentation/post_detail.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';
import 'package:modori/features/spaces/presentation/spaces.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/tasks/presentation/tasks.dart';
import 'package:modori/features/tasks/presentation/tasks_panel.dart';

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

  /// The call covers the phone's screen. On the Mac it takes the place of the conversation.
  Route<void>? _callRoute;
  bool _callShown = false;
  late final CallController _call = readApp(context).call;

  void _callChanged() {
    final shown = _call.shown;
    if (shown == _callShown) return;
    if (isMac) return setState(() => _callShown = shown);
    _callShown = shown;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (shown) {
      FocusManager.instance.primaryFocus?.unfocus();
      final route = _callRoute = MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const Material(child: CallScreen()));
      navigator.push(route).then((_) {
        if (_callRoute == route) _callRoute = null;
        if (_callRoute == null) _call.hide();
      });
    } else if (_callRoute case final route?) {
      _callRoute = null;
      // Something opened on top of the call stays where it is.
      route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
    }
  }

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
      if (!mounted) return false;
      if (call.method == 'fullScreen') {
        MacWindow.fullScreen.value = call.arguments == true;
        return true;
      }
      if (call.method == 'refocusComposer') {
        if (ModalRoute.of(context)?.isCurrent != true) return false;
        return readApp(context).focusComposer?.call(force: true) == true;
      }
      return _perform(call.method);
    });
  }

  KeyEventResult _key(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (isMac &&
        keys.isAltPressed &&
        key == LogicalKeyboardKey.keyB &&
        keys.isMetaPressed &&
        !keys.isShiftPressed &&
        !keys.isControlPressed) {
      return _perform('toggleProfilePanel') ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (keys.isAltPressed || keys.isShiftPressed || !keys.isMetaPressed || keys.isControlPressed) {
      return KeyEventResult.ignored;
    }
    final action =
        {
          LogicalKeyboardKey.comma: 'settings',
          LogicalKeyboardKey.keyB: 'toggleSidebar',
          LogicalKeyboardKey.keyK: 'rooms',
          LogicalKeyboardKey.keyL: 'focusComposer',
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
    if (const {'compose', 'focusComposer', 'attach', 'commands', 'top', 'bottom'}.contains(action)) _call.hide();
    switch (action) {
      case 'settings':
        _reveal();
        showSettings(context);
      case 'toggleSidebar':
        _toggleSidebar();
      case 'toggleProfilePanel':
        if (!_panelAvailable(s, WindowLayout.of(MediaQuery.sizeOf(context)))) return false;
        s.settings.showProfilePanel(!(s.settings.profilePanel || s.settings.tasksPanel));
      case 'rooms':
        _reveal();
        openDialog<void>(
          context: context,
          builder: (_) => ValueListenableBuilder<bool>(
            valueListenable: MacWindow.fullScreen,
            builder: (_, fullScreen, child) =>
                Dialog(insetPadding: MacWindow.dialogInset(fullScreen, horizontal: 18, bottom: 18), child: child),
            child: const SizedBox(width: 420, height: 460, child: MacRooms()),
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
      case 'focusComposer':
        if (s.focusComposer?.call() == true) {
          _drawer.currentState?.closeDrawer();
          return true;
        }
        if (_isReadOnlyChat(s)) return false;
        _reveal();
        s.chat.openRoom('chat', conversation: true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (s.focusComposer?.call() != true) s.compose.value++;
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

  /// The conversation's way to the work that was handed over, or null where it has none.
  TasksEntry? _tasks;

  /// Only conversations have a panel. Spaces, forums, pages and tasks need the width.
  /// Uses the sidebar's target, so both sides start moving together.
  bool _panelAvailable(AppState s, WindowLayout layout) {
    if (!isMac || !_conversation(s, layout)) return false;
    final sidebar = !layout.phone && s.settings.sidebarOpen ? layout.macSidebarWidth + 1 : 5;
    return MediaQuery.sizeOf(context).width - 5 - sidebar >= profilePanelMinSurface;
  }

  /// The handed-over work has its own panel where the conversation keeps a
  /// comfortable width beside it. A phone, or a window without the room, opens a sheet.
  bool _tasksRoom(AppState s, WindowLayout layout) {
    if (layout.phone) return false;
    final sidebar = isMac
        ? (s.settings.sidebarOpen ? layout.macSidebarWidth + 1 : 5)
        : (s.settings.sidebarOpen ? layout.sidebarWidth : 0);
    return MediaQuery.sizeOf(context).width - sidebar - tasksPanelWidth - 8 >= 560;
  }

  bool _conversation(AppState s, WindowLayout layout) {
    if (layout.lowHeight || s.tab != AppTab.chat || s.chat.showingForum || s.boards.currentSpace != null) return false;
    if (s.chat.room?.forum != null || s.chat.activeChannel?.isForum == true) return false;
    return s.assistant.value.screenTitle(s.chat.roomId) == null;
  }

  bool _isReadOnlyChat(AppState s) {
    if (s.tab != AppTab.chat || s.chat.writable) return false;
    if (s.assistant.value.screenTitle(s.chat.roomId) != null && s.repository is ScreensApi) return false;
    if (s.boards.currentSpace != null && !s.chat.showingForum) return false;
    if (s.chat.showingForum) return false;
    final parent = s.chat.room?.forum;
    final doc = parent == null ? null : s.boards.detail(parent);
    final post = doc == null ? null : s.boards.postFor(doc, s.chat.roomId);
    final hasDetail = doc?.screen?['detail'] != null && post?['detail'] != null;
    return !(hasDetail && !s.boards.spaceChat);
  }

  @override
  void initState() {
    super.initState();
    _call
      ..addListener(_callChanged)
      ..notice = (text) {
        if (mounted) showNotice(context, text);
      };
    if (isMac) FocusManager.instance.addEarlyKeyEventHandler(_key);
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _inbox.start(readApp(context), (error) {
          if (!mounted) return;
          if (error != null) {
            showNotice(context, error);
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
    _call
      ..removeListener(_callChanged)
      ..notice = null;
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    if (_macState != null) {
      _macState!.revealRoom = null;
      _desktop.setMethodCallHandler(null);
      MacWindow.fullScreen.value = false;
    }
    if (Platform.isAndroid) _inbox.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(foregroundProvider);
    ref.watch(tabProvider);
    ref.watch(settingsProvider.select((s) => (s.sidebarOpen, s.profilePanel, s.tasksPanel)));
    ref.watch(spaceProvider);
    ref.watch(chatProvider.select((c) => (c.roomId, c.directory, c.seen)));
    ref.watch(taskProvider.select((w) => w.selectedTaskId));
    // Whoever goes elsewhere in the sidebar leaves the call screen, not the call.
    if (isMac) ref.listen(chatProvider.select((c) => c.roomId), (_, _) => _call.hide());
    if (isMac) ref.listen(tabProvider, (_, _) => _call.hide());
    final petOut = ref.watch(petOutProvider);

    final s = readApp(context);
    final layout = WindowLayout.of(MediaQuery.sizeOf(context));
    final available = _panelAvailable(s, layout);
    // Where it fits, the Mac shows the work under the assistant's face, however it was opened.
    final panel = available && (s.settings.profilePanel || s.settings.tasksPanel);
    final tasksOn = s.assistant.value.tasks && _conversation(s, layout);
    final room = tasksOn && _tasksRoom(s, layout);
    final dock = room && s.settings.tasksPanel && !available;
    _tasks = !tasksOn
        ? null
        : TasksEntry(
            docked: room,
            open: dock || panel,
            onTap: () => available
                ? s.settings.showProfilePanel(!panel)
                : room
                ? s.settings.showTasksPanel(!dock)
                : openTasksSheet(context),
          );
    // Read above the Scaffold: it strips the keyboard inset from what its body sees.
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final useDrawer =
        layout.phone ||
        !isMac &&
            (s.tab == AppTab.chat && s.boards.currentSpace != null && !s.chat.showingForum && !layout.lowHeight && !layout.splitDetail);
    // One menu button at the screen's top left opens and closes the sidebar in every layout.
    void openMenu() => _toggleSidebar();
    // Keyed by tab only: a fold/unfold must not replay the transition or rebuild what fold_test protects.
    final content = PageStorage(
      bucket: _bucket,
      child: AnimatedSwitcher(
        key: const ValueKey('channel-content'),
        duration: Motion.of(context, Motion.quick),
        switchInCurve: Motion.move,
        switchOutCurve: Motion.move,
        layoutBuilder: paneStack,
        child: KeyedSubtree(key: ValueKey(s.tab), child: _content(s, layout, isMac ? null : openMenu)),
      ),
    );

    if (isMac) {
      return FaceScope(
        compact: layout.lowHeight,
        // Out on the desktop it needs no room here either.
        panel: panel || petOut,
        child: MacTraversal(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: ValueListenableBuilder<bool>(
              valueListenable: MacWindow.fullScreen,
              builder: (_, fullScreen, child) => RevealDrawer(
                key: _drawer,
                modal: useDrawer,
                docked: s.settings.sidebarOpen,
                fullScreen: fullScreen,
                width: layout.macSidebarWidth,
                toggleDock: s.settings.toggleSidebar,
                child: child!,
              ),
              child: _CallOver(
                shown: _callShown,
                child: MacProfileDock(
                call: s.atHome && context.assistant.call && s.call.available,
                available: available,
                open: panel,
                home: s.atHome,
                away: petOut,
                tasks: tasksOn,
                onToggle: () => s.settings.showProfilePanel(!panel),
                // The panel's own button opens the same work.
                toolbar: (reserve) => _MacToolbar(state: s, reserve: reserve, tasks: available ? null : _tasks, away: petOut),
                child: _MacMotionBody(
                  child: TasksDock(
                    open: dock,
                    listed: dock || panel && tasksOn,
                    child: FocusTraversalGroup(child: content),
                  ),
                ),
              ),
              ),
            ),
          ),
        ),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    // The status bar stays on top of the panes; its icons take the colour that reads on our background.
    return _RootBack(
      drawer: _drawer,
      keyboardUp: keyboardUp,
      atHome: s.atHome,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          // The conversation runs on behind the navigation, which adds no band of its own.
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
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
            },
            toggleDock: s.settings.toggleSidebar,
            // Each pane keeps clear of the top and bottom edge itself.
            child: SafeArea(
              top: false,
              bottom: false,
              child: FaceScope(
                compact: keyboardUp || layout.lowHeight,
                panel: false,
                child: KeyedSubtree(
                  key: const ValueKey('workspace'),
                  child: TasksDock(open: dock, child: content),
                ),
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
        final forum = s.chat.room?.forum;
        // The thread of a piece of work lies behind the assistant's conversation.
        final work = s.chat.room?.state != null;
        return PlaceSwitcher(id: id, group: work ? 'chat' : forum ?? id, detail: work || forum != null, child: _place(s, layout, openMenu, resting));
      default:
        return SafeArea(child: _pane(s, layout, openMenu));
    }
  }

  Widget _place(AppState s, WindowLayout layout, VoidCallback? openMenu, bool resting) {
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
            tasks: _tasks,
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
            Expanded(key: const ValueKey('workspace'), child: pane),
          ],
        );
      }
    }
    return pane;
  }

  Widget _pane(AppState s, WindowLayout layout, VoidCallback? openMenu) {
    final edge = layout.edge;
    switch (s.tab) {
      case AppTab.chat:
        throw StateError('the chat handles the status bar itself');
      case AppTab.tasks:
        return TaskWorkspace(edge: edge, onMenu: openMenu, layout: layout);
    }
  }
}

/// The Mac's call screen over the conversation, which stays as it was below.
class _CallOver extends StatelessWidget {
  const _CallOver({required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeFocus(
        excluding: shown,
        child: ExcludeSemantics(excluding: shown, child: child),
      ),
      AnimatedSwitcher(
        duration: Motion.of(context, Motion.standard),
        switchInCurve: Motion.enter,
        child: shown ? const CallScreen() : null,
      ),
    ],
  );
}

class _MacMotionBody extends StatelessWidget {
  const _MacMotionBody({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MacSidebarMotion.maybeOf(context, MacSidebarAspect.body)?.stableBodyWidth;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width ?? double.infinity),
        child: child,
      ),
    );
  }
}

class _MacToolbar extends StatelessWidget {
  const _MacToolbar({required this.state, required this.reserve, required this.away, this.tasks});

  /// The assistant is out on the desktop.
  final bool away;
  final AppState state;
  final TasksEntry? tasks;

  /// Space for the panel toggle drawn over the trailing end.
  final double reserve;

  @override
  Widget build(BuildContext context) {
    final headerLeading = MacSidebarMotion.maybeOf(context, MacSidebarAspect.header)?.headerLeading ?? 16.0;
    final channel = state.chat.activeChannel;
    final space = state.boards.summary(state.chat.room?.forum ?? state.chat.roomId);
    // The assistant's own conversation shows its face instead of a name, while the face is here.
    final title = state.tab == AppTab.tasks
        ? context.assistant.tasksTitle
        : state.chat.roomId == 'chat'
        ? (away ? context.assistant.name : '')
        : state.chat.room?.state != null
        ? '' // Its own header names it.
        : state.chat.alerts
        ? context.assistant.alertsTitle
        : state.assistant.value.screenTitle(state.chat.roomId) ??
              channel?.title ??
              space?.title ??
              state.chat.room?.title ??
              context.assistant.name;
    return MacTitleRow(
        child: Padding(
          // Account for the five-point inset of the content surface.
          padding: EdgeInsets.only(right: 12 + reserve, bottom: 10),
          child: LayoutBuilder(
            builder: (context, box) {
              final showChatSwitch =
                  space != null &&
                  !space.forum &&
                  state.chat.room?.forum == null &&
                  !WindowLayout.macSplitSpace(box.maxWidth + 12, MediaQuery.sizeOf(context).height);
              return MacFloatButtons(child: Row(
                spacing: 4,
                children: [
                  SizedBox(width: headerLeading - 4),
                  Expanded(
                    child: IgnorePointer(
                      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                    ),
                  ),
                  if (space != null) ...[
                    if (showChatSwitch)
                      IconButton(
                        tooltip: state.boards.spaceChat ? '화면으로' : '채널 대화',
                        icon: Icon(state.boards.spaceChat ? Symbols.dashboard : Symbols.chat_bubble),
                        onPressed: () => state.boards.showSpaceChat(!state.boards.spaceChat),
                      ),
                    if (!space.attached || space.forum || space.htmlVersion != null) ChannelMenuButton(space.id),
                  ],
                  if (tasks case final tasks?) TasksButton(open: tasks.open, onTap: tasks.onTap),
                ],
              ));
            },
          ),
        ),
    );
  }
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

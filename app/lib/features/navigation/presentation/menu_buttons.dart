import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/sheet_page.dart';
import 'package:modori/features/knowledge/presentation/knowledge.dart';
import 'package:modori/features/plans/presentation/plans.dart';
import 'package:modori/features/screens/channel_screen.dart';
import 'package:modori/features/settings/presentation/hub_status.dart';
import 'package:modori/features/settings/presentation/settings.dart';

/// One of the buttons at the end of the sidebar. [mark] says what its dot means.
typedef MenuButton = ({String id, String tooltip, IconData icon, String? mark, Future<void> Function(BuildContext) open});

const newHubVersion = '새 버전 있음';

/// Settings, then what the owner asked for. Each opens over the conversation.
List<MenuButton> menuButtons(AppState app, Assistant assistant, {required bool update}) {
  final api = app.repository;
  final chosen = <MenuButton>[
    for (final button in assistant.buttons)
      ?switch (button) {
        (id: 'hub', title: _, icon: _) when api is MachineApi => (
          id: 'hub',
          tooltip: hubStatusTitle,
          icon: Symbols.dns,
          mark: update ? newHubVersion : null,
          open: showHubStatus,
        ),
        (id: 'usage', title: _, icon: _) when canShowUsage(assistant, api) => (
          id: 'usage',
          tooltip: usageTitle,
          icon: Symbols.bar_chart,
          mark: null,
          open: showUsage,
        ),
        (id: 'plans', title: _, icon: _) when canOpenPlans(assistant, api) => (
          id: 'plans',
          tooltip: plansTitle,
          icon: Symbols.event_available,
          mark: assistant.today == 0 ? null : '오늘 할 일 ${assistant.today}개',
          open: (context) => _window(context, const PlansScreen()),
        ),
        (id: 'knowledge', title: _, icon: _) when canOpenKnowledge(assistant, api) => (
          id: 'knowledge',
          tooltip: knowledgeTitle,
          icon: Symbols.person_book,
          mark: assistant.waiting == 0 ? null : '확인할 기억 ${assistant.waiting}개',
          open: (context) => _window(context, const KnowledgeScreen()),
        ),
        (:final id, title: final title?, :final icon) when api is ScreensApi => (
          id: id,
          tooltip: title,
          icon: extensionSymbol(icon) ?? Symbols.dashboard,
          mark: null,
          open: (context) => _window(context, _screen(app, id, title)),
        ),
        _ => null,
      },
  ];
  return [
    (
      id: 'settings',
      tooltip: shortcutHint('설정', ','),
      icon: Symbols.settings,
      mark: update && !chosen.any((b) => b.id == 'hub') ? newHubVersion : null,
      open: showSettings,
    ),
    ...chosen,
  ];
}

Widget _screen(AppState app, String id, String title) => SheetPages(
  child: SheetPage(
    title: title,
    child: ChannelScreen(id: id, title: title, api: app.repository as ScreensApi, server: app.serverUrl, revision: app.screenRevision),
  ),
);

Future<void> _window(BuildContext context, Widget page) => isMac
    ? macSheet(context, (_) => page, width: 620)
    : showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: Motion.sheet(context),
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: sheetGround(context),
        builder: (_) => FractionallySizedBox(heightFactor: 0.94, child: _Pages(page)),
      );

/// Pages opened from the first one stay in the same sheet, and back goes through them.
class _Pages extends StatefulWidget {
  const _Pages(this.first);
  final Widget first;
  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    onPopWithResult: (_) => _navigator.currentState!.maybePop(),
    child: Navigator(key: _navigator, onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => widget.first)),
  );
}

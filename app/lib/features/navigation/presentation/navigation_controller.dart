import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the main pane shows while the assistant channel is selected.
enum AppTab { chat, tasks }

final tabProvider = NotifierProvider<NavigationController, AppTab>(NavigationController.new);

class NavigationController extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.chat;
  void select(AppTab tab) => state = tab;
}

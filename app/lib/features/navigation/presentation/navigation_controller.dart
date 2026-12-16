import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppTab { chat, tasks, approvals }

final tabProvider = NotifierProvider<NavigationController, AppTab>(NavigationController.new);

class NavigationController extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.chat;
  void select(AppTab tab) => state = tab;
}

// Library pages and the settings sheet are outside the channel. Count them
// so replacing one from its drawer never reveals the tabs between routes.
final outsideChannelProvider = NotifierProvider<OutsideChannel, int>(OutsideChannel.new);

class OutsideChannel extends Notifier<int> {
  @override
  int build() => 0;

  Future<void> show(Future<void> Function() present) async {
    state++;
    try {
      await present();
    } finally {
      if (ref.mounted) state--;
    }
  }
}

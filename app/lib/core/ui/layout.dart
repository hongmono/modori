import 'package:flutter/widgets.dart';

// Window size in dp decides the layout, never the device model.
// Below 700dp use the phone chrome. Wider windows keep the sidebar even in short cover landscape.
// Tabs sit below the content on phones and in portrait, and on the right in wide landscape.
// From 1100dp the task list and its detail sit side by side. 700 rather than Material's 600 because
// some unfolded phones are roughly 650dp wide and still need the phone chrome.
enum WindowWidth { compact, medium, expanded, large }

@immutable
class WindowLayout {
  const WindowLayout(this.width, this.lowHeight, this.portrait);

  factory WindowLayout.of(Size size) {
    final w = size.width;
    final width = w < 700
        ? WindowWidth.compact
        : w < 840
            ? WindowWidth.medium
            : w < 1100
                ? WindowWidth.expanded
                : WindowWidth.large;
    return WindowLayout(width, size.height < 480, size.height > w);
  }

  final WindowWidth width;
  final bool lowHeight;
  final bool portrait;

  bool get phone => width == WindowWidth.compact;
  bool get bottomTabs => phone || portrait;
  bool get sidebar => !phone;
  bool get splitDetail => width == WindowWidth.large;
  double get sidebarWidth => width == WindowWidth.medium ? 248 : 300;
  // Both the toolbar toggle and SpacePane use the width after the sidebar.
  static bool macSplitSpace(double paneWidth, double height) => paneWidth >= 760 && height >= 480;

  double get macSidebarWidth => switch (width) {
    WindowWidth.compact || WindowWidth.medium => 200,
    WindowWidth.expanded => 218,
    WindowWidth.large => 236,
  };
  double get edge => phone ? 16 : 32;

  String describe() => '${width.name}${lowHeight ? ' · 낮은 높이' : ''}';
}

/// Actual height occupied by the tabs, including the keyboard slide animation.
class BottomTabInset extends InheritedWidget {
  const BottomTabInset({super.key, required this.height, required super.child});
  final double height;
  static double of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<BottomTabInset>()?.height ?? 0;
  @override
  bool updateShouldNotify(BottomTabInset oldWidget) => height != oldWidget.height;
}

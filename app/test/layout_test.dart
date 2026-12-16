import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/ui/layout.dart';

void main() {
  test('window classes follow the window width', () {
    WindowLayout l(double w, double h) => WindowLayout.of(Size(w, h));
    expect(l(410, 920).phone, isTrue);
    expect(l(699, 900).width, WindowWidth.compact);
    expect(l(700, 900).width, WindowWidth.medium);
    expect(l(760, 900).sidebarWidth, 248);
    expect(l(840, 900).sidebarWidth, 300);
    expect(l(1100, 900).splitDetail, isTrue);
    expect(l(660, 400).bottomTabs, isTrue);
    expect(l(700, 900).bottomTabs, isTrue);
    expect(l(880, 880).bottomTabs, isFalse);
    expect(l(1100, 1300).bottomTabs, isTrue);
    final low = l(920, 410);
    expect([low.lowHeight, low.sidebar, low.splitDetail], [true, true, false], reason: 'keep the sidebar on the short cover-landscape window');
  });
}

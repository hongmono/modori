import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/presentation/command_list.dart';

class CommandBar extends StatefulWidget {
  const CommandBar({
    super.key,
    required this.builder,
    required this.api,
    required this.commands,
    required this.focus,
    required this.latest,
    required this.onSelect,
  });
  final Widget Function(Widget? chip) builder;
  final CommandApi api;
  final CommandList commands;
  final FocusNode focus;
  final int? latest;
  final void Function(ChatCommand, bool fromChip) onSelect;

  @override
  State<CommandBar> createState() => CommandBarState();
}

class CommandBarState extends State<CommandBar> with SingleTickerProviderStateMixin {
  final _overlay = OverlayPortalController();
  final _scroll = ScrollController();
  EngineStatus? _engine;
  Timer? _retry;
  int _generation = 0, _request = 0;
  List<(String?, ChatCommand)> _items = const [];
  bool _settings = false, _loading = false, _failed = false;
  int _index = 0;
  SlashWord? _query;

  /// The word whose list could not be read. Every further letter would ask again.
  int? _unread;

  // It leaves the way it came and keeps what it shows until it is gone.
  late final AnimationController _motion;
  late final _shown = CurvedAnimation(parent: _motion, curve: Motion.enter, reverseCurve: Motion.enter.flipped);
  bool _open = false;
  final _list = FocusNode(debugLabel: 'command list');
  double _row = 54, _heading = 26;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this, duration: Motion.paced(Motion.standard), reverseDuration: Motion.paced(Motion.quick))
      ..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && !_open && _overlay.isShowing) _overlay.hide();
      });
    widget.focus.addListener(_focusChanged);
    _refresh();
  }

  @override
  void didUpdateWidget(CommandBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.api != oldWidget.api || widget.latest != oldWidget.latest) _refresh();
  }

  Future<void> _refresh() async {
    final id = ++_request;
    try {
      final status = await widget.api.engine();
      if (mounted && _request == id) setState(() => _engine = status);
    } catch (_) {
      // Keep the last known status during a transient disconnect.
    }
  }

  // Sending is optimistic. Let the engine actually apply the setting before
  // updating the label. Incoming chat replies also refresh it via latest.
  void settingSent() {
    _retry?.cancel();
    _retry = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick == 4) timer.cancel();
      _refresh();
    });
  }

  void _focusChanged() {
    if (!widget.focus.hasPrimaryFocus || _settings) close();
  }

  @override
  void dispose() {
    _retry?.cancel();
    widget.focus.removeListener(_focusChanged);
    _scroll.dispose();
    _list.dispose();
    _shown.dispose();
    _motion.dispose();
    super.dispose();
  }

  void close() {
    _generation++;
    if (!_open) return;
    _open = false;
    if (Motion.of(context, Motion.quick) == Duration.zero) {
      _motion.value = 0;
      if (_overlay.isShowing) _overlay.hide();
    } else {
      _motion.reverse();
      setState(() {});
    }
  }

  /// Follows the text and the caret. Only [typed] text opens the list.
  void updateQuery(TextEditingValue value, {bool typed = true}) {
    if (!typed && (!_open || _settings)) return;
    final selection = value.selection;
    final next = widget.focus.hasPrimaryFocus && (!selection.isValid || selection.isCollapsed)
        ? slashWord(value.text, selection.extentOffset)
        : null;
    if (next?.start != _unread) _unread = null;
    if (next == null) return close();
    final known = _known;
    // Within a sentence a word that names nothing is just a word.
    if (!next.alone || next.spaced) {
      if (_unread != null || known != null && _find(known, next).isEmpty) return close();
    }
    final same = next == _query;
    _query = next;
    if (!_open || _settings) {
      _show(false);
    } else if (!same) {
      setState(_filter);
    }
  }

  List<ChatCommand>? get _known {
    final hidden = context.assistant.hiddenCommands;
    return widget.commands.all?.where((item) => !hidden.contains(item.command)).toList();
  }

  Future<void> _show(bool settings) async {
    final id = ++_generation;
    // The owner may have chosen another AI in Settings since it was read.
    if (settings) unawaited(_refresh());
    _settings = settings;
    _open = true;
    _failed = false;
    // What was read before is shown at once and replaced when it has changed.
    _loading = widget.commands.all == null;
    _overlay.show();
    // Another field may hold the focus. The keys belong to the list now.
    if (settings && !widget.focus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open && _settings && !widget.focus.hasFocus) _list.requestFocus();
      });
    }
    if (Motion.of(context, Motion.standard) == Duration.zero) {
      _motion.value = 1;
    } else {
      _motion.forward();
    }
    setState(_filter);
    try {
      final result = await widget.commands.load(widget.api);
      if (!mounted || id != _generation) return;
      if (result.isEmpty) return close();
    } catch (_) {
      if (!mounted || id != _generation) return;
      _failed = widget.commands.all == null;
      if (_failed) _unread = _query?.start;
    }
    _loading = false;
    final chosen = _items.elementAtOrNull(_index)?.$2.command;
    setState(_filter);
    final query = _query;
    if (!settings && _items.isEmpty && query != null && (!query.alone || query.spaced)) return close();
    final index = _items.indexWhere((item) => item.$2.command == chosen);
    if (index > 0) _index = index;
  }

  /// With the heading of their group, when there is nothing to search for.
  List<(String?, ChatCommand)> _find(List<ChatCommand> all, SlashWord query) {
    // Only a draft that is nothing but a command may offer one that is sent at once.
    if (query.spaced) {
      return [
        for (final c in all)
          if (c.terminal && c.command.substring(1).toLowerCase().startsWith(query.query)) (null, c),
      ];
    }
    final offered = all.where((c) => query.alone || !c.terminal);
    if (query.query.isEmpty) {
      final recent = widget.commands.recent(offered);
      return [
        for (final c in recent) ('최근', c),
        ..._grouped(offered.where((c) => !recent.contains(c))),
      ];
    }
    final ranks = <List<ChatCommand>>[[], [], []];
    for (final c in offered) {
      if (c.rank(query.query) case final rank?) ranks[rank].add(c);
    }
    return [for (final c in ranks.expand((r) => r)) (null, c)];
  }

  static List<(String?, ChatCommand)> _grouped(Iterable<ChatCommand> commands) {
    final groups = <String, List<(String?, ChatCommand)>>{};
    for (final c in commands) {
      (groups[c.group] ??= []).add((c.group, c));
    }
    return [for (final group in groups.values) ...group];
  }

  void _filter() {
    final all = _known, query = _query;
    _items = all == null
        ? const []
        : _settings
        ? _grouped(all.where((c) => c.setting))
        : query == null
        ? const []
        : _find(all, query);
    _index = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _select(int index) {
    if (!_open || index >= _items.length) return;
    close();
    widget.onSelect(_items[index].$2, _settings);
  }

  bool _startsGroup(int i) => _items[i].$1 != null && (i == 0 || _items[i - 1].$1 != _items[i].$1);
  double _start(int index) {
    double y = 0;
    for (int i = 0; i < index; i++) {
      y += _row + (_startsGroup(i) ? _heading : 0);
    }
    return y;
  }

  bool handleKey(KeyEvent event) {
    if (!_open) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      close();
      return true;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed || keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) return false;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (_loading) return true;
      if (_items.isEmpty) return false;
      if (event is KeyDownEvent) _select(_index);
      return true;
    }
    if (_items.isEmpty || (key != LogicalKeyboardKey.arrowDown && key != LogicalKeyboardKey.arrowUp)) return false;
    setState(() => _index = (_index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)) % _items.length);
    if (_scroll.hasClients) {
      final p = _scroll.position;
      final top = _start(_index);
      final bottom = _start(_index + 1);
      final offset = math.max(bottom - p.viewportDimension, math.min(p.pixels, top));
      _scroll.jumpTo(offset.clamp(0.0, p.maxScrollExtent));
    }
    return true;
  }

  Widget _popup(BuildContext context, OverlayChildLayoutInfo info) {
    final anchor = MatrixUtils.transformPoint(info.childPaintTransform, Offset.zero);
    final p = context.palette;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    _row = math.max(54, 44 * scale + 10);
    _heading = math.max(26, 18 * scale + 8);
    final room = anchor.dy - MediaQuery.viewPaddingOf(context).top - (anchor.dy > 320 ? 68 : 16);
    if (room <= 0 || !room.isFinite) return const SizedBox.shrink();
    final height = math.min(math.min(room, 364.0), _items.isEmpty ? 54.0 : _start(_items.length) + 10);
    final list = Material(
      key: const ValueKey('command-popup'),
      elevation: p.floatShadow.isEmpty ? 0 : 12,
      shadowColor: p.shadow,
      color: p.raised,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(18),
      // The rows are in their final place at once, next to the composer. Only the edge above them moves.
      child: OverflowBox(
        alignment: Alignment.bottomCenter,
        minHeight: height,
        maxHeight: height,
        child: _items.isEmpty
            ? Center(
                child: Text(
                  _loading
                      ? '명령 불러오는 중…'
                      : _failed
                      ? '명령을 불러오지 못했어요'
                      : '일치하는 명령이 없어요',
                  style: TextStyle(color: p.textMuted),
                ),
              )
            : ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                itemCount: _items.length,
                itemBuilder: (context, i) => _tile(context, i),
              ),
      ),
    );
    return Stack(
      children: [
        Positioned(
          left: anchor.dx,
          bottom: info.overlaySize.height - anchor.dy + 7,
          width: info.childSize.width,
          child: IgnorePointer(
            ignoring: !_open,
            // Every text field is inside TextFieldTapRegion. Only the composer keeps the list open.
            child: TapRegion(
              groupId: widget.focus,
              onTapOutside: (_) => close(),
              child: TextFieldTapRegion(
                child: Focus(
                  focusNode: _list,
                  canRequestFocus: _open,
                  descendantsAreFocusable: false,
                  onKeyEvent: (_, event) => event is! KeyUpEvent && handleKey(event) ? KeyEventResult.handled : KeyEventResult.ignored,
                  child: AnimatedBuilder(
                    animation: _shown,
                    builder: (_, child) => Transform.translate(offset: Offset(0, 12 * (1 - _shown.value)), child: child),
                    child: FadeTransition(
                      opacity: _shown,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: height),
                        duration: Motion.of(context, Motion.quick),
                        curve: Motion.enter,
                        builder: (_, height, child) => SizedBox(height: math.min(height, room), child: child),
                        child: list,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, int i) {
    final (group, c) = _items[i];
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_startsGroup(i))
          SizedBox(
            height: _heading,
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  group!,
                  style: TextStyle(color: p.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        Semantics(
          selected: i == _index,
          button: true,
          child: Ink(
            height: _row,
            decoration: BoxDecoration(color: i == _index ? p.selected : null, borderRadius: BorderRadius.circular(12)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _select(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: p.text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            c.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, height: 1.3, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: c.terminal ? '바로 보내기' : '입력창에 넣기',
                      child: Icon(
                        c.terminal ? Icons.arrow_upward_rounded : Icons.north_west_rounded,
                        size: 17,
                        color: i == _index ? p.link : p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = _engine?.label ?? '';
    final fallback = _engine?.fallback;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _overlay,
      overlayChildBuilder: _popup,
      child: widget.builder(
        label.isEmpty
            ? null
            : Tooltip(
                message: shortcutHint(fallback == null ? "모델과 생각 수준" : "현재 응답 모델 $fallback", "/"),
                child: Material(
                  color: p.selected,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    key: const ValueKey('engine-chip'),
                    canRequestFocus: false,
                    customBorder: const StadiumBorder(),
                    onTap: () {
                      if (_open && _settings) return close();
                      _show(true);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (fallback != null) ...[
                            DecoratedBox(
                              key: const ValueKey('engine-fallback'),
                              decoration: BoxDecoration(color: p.link, shape: BoxShape.circle),
                              child: const SizedBox.square(dimension: 6),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, height: 1.2, color: p.textMuted, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

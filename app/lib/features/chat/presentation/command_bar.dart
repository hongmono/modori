import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/features/chat/domain/commands.dart';

class CommandBar extends StatefulWidget {
  const CommandBar({
    super.key,
    required this.builder,
    required this.api,
    required this.focus,
    required this.latest,
    required this.onSelect,
  });
  final Widget Function(Widget? chip) builder;
  final CommandApi api;
  final FocusNode focus;
  final int? latest;
  final void Function(ChatCommand, bool fromChip) onSelect;

  @override
  State<CommandBar> createState() => CommandBarState();
}

class CommandBarState extends State<CommandBar> {
  final _overlay = OverlayPortalController();
  final _scroll = ScrollController();
  EngineStatus? _engine;
  Timer? _retry;
  int _generation = 0, _request = 0;
  List<ChatCommand> _all = const [], _items = const [];
  bool _settings = false, _loading = false, _failed = false;
  int _index = 0;
  String _query = '';
  double _row = 54, _heading = 26;

  @override
  void initState() {
    super.initState();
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
    super.dispose();
  }

  void close() {
    _generation++;
    if (_overlay.isShowing) _overlay.hide();
  }

  void updateQuery(String text) {
    if (!text.startsWith('/') || text.contains('\n') || !widget.focus.hasPrimaryFocus) {
      close();
      return;
    }
    _query = text.substring(1).trim().toLowerCase();
    if (!_overlay.isShowing || _settings) {
      _open(false);
    } else {
      setState(_filter);
    }
  }

  Future<void> _open(bool settings) async {
    final id = ++_generation;
    _settings = settings;
    if (settings) _query = '';
    _failed = false;
    _loading = true;
    _items = _all = const [];
    _overlay.show();
    setState(() {});
    try {
      final result = await widget.api.commands();
      if (!mounted || id != _generation) return;
      if (result.isEmpty) {
        close();
        return;
      }
      final hidden = context.assistant.hiddenCommands;
      _all = result.where((item) => !hidden.contains(item.command)).toList();
    } catch (_) {
      if (!mounted || id != _generation) return;
      _failed = true;
    }
    _loading = false;
    setState(_filter);
  }

  void _filter() {
    final groups = <String, List<ChatCommand>>{};
    for (final command in _all) {
      if (_settings ? command.setting : command.matches(_query)) {
        (groups[command.group] ??= []).add(command);
      }
    }
    _items = groups.values.expand((g) => g).toList();
    _index = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _select(int index) {
    if (!_overlay.isShowing || index >= _items.length) return;
    close();
    widget.onSelect(_items[index], _settings);
  }

  bool _startsGroup(int i) => i == 0 || _items[i - 1].group != _items[i].group;
  double _start(int index) {
    double y = 0;
    for (int i = 0; i < index; i++) {
      y += _row + (_startsGroup(i) ? _heading : 0);
    }
    return y;
  }

  bool handleKey(KeyEvent event) {
    if (!_overlay.isShowing) return false;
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
    return Align(
      alignment: Alignment.topLeft,
      child: Transform.translate(
        offset: Offset(anchor.dx, anchor.dy - height - 7),
        child: TextFieldTapRegion(
          groupId: widget.focus,
          onTapOutside: (_) => close(),
          child: Focus(
            autofocus: _settings && !widget.focus.hasFocus,
            descendantsAreFocusable: false,
            onKeyEvent: (_, event) => event is! KeyUpEvent && handleKey(event) ? KeyEventResult.handled : KeyEventResult.ignored,
            child: SizedBox(
              width: info.childSize.width,
              height: height,
              child: Material(
                key: const ValueKey('command-popup'),
                elevation: 3,
                shadowColor: p.shadow,
                color: p.card,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: p.line),
                ),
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
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, int i) {
    final c = _items[i];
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
                  c.group,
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
                  shape: StadiumBorder(side: BorderSide(color: p.line)),
                  child: InkWell(
                    key: const ValueKey('engine-chip'),
                    canRequestFocus: false,
                    customBorder: const StadiumBorder(),
                    onTap: () {
                      if (_overlay.isShowing && _settings) return close();
                      _open(true);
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

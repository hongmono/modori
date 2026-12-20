import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/free_memory.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/external_link.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/room_read.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/navigation/presentation/channel_menu.dart';

class HtmlSpaceBoard extends StatelessWidget {
  const HtmlSpaceBoard(this.space, {super.key, required this.onMenu});
  final Space space;
  final VoidCallback? onMenu;
  @override
  Widget build(BuildContext context) {
    final state = readApp(context), p = context.palette;
    final size = MediaQuery.sizeOf(context);
    String css(Color c) => '#${c.toARGB32().toRadixString(16).substring(2)}';
    Widget fade(bool top) => Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : 0,
      height: top ? 10 : 16,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: top ? Alignment.topCenter : Alignment.bottomCenter,
              end: top ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [p.background, p.background.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          if (!isMac) SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: 12),
                if (onMenu != null) ...[MenuCircle(onTap: onMenu!), const SizedBox(width: 12)],
                Expanded(
                  child: Text(space.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge),
                ),
                ChannelMenuButton(space.id),
                const SizedBox(width: 6),
              ],
            ),
          ),
          if (state.boards.spaceError != null) TextButton(onPressed: state.boards.syncSpaces, child: const Text('연결을 확인하고 다시 시도')),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                final theme = {
                  'mode': Theme.of(context).brightness.name,
                  'dark': Theme.of(context).brightness == Brightness.dark,
                  'width': bounds.maxWidth.round(),
                  'height': bounds.maxHeight.round(),
                  'folded': size.shortestSide < 700,
                  'landscape': size.width > size.height,
                  'background': css(p.background),
                  'surface': css(p.card),
                  'text': css(p.text),
                  'muted': css(p.textMuted),
                  'line': css(p.line),
                  'accent': css(p.accent),
                };
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _Sandbox(space, state, theme, key: ValueKey((state.repository, space.id))),
                    fade(true),
                    fade(false),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Sandbox extends StatefulWidget {
  const _Sandbox(this.doc, this.state, this.theme, {super.key});
  final Space doc;
  final AppState state;
  final Json theme;
  @override
  State<_Sandbox> createState() => _SandboxState();
}

class _SandboxState extends State<_Sandbox> {
  MethodChannel? channel;
  int? loaded, loading, touch;
  bool failed = false, ready = false, opening = false;
  int generation = 0;
  int attempt = 0;

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    // The web engine stays loaded for good, some 60 MB of it.
    releaseUnusedMemory();
    super.dispose();
  }

  Future<void> _created(int id) async {
    if (!mounted) return;
    channel?.setMethodCallHandler(null);
    final next = MethodChannel('modori/html/$id');
    channel = next;
    ready = false;
    loaded = loading = null;
    generation++;
    next.setMethodCallHandler((call) async {
      if (!mounted || next != channel) return;
      if (call.method == 'failed') {
        setState(() => failed = true);
        return;
      }
      if (call.method == 'ready') {
        ready = true;
        await _load();
      } else if (call.method == 'request' && call.arguments is String) {
        await _request(call.arguments, next);
      }
    });
    try {
      await next.invokeMethod<void>('start');
    } on PlatformException {
      if (mounted && next == channel) setState(() => failed = true);
    }
  }

  @override
  void didUpdateWidget(covariant _Sandbox old) {
    super.didUpdateWidget(old);
    if (!ready) return;
    if (widget.doc.htmlVersion != old.doc.htmlVersion) {
      unawaited(_load());
    } else if (loaded == widget.doc.htmlVersion && (!mapEquals(widget.theme, old.theme) || old.doc.contentVersion != widget.doc.contentVersion)) {
      unawaited(_update({..._snapshot(), 'theme': widget.theme}));
    }
  }

  Json _snapshot() => {'data': widget.doc.data ?? {}, 'contentVersion': widget.doc.contentVersion};
  Future<void> _update(Json msg) async {
    final current = channel;
    if (!mounted || current == null) return;
    try {
      await current.invokeMethod<void>('update', jsonEncode({'version': widget.doc.htmlVersion, ...msg}));
    } on PlatformException {
      if (mounted && current == channel) setState(() => failed = true);
    }
  }

  Future<void> _load() async {
    final version = widget.doc.htmlVersion!;
    if (!ready || loading == version) return;
    final ticket = ++generation;
    loading = version;
    try {
      final source = await widget.state.boards.htmlSource(widget.doc.id, version);
      if (!mounted || ticket != generation) return;
      failed = false;
      await _update({..._snapshot(), 'html': source, 'theme': widget.theme});
      if (mounted && ticket == generation && !failed) {
        widget.state.boards.markDrawn(widget.doc.id);
        setState(() => loaded = version);
      }
    } catch (_) {
      if (mounted && ticket == generation) setState(() => failed = true);
    } finally {
      if (ticket == generation) loading = null;
    }
  }

  Future<void> _request(String text, MethodChannel from) async {
    if (text.length > 131200) return;
    final s = widget.state;
    final doc = s.boards.detail(widget.doc.id);
    if (doc == null || s.chat.roomId != doc.id || loaded != doc.htmlVersion || s.tab != AppTab.chat) return;
    final dynamic msg;
    try {
      msg = jsonDecode(text);
    } on FormatException {
      return;
    }
    if (msg is! Json || msg['version'] != loaded || msg['id'] is! int) return;
    if (msg['op'] == 'boundary') {
      if (touch case final pointer?) {
        context.findAncestorStateOfType<RevealDrawerState>()?.webBoundary(pointer, left: msg['left'] == true, right: msg['right'] == true);
      }
      return;
    }
    String? error;
    switch (msg['op']) {
      case 'data':
        if (msg['patch'] is! Json || msg['contentVersion'] != doc.contentVersion) {
          error = '최신 데이터를 확인해 주세요.';
        } else {
          error = await s.boards.writeSpace(doc, 'data', {'patch': msg['patch'], 'contentVersion': doc.contentVersion});
        }
      case 'send':
        if (msg['name'] is! String) return;
        error = await s.boards.writeSpace(doc, 'send', {'name': msg['name'], 'payload': msg['payload']});
      case 'link':
        if (msg['url'] is! String || opening) return;
        opening = true;
        try {
          await confirmExternalLink(context, msg['url']);
        } finally {
          opening = false;
        }
      default:
        return;
    }
    if (!mounted || channel != from || widget.doc.htmlVersion != msg['version']) return;
    final latest = s.boards.detail(doc.id);
    await _update({
      'id': msg['id'],
      if (error != null) 'error': '저장하거나 요청하지 못했어요. 다시 시도해 주세요.',
      if (msg['op'] == 'data' && latest?.htmlVersion == loaded) ...{'data': latest!.data, 'contentVersion': latest.contentVersion},
    });
  }

  @override
  Widget build(BuildContext context) {
    final platform = defaultTargetPlatform;
    if (!const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(platform)) {
      return const Center(child: Text('이 기기에서는 HTML 미리보기를 지원하지 않아요.'));
    }
    if (!failed && loaded == widget.doc.htmlVersion) readRoomOnOpen(context, widget.doc.id);
    // A phone's WebView takes every touch in it. The drawer only learns which
    // finger is down so the page's boundary hint can hand that drag over.
    final gestures = {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())};
    return Stack(
      fit: StackFit.expand,
      children: [
        platform == TargetPlatform.macOS
            ? AppKitView(key: ValueKey(attempt), viewType: 'modori/html', onPlatformViewCreated: _created)
            : Listener(
                onPointerDown: (e) => touch = e.pointer,
                onPointerUp: (_) => touch = null,
                onPointerCancel: (_) => touch = null,
                child: platform == TargetPlatform.iOS
                    ? UiKitView(key: ValueKey(attempt), viewType: 'modori/html', onPlatformViewCreated: _created, gestureRecognizers: gestures)
                    : AndroidView(viewType: 'modori/html', onPlatformViewCreated: _created, gestureRecognizers: gestures),
              ),
        if (failed)
          ColoredBox(
            color: context.palette.background,
            child: Center(
              child: TextButton.icon(
                onPressed: () {
                  if (ready) {
                    unawaited(_load());
                    return;
                  }
                  setState(() {
                    failed = false;
                    attempt++;
                  });
                },
                icon: const Icon(Symbols.refresh),
                label: const Text('화면 다시 불러오기'),
              ),
            ),
          )
        else if (loaded == null)
          // Covers the blank page until the program has drawn itself. Only its
          // first drawing in this session waits behind cards; a program seen
          // before comes back from memory in a moment.
          ColoredBox(
            key: const ValueKey('html-cover'),
            color: context.palette.background,
            child: widget.state.boards.drewHtml(widget.doc.id)
                ? null
                : const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Skeleton(key: ValueKey('html-skeleton'), shape: SkeletonShape.cards, label: '화면 불러오는 중'),
                  ),
          ),
      ],
    );
  }
}

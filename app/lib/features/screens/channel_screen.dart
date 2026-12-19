import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/task_attention.dart';

import 'catalog.dart';

/// Also hosts interactive reply cards. A reply starts with its own snapshot,
/// which only shows. Input starts once the registered screen has replaced it.
class ChannelScreen extends StatefulWidget {
  const ChannelScreen({
    super.key,
    required this.id,
    required this.title,
    required this.api,
    required this.revision,
    required this.server,
    this.onMenu,
    this.initial,
  });
  final String id, title, server;
  final ScreensApi api;
  final ValueListenable<int> revision;
  final VoidCallback? onMenu;
  final List<Map<String, Object?>>? initial;
  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

/// What each screen last showed, by hub connection and screen. A screen read
/// before in this session opens on it while the hub is asked again.
typedef _Shown = ({Map<String, Object?> doc, Map<String, dynamic> data, String? next});
final _shown = Expando<Map<String, _Shown>>('screens shown');

class _ChannelScreenState extends State<ChannelScreen> {
  final scroll = ScrollController();
  late List<Map<String, Object?>>? messages = widget.initial;
  Map<String, dynamic> data = {};
  String? next;
  late bool registered = widget.initial == null;
  bool loading = false, failed = false, reload = false, resetPending = false;
  Timer? timer;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    if (widget.initial == null) {
      if (_shown[widget.api]?[widget.id] case final kept?) {
        messages = [kept.doc];
        data = kept.data;
        next = kept.next;
      }
    }
    load();
    widget.revision.addListener(schedule);
    scroll.addListener(more);
  }

  @override
  void dispose() {
    widget.revision.removeListener(schedule);
    scroll.dispose();
    timer?.cancel();
    super.dispose();
  }

  void schedule() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 180), () {
      load();
    });
  }

  void more() {
    if (mounted && scroll.hasClients && scroll.position.extentAfter < 140 && next != null && !loading && !failed) load(append: true);
  }

  Future<void> load({bool append = false, bool reset = false}) async {
    if (loading) {
      if (!append) reload = true;
      if (reset) resetPending = true;
      return;
    }
    reset = reset || resetPending;
    resetPending = false;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final cursor = append ? next : null;
      final page = await widget.api.screen(widget.id, cursor: cursor);
      if (!mounted) return;
      // Keep already loaded pages visible when a push or pull refreshes page one.
      if (!append && data['rows'] is List && page['data']['rows'] is List) {
        final count = (data['rows'] as List).length;
        final fetched = <String>{};
        while ((page['data']['rows'] as List).length < count && page['next'] is String && fetched.add(page['next'])) {
          final tail = await widget.api.screen(widget.id, cursor: page['next']);
          if (!mounted) return;
          page['data']['rows'] = [...page['data']['rows'], ...tail['data']['rows']];
          page['next'] = tail['next'];
        }
      }
      if (!mounted) return;
      final fresh = Map<String, dynamic>.from(page['data'] as Map);
      if (append) {
        for (final entry in data.entries) {
          final old = entry.value;
          if (!fresh.containsKey(entry.key)) {
            fresh[entry.key] = old;
          } else if (old is List && fresh[entry.key] is List) {
            fresh[entry.key] = [...old, ...fresh[entry.key]];
          }
        }
      }
      final doc = surfaceMessage({...page, 'data': fresh});
      final first = messages?.firstOrNull?['createSurface'] as Map?;
      if (reset ||
          first == null ||
          !const DeepCollectionEquality().equals(first['components'], (doc['createSurface'] as Map)['components'])) {
        generation++;
      }
      if (!registered) generation++;
      registered = true;
      messages = [doc];
      data = fresh;
      next = page['next'] == cursor ? null : page['next'] as String?;
      if (widget.initial == null) _keep((doc: doc, data: data, next: next));
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) {
        setState(() => loading = false);
        if (reload) {
          reload = false;
          schedule();
        }
      }
    }
  }

  void _keep(_Shown shown) {
    final screens = _shown[widget.api] ??= {};
    screens.remove(widget.id);
    screens[widget.id] = shown;
    while (screens.length > 8) {
      screens.remove(screens.keys.first);
    }
  }

  Future<void> send(String name, Map<String, dynamic> values) async {
    await widget.api.screenAction(widget.id, name, {for (final e in values.entries) e.key: e.value is bool ? e.value.toString() : e.value});
    if (!mounted) return;
    timer?.cancel();
    await load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (messages != null) ModoriSurface(messages!, key: ValueKey(generation), server: widget.server, send: registered ? send : null),
        if (loading) const LinearProgressIndicator(),
        if (failed)
          TextButton(onPressed: load, child: const Text('화면 다시 불러오기'))
        else if (next != null && !loading)
          TextButton(onPressed: () => load(append: true), child: const Text('더 보기')),
      ],
    );
    if (widget.initial != null) return content;
    return SafeArea(
      child: Column(
        children: [
          if (widget.onMenu != null)
            Row(
              children: [
                IconButton(
                  onPressed: widget.onMenu,
                  tooltip: '메뉴',
                  icon: const TaskAttention(child: Icon(Icons.menu)),
                ),
                Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
              ],
            ),
          // Only a screen with nothing to show yet. One read before opens on it.
          if (messages == null && !failed)
            const Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Skeleton(key: ValueKey('screen-skeleton'), shape: SkeletonShape.cards, label: '화면 불러오는 중'),
              ),
            )
          else
          Expanded(
            child: RefreshIndicator(
              onRefresh: load,
              child: SingleChildScrollView(
                controller: scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 800), child: content),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

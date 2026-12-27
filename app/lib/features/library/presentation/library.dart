import 'watchers.dart';

import 'package:modori/core/assistant.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/last_shown.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';

const automationTitle = '자동으로 하는 일';

bool canOpenAutomations(Assistant assistant, Object api) =>
    api is LibraryApi && (assistant.library || (api is OwnerManagement && assistant.supports('watchers')));

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.api, required this.memories});
  final LibraryApi api;
  final bool memories;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  bool monitoring = false;
  final watcherKey = GlobalKey<WatchersState>();
  bool get hasWatchers =>
      !widget.memories && widget.api is OwnerManagement && !context.assistant.legacy &&
      (context.assistant.supports('watchers') || context.assistant.registry.any((e) => e['id'] == 'watchers'));
  Timer? _debounce;
  final _query = TextEditingController();
  late Future<List<Json>> _items = _load();

  String get _page => widget.memories ? 'memories' : 'schedules';

  Future<List<Json>> _load() async {
    final query = _query.text.trim();
    final items = await (widget.memories ? widget.api.memories(query) : widget.api.schedules());
    if (query.isEmpty) keepShown(widget.api, _page, items);
    return items;
  }

  void _refresh() {
    if (watcherKey.currentState != null) {
      watcherKey.currentState!.load();
      return;
    }
    _debounce?.cancel();
    setState(() {
      _items = _load();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: isMac ? const CloseButton() : null,
      title: Text(widget.memories ? '기억 보기' : automationTitle),
      actions: [IconButton(tooltip: '새로고침', onPressed: _refresh, icon: const Icon(Icons.refresh))],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            children: [
              if (hasWatchers && context.assistant.library)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('시간 맞춰')),
                    ButtonSegment(value: true, label: Text('계속 지켜보기')),
                  ],
                  selected: {monitoring},
                  onSelectionChanged: (v) => setState(() => monitoring = v.first),
                ),
              if (hasWatchers && (monitoring || !context.assistant.library))
                Expanded(
                  child: context.assistant.supports('watchers')
                      ? Watchers(key: watcherKey, api: widget.api as OwnerManagement)
                      : const HiddenWatchers(),
                )
              else ...[
                if (widget.memories)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    child: SearchBar(
                      controller: _query,
                      hintText: '기억 제목·본문 검색',
                      leading: const Icon(Icons.search),
                      onChanged: (_) {
                        _debounce?.cancel();
                        _debounce = Timer(const Duration(milliseconds: 260), _refresh);
                      },
                      onSubmitted: (_) => _refresh(),
                      trailing: [
                        IconButton(
                          tooltip: '검색어 지우기',
                          onPressed: () {
                            _query.clear();
                            _refresh();
                          },
                          icon: const Icon(Icons.clear),
                        ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('다음 실행 순서  ·  ${_korean ? '한국 시간 (KST)' : '이 기기의 시간'}'),
                    ),
                  ),
                Expanded(
                  child: FutureBuilder<List<Json>>(
                    future: _items,
                    initialData: lastShown(widget.api, _page),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) return PhaseSwitcher(phase: LoadPhase.error, child: _retry(_refresh));
                      final items = snapshot.data;
                      if (items == null) {
                        return const PhaseSwitcher(
                          phase: LoadPhase.loading,
                          loading: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Skeleton(shape: SkeletonShape.rows, label: '불러오는 중'),
                          ),
                          child: null,
                        );
                      }
                      if (items.isEmpty) {
                        final none = widget.memories ? '일치하는 기억이 없어요.' : '시간을 정해 둔 일이 없어요.';
                        return PhaseSwitcher(
                          phase: LoadPhase.empty,
                          child: isMac
                              ? MacEmpty(icon: widget.memories ? Icons.search_off : Icons.calendar_today_outlined, title: none)
                              : Center(child: Text(none)),
                        );
                      }
                      return PhaseSwitcher(phase: LoadPhase.content, child: ScrollEdge(child: ListView.separated(
                        key: ValueKey(_items),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          if (!widget.memories) return _schedule(context, item);
                          final String file = item['file'];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(item['title'], maxLines: 2, overflow: TextOverflow.ellipsis),
                                subtitle: Text('$file\n${item['snippet']}', maxLines: 3, overflow: TextOverflow.ellipsis),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () {
                                  final detail = _MemoryDetail(api: widget.api, file: file, title: item['title']);
                                  if (isMac) {
                                    macSheet(context, (_) => detail, width: 720);
                                  } else {
                                    Navigator.push(context, MaterialPageRoute(builder: (_) => detail));
                                  }
                                },
                              ),
                              _correct(context, file),
                            ],
                          );
                        },
                      )));
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _retry(VoidCallback retry) => Center(
  child: TextButton.icon(onPressed: retry, icon: const Icon(Icons.refresh), label: const Text('불러오지 못했어요. 다시 시도')),
);

final _korean = DateTime.now().timeZoneOffset == const Duration(hours: 9);

Widget _schedule(BuildContext context, Json item) {
  final at = DateTime.parse(item['at']).toLocal();
  String pad(int v) => v.toString().padLeft(2, '0');
  final time = '${at.month}월 ${at.day}일 (${'월화수목금토일'[at.weekday - 1]}) ${pad(at.hour)}:${pad(at.minute)}';
  final int? interval = item['intervalSeconds'];
  // A hub that knows the repeat rule names it. The rest is for earlier hubs.
  final String source = item['source'] ?? switch (item['kind']) {
    'reminder' => '일회성 알림',
    _ when interval != null => interval % 60 == 0 ? '${interval ~/ 60}분마다' : '$interval초마다',
    _ => '자동 실행',
  };
  final String? note = item['note'];
  final p = context.palette;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$time${interval == null ? '' : ' 예상'}  ·  $source',
          style: TextStyle(color: isMac ? p.link : p.accent, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(item['title'], style: Theme.of(context).textTheme.titleMedium),
        if (item['label'] != null && item['label'] != item['title'])
          Text(item['label'], style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textMuted)),
        if (note != null && note.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(item['kind'] == 'agent' ? '최근 로그  ·  $note' : note)),
      ],
    ),
  );
}

Widget _correct(BuildContext context, String file) => TextButton.icon(
  onPressed: () {
    final state = readApp(context);
    Navigator.of(context).popUntil((route) => route.isFirst);
    state.chat.prepareChatDraft('[기억 수정] $file: ');
  },
  icon: const Icon(Icons.chat_bubble_outline, size: 18),
  label: const Text('고쳐 달라고 하기'),
);

class _MemoryDetail extends StatefulWidget {
  const _MemoryDetail({required this.api, required this.file, required this.title});
  final LibraryApi api;
  final String file;
  final String title;

  @override
  State<_MemoryDetail> createState() => _MemoryDetailState();
}

class _MemoryDetailState extends State<_MemoryDetail> {
  // Build long notes lazily at paragraph boundaries, keeping fenced code intact.
  Future<List<String>> _load() async {
    final text = await widget.api.memory(widget.file);
    final parts = <String>[];
    final buffer = StringBuffer();
    var fenced = false;
    for (final line in text.split('\n')) {
      if (line.startsWith('```') || line.startsWith('~~~')) fenced = !fenced;
      if (!fenced && buffer.length > 3000 && line.trim().isEmpty) {
        parts.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.writeln(line);
      }
    }
    if (buffer.isNotEmpty) parts.add(buffer.toString());
    return parts;
  }

  late Future<List<String>> _body = _load();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
    bottomNavigationBar: SafeArea(child: _correct(context, widget.file)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: FutureBuilder<List<String>>(
            future: _body,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return PhaseSwitcher(
                  phase: LoadPhase.error,
                  child: _retry(
                    () => setState(() {
                      _body = _load();
                    }),
                  ),
                );
              }
              final parts = snapshot.data;
              return PhaseSwitcher(
                phase: parts == null ? LoadPhase.loading : LoadPhase.content,
                child: parts == null
                    ? null
                    : ListView.builder(
                        padding: const EdgeInsets.all(20),
                        itemCount: parts.length,
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: MarkdownBody(data: parts[i], selectable: true, imageBuilder: (_, _, alt) => Text(alt ?? '이미지')),
                        ),
                      ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/last_shown.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/sheet_page.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart' show Json;
import 'package:modori/features/library/presentation/library.dart';

import 'known_dialog.dart';

const knowledgeTitle = '나에 대해 아는 것';

bool canOpenKnowledge(Assistant assistant, Object api) => api is KnowledgeApi && assistant.waiting != null;

void _open(BuildContext context, Widget page) => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

/// What the assistant knows, shared by this screen and the pages it opens, so
/// that a change on one of them shows on all.
class _Shelf extends ChangeNotifier {
  _Shelf(this.app) : api = app.repository as KnowledgeApi {
    app.screenRevision.addListener(load);
  }
  final AppState app;
  final KnowledgeApi api;
  late Knowledge? all = lastShown(api, 'knowledge');
  String query = '';
  bool failed = false, _gone = false;
  int _asked = 0;

  Future<void> load() async {
    final turn = ++_asked, query = this.query;
    try {
      final v = await api.knowledge(query: query);
      if (_gone || turn != _asked) return;
      all = v;
      if (query.isEmpty) keepShown(api, 'knowledge', v);
      failed = false;
    } catch (_) {
      if (_gone || turn != _asked) return;
      failed = true;
    }
    notifyListeners();
  }

  /// After a change. The menu shows how many wait, which the hub counts.
  Future<void> changed() => Future.wait([load(), app.refreshChannels()]);

  @override
  void dispose() {
    _gone = true;
    app.screenRevision.removeListener(load);
    super.dispose();
  }
}

class KnowledgeScreen extends StatelessWidget {
  const KnowledgeScreen({super.key});

  @override
  Widget build(BuildContext context) => const SheetPages(child: _Index());
}

/// The table of contents, or what the search finds in all of it.
class _Index extends StatefulWidget {
  const _Index();

  @override
  State<_Index> createState() => _IndexState();
}

class _IndexState extends State<_Index> {
  late final _shelf = _Shelf(readApp(context))..load();
  final _query = TextEditingController();
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    _query.dispose();
    _shelf.dispose();
    super.dispose();
  }

  void _openLibrary(BuildContext context) {
    final page = LibraryScreen(api: _shelf.app.repository as LibraryApi, memories: true);
    isMac ? macSheet(context, (_) => page, width: 620) : _open(context, page);
  }

  void _search(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 260), () {
      _shelf.query = text.trim();
      _shelf.load();
    });
  }

  bool _has(Known f) {
    final q = _shelf.query.toLowerCase();
    return !f.private && f.shown.toLowerCase().contains(q) || f.label.contains(q);
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: knowledgeTitle,
    actions: [
      if (context.assistant.library && _shelf.app.repository is LibraryApi)
        IconButton(tooltip: '예전 기록', onPressed: () => _openLibrary(context), icon: const Icon(Symbols.auto_stories)),
    ],
    shelf: _shelf,
    children: (context, all) {
      final t = Theme.of(context).textTheme, p = context.palette;
      final searching = _shelf.query.isNotEmpty;
      final nothing = all.me.facts.isEmpty && all.people.isEmpty && all.waiting.isEmpty && all.kinds.values.every((n) => n == 0);
      return [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: TextField(
            key: const ValueKey('knowledge-search'),
            controller: _query,
            onChanged: _search,
            style: t.bodyLarge,
            decoration: isMac
                ? macSearch(context, '검색')
                : floatField(
                    context,
                    InputDecoration(
                      isDense: true,
                      hintText: '검색',
                      hintStyle: t.bodyLarge!.copyWith(color: p.textMuted),
                      prefixIcon: Icon(Symbols.search, color: p.textMuted),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
          ),
        ),
        if (nothing && !searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: Text('아직 아는 것이 없어요. 대화하면서 알려 주시거나 아래에서 추가해 주세요.', textAlign: TextAlign.center, style: t.bodyMedium),
          ),
        if (all.waiting.isNotEmpty && !searching)
          CardGroup(
            title: null,
            rows: [
              CardLine(
                key: const ValueKey('knowledge-waiting'),
                icon: Symbols.help,
                text: '확인할 기억 ${all.waiting.length}개',
                sub: '${context.assistant.subject} 짐작한 내용이에요. 맞는지 봐 주세요.',
                chevron: true,
                onTap: () => _open(context, _Waiting(shelf: _shelf)),
              ),
            ],
          ),
        if (searching) ..._found(context, all) else ..._contents(context, all),
      ];
    },
  );

  List<Widget> _contents(BuildContext context, Knowledge all) => [
    CardGroup(
      title: '나',
      rows: [
        for (final c in categories)
          if (_inside(all.me, c) + (all.kinds[c.kind] ?? 0) case final n when n > 0)
            CardLine(
              key: ValueKey('category-${c.id}'),
              text: c.name,
              sub: _values(all.me.now.where((f) => categoryOf(f.field!) == c)),
              brief: true,
              count: n,
              chevron: true,
              onTap: () => _open(context, _Drawer(shelf: _shelf, title: c.name, category: c, kind: c.kind)),
            ),
        CardAction('추가', () async {
          if (await addFact(context, all.me)) await _shelf.changed();
        }),
      ],
    ),
    CardGroup(
      title: null,
      rows: [
        if (all.people.isNotEmpty)
          CardLine(
            key: const ValueKey('knowledge-people'),
            text: '사람들',
            sub: all.people.take(5).map((p) => p.name).join(', '),
            brief: true,
            count: all.people.length,
            chevron: true,
            onTap: () => _open(context, _People(shelf: _shelf)),
          )
        else
          _addPerson(context, _shelf),
      ],
    ),
    if (memoryKinds.keys.any((k) => !_filed(k) && all.kinds[k]! > 0))
      CardGroup(
        title: '기억',
        rows: [
          for (final MapEntry(key: kind, value: name) in memoryKinds.entries)
            if (!_filed(kind) && all.kinds[kind]! > 0)
              CardLine(
                key: ValueKey('memories-$kind'),
                text: name,
                count: all.kinds[kind],
                chevron: true,
                onTap: () => _open(context, _Drawer(shelf: _shelf, title: name, kind: kind)),
              ),
        ],
      ),
  ];

  List<Widget> _found(BuildContext context, Knowledge all) {
    final q = _shelf.query.toLowerCase();
    final mine = all.me.now.where(_has).toList()..sort(byField);
    final past = all.me.past.where(_has).toList();
    final people = [
      for (final person in all.people)
        if ('${person.name} ${person.relation}'.toLowerCase().contains(q) || person.now.any(_has)) person,
    ];
    if (mine.isEmpty && past.isEmpty && people.isEmpty && all.memories.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Text(
            "'${_shelf.query}'에 맞는 기억이 없어요",
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: context.palette.textMuted),
          ),
        ),
      ];
    }
    return [
      if (mine.isNotEmpty || past.isNotEmpty)
        CardGroup(
          title: '나',
          rows: [
            for (final f in mine) _Fact(f, shelf: _shelf),
            if (past.isNotEmpty) _Past(past, shelf: _shelf),
          ],
        ),
      if (people.isNotEmpty) CardGroup(title: '사람들', rows: [for (final person in people) _personLine(context, _shelf, person)]),
      if (all.memories.isNotEmpty)
        CardGroup(
          title: '기억',
          rows: [for (final m in all.memories) _Fact(m, shelf: _shelf)],
        ),
    ];
  }
}

/// Memories of this kind are in a drawer about the owner.
bool _filed(String kind) => categories.any((c) => c.kind == kind);

int _inside(Person person, Category c) => person.facts.where((f) => categoryOf(f.field!) == c).length;

/// The first few values, with only the name of a private one.
String? _values(Iterable<Known> facts) {
  final some = facts.toList()..sort(byField);
  return some.isEmpty ? null : some.take(4).map((f) => f.private ? f.label : f.shown).join(', ');
}

Widget _personLine(BuildContext context, _Shelf shelf, Person person) => CardLine(
  key: ValueKey('person-${person.id}'),
  text: person.name,
  tag: person.relation,
  sub: _glance(person),
  brief: true,
  chevron: true,
  onTap: () => _open(context, _PersonPage(shelf: shelf, id: person.id)),
);

Widget _addPerson(BuildContext context, _Shelf shelf) => CardAction('사람 추가', () async {
  if (await editPerson(context)) await shelf.changed();
});

class _People extends StatelessWidget {
  const _People({required this.shelf});
  final _Shelf shelf;

  @override
  Widget build(BuildContext context) => _Page(
    title: '사람들',
    shelf: shelf,
    children: (context, all) => [
      CardGroup(title: null, rows: [for (final person in all.people) _personLine(context, shelf, person), _addPerson(context, shelf)]),
    ],
  );
}

/// The end of the list so far. The next page is asked for when it comes near.
class _Ahead extends StatefulWidget {
  const _Ahead({super.key, required this.onSeen});
  final VoidCallback onSeen;

  @override
  State<_Ahead> createState() => _AheadState();
}

class _AheadState extends State<_Ahead> {
  @override
  void initState() {
    super.initState();
    widget.onSeen();
  }

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(16),
    child: Center(child: CircularProgressIndicator()),
  );
}

/// The facts of one [category], then the memories of one [kind] by month.
class _Drawer extends StatefulWidget {
  const _Drawer({required this.shelf, required this.title, this.category, this.kind});
  final _Shelf shelf;
  final String title;
  final Category? category;
  final String? kind;

  @override
  State<_Drawer> createState() => _DrawerState();
}

class _DrawerState extends State<_Drawer> {
  List<Known> _memories = const [];
  int? _more;
  bool _failed = false;
  int _asked = 0, _round = 0;

  @override
  void initState() {
    super.initState();
    if (widget.kind != null) {
      _load();
      widget.shelf.addListener(_load);
    }
  }

  @override
  void dispose() {
    widget.shelf.removeListener(_load);
    super.dispose();
  }

  /// From the start, as far as the page was read already.
  Future<void> _load() => _fetch(() async {
    var (:items, :more) = await widget.shelf.api.memoriesOf(widget.kind!);
    while (more != null && items.length < _memories.length) {
      final next = await widget.shelf.api.memoriesOf(widget.kind!, skip: more);
      items = [...items, ...next.items];
      more = next.more;
    }
    return (items: items, more: more);
  });

  Future<void> _older() => _fetch(() async {
    final next = await widget.shelf.api.memoriesOf(widget.kind!, skip: _more!);
    final known = {for (final m in _memories) m.id};
    return (items: [..._memories, ...next.items.where((m) => !known.contains(m.id))], more: next.more);
  });

  Future<void> _fetch(Future<({List<Known> items, int? more})> Function() ask) async {
    final turn = ++_asked;
    try {
      final v = await ask();
      if (!mounted || turn != _asked) return;
      setState(() {
        _memories = v.items;
        _more = v.more;
        _failed = false;
        _round++;
      });
    } catch (_) {
      if (mounted && turn == _asked) {
        setState(() => _failed = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: widget.title,
    shelf: widget.shelf,
    children: (context, all) {
      final c = widget.category;
      final now = c == null ? <Known>[] : (all.me.now.where((f) => categoryOf(f.field!) == c).toList()..sort(byField));
      final past = c == null ? <Known>[] : all.me.past.where((f) => categoryOf(f.field!) == c).toList();
      final months = <(String?, List<Known>)>[];
      for (final m in _memories) {
        // Tastes have no use for the months.
        final month = c == null ? monthText(m.since) : null;
        if (months.isEmpty || months.last.$1 != month) months.add((month, []));
        months.last.$2.add(m);
      }
      return [
        if (c != null)
          CardGroup(
            title: null,
            rows: [
              for (final f in now) _Fact(f, shelf: widget.shelf),
              if (past.isNotEmpty) _Past(past, shelf: widget.shelf),
              CardAction('추가', () async {
                if (await addFact(context, all.me, among: c.fields)) await widget.shelf.changed();
              }),
            ],
          ),
        for (final (month, items) in months)
          CardGroup(
            title: month,
            rows: [for (final m in items) _Fact(m, shelf: widget.shelf)],
          ),
        if (_failed)
          TextButton(onPressed: _more == null ? _load : _older, child: const Text('불러오지 못했어요. 다시 시도'))
        else if (_more != null)
          _Ahead(key: ValueKey(_round), onSeen: _older),
      ];
    },
  );
}

/// Two facts worth seeing before the page is opened. Never a private one.
String? _glance(Person person) {
  final facts = person.now.where((f) => !f.private).toList()..sort(byField);
  return facts.isEmpty ? null : facts.take(2).map((f) => '${f.label} ${f.shown}').join(' · ');
}

class _PersonPage extends StatelessWidget {
  const _PersonPage({required this.shelf, required this.id});
  final _Shelf shelf;
  final String id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shelf,
    builder: (context, _) {
      final person = shelf.all?.people.where((p) => p.id == id).firstOrNull;
      return _Page(
        title: person?.name ?? '',
        shelf: shelf,
        actions: [
          if (person != null)
            IconButton(
              tooltip: '이름과 관계 고치기',
              icon: const Icon(Symbols.edit),
              onPressed: () async {
                if (await editPerson(context, person)) await shelf.changed();
              },
            ),
        ],
        children: (context, _) {
          if (person == null) return const [];
          final now = person.now.toList()..sort(byField);
          return [
            CardGroup(
              title: person.relation.isEmpty ? null : person.relation,
              rows: [
                for (final f in now) _Fact(f, shelf: shelf),
                if (person.past.isNotEmpty) _Past(person.past.toList(), shelf: shelf),
                CardAction('추가', () async {
                  if (await addFact(context, person)) await shelf.changed();
                }),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Center(
                child: TextButton(
                  key: const ValueKey('person-forget'),
                  style: TextButton.styleFrom(foregroundColor: context.palette.danger),
                  onPressed: () async {
                    if (!await confirmDelete(context, '${person.name} 정보를 모두') || !context.mounted) return;
                    final nav = Navigator.of(context);
                    if (await _change(context, shelf, {'action': 'delete', 'id': id})) nav.pop();
                  },
                  child: const Text('이 사람 지우기'),
                ),
              ),
            ),
          ];
        },
      );
    },
  );
}

Future<bool> _change(BuildContext context, _Shelf shelf, Json change) async {
  final notices = Notices.of(context);
  try {
    await shelf.api.changeKnowledge(change);
    unawaited(shelf.changed());
    return true;
  } catch (_) {
    notices.show('저장하지 못했어요. 허브 연결을 확인해 주세요.');
    return false;
  }
}

class _Waiting extends StatefulWidget {
  const _Waiting({required this.shelf});
  final _Shelf shelf;

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  final _sent = <String>{};

  Future<void> _answer(Known item, String action) async {
    setState(() => _sent.add(item.id));
    if (!await _change(context, widget.shelf, {'action': action, 'id': item.id}) && mounted) {
      setState(() => _sent.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: '확인할 기억',
    shelf: widget.shelf,
    children: (context, all) {
      final t = Theme.of(context).textTheme;
      final items = [
        for (final w in all.waiting)
          if (!_sent.contains(w.id)) w,
      ];
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            items.isEmpty ? '모두 확인했어요.' : '${context.assistant.subject} 대화에서 짐작한 내용이에요. 맞다고 하시기 전에는 사실로 쓰지 않아요.',
            style: t.bodyMedium!.copyWith(color: context.palette.textMuted),
          ),
        ),
        for (final item in items)
          CardGroup(
            title: null,
            rows: [
              Padding(
                key: ValueKey('waiting-${item.id}'),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.field != null)
                      Text(item.person == 'owner' ? '나 · ${item.label}' : '${item.name} · ${item.label}', style: t.bodySmall),
                    Text(item.shown, style: t.bodyLarge),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      children: [
                        FilledButton(onPressed: () => _answer(item, 'confirm'), child: const Text('맞아요')),
                        TextButton(
                          onPressed: () async {
                            if (await editKnown(context, item, guess: true)) await widget.shelf.changed();
                          },
                          child: const Text('고치기'),
                        ),
                        TextButton(onPressed: () => _answer(item, 'delete'), child: const Text('아니에요')),
                        if (item.at case final at?) TextButton(onPressed: () => openOrigin(context, at), child: const Text('대화 보기')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
      ];
    },
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.shelf, required this.children, this.actions = const []});
  final String title;
  final _Shelf shelf;
  final List<Widget> Function(BuildContext context, Knowledge all) children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SheetPage(
      title: title,
      actions: actions,
      child: ListenableBuilder(
        listenable: shelf,
        builder: (context, _) {
          final all = shelf.all;
          if (all == null) {
            return PhaseSwitcher(
              phase: shelf.failed ? LoadPhase.error : LoadPhase.loading,
              loading: const Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Skeleton(shape: SkeletonShape.cards, label: '불러오는 중'),
              ),
              child: !shelf.failed
                  ? null
                  : Center(
                      child: TextButton.icon(onPressed: shelf.load, icon: const Icon(Icons.refresh), label: const Text('불러오지 못했어요. 다시 시도')),
                    ),
            );
          }
          return PhaseSwitcher(
            phase: LoadPhase.content,
            child: RefreshIndicator(
              onRefresh: shelf.load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                children: children(context, all),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One fact or memory. A private one shows its value after a tap on 보기.
class _Fact extends StatefulWidget {
  const _Fact(this.item, {required this.shelf});
  final Known item;
  final _Shelf shelf;

  @override
  State<_Fact> createState() => _FactState();
}

class _FactState extends State<_Fact> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final hidden = item.private && !_open;
    final memory = item.field == null;
    return CardLine(
      key: ValueKey('known-${item.id}'),
      label: memory ? null : item.label,
      text: hidden ? '••••••' : item.shown,
      sub: item.until != null
          ? '${dayText(item.until!)}까지'
          : memory
          ? dayText(item.since)
          : null,
      muted: hidden || item.until != null,
      trailing: hidden ? TextButton(onPressed: () => setState(() => _open = true), child: const Text('보기')) : null,
      onTap: hidden
          ? () => setState(() => _open = true)
          : () async {
              if (await editKnown(context, item)) await widget.shelf.changed();
            },
    );
  }
}

/// What was true once, folded away.
class _Past extends StatefulWidget {
  const _Past(this.facts, {required this.shelf});
  final List<Known> facts;
  final _Shelf shelf;

  @override
  State<_Past> createState() => _PastState();
}

class _PastState extends State<_Past> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CardLine(
        key: const ValueKey('knowledge-past'),
        text: '지난 정보 ${widget.facts.length}개',
        muted: true,
        trailing: Icon(_open ? Symbols.expand_less : Symbols.expand_more, size: 20, color: context.palette.textMuted),
        onTap: () => setState(() => _open = !_open),
      ),
      if (_open)
        for (final f in widget.facts) ...[const InsetLine(indent: 16), _Fact(f, shelf: widget.shelf)],
    ],
  );
}

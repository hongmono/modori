import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/extension_icon.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/spaces/presentation/summary.dart';
import 'package:modori/features/spaces/domain/spaces.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';

/// Posts are bound by the hub. Presentation comes entirely from the document.
class PostCards extends StatefulWidget {
  const PostCards(this.block, this.space, {super.key, this.pages});
  final BoardPages? pages;
  final Json block;
  final Space space;
  @override
  State<PostCards> createState() => _PostCardsState();
}

class _PostCardsState extends State<PostCards> {
  String? filter;
  int limit = 12;
  late final _search = TextEditingController(text: widget.pages?.query);
  Timer? _debounce;
  int _request = 0;
  bool _loading = false;
  String? _error;
  int? _retryOffset;
  String? _retryTag;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PostCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pages != widget.pages) {
      _request++;
      _loading = false;
      _error = null;
      if (widget.pages != null && (_search.text.isNotEmpty || oldWidget.pages?.tag != null)) _filter(tag: oldWidget.pages?.tag);
    }
  }

  void _filter({String? tag}) {
    _debounce?.cancel();
    _request++;
    setState(() {
      _error = null;
      _retryOffset = null;
      _loading = true;
    });
    _debounce = Timer(const Duration(milliseconds: 180), () => _load(tag: tag));
  }

  Future<void> _load({int? offset, String? tag}) async {
    final feed = widget.pages!;
    final token = ++_request;
    final query = _search.text.trim();
    final api = readApp(context).repository;
    setState(() {
      _loading = true;
      _error = null;
      _retryOffset = offset;
      _retryTag = tag;
    });
    try {
      if (api is PagedSpaces) {
        final result = await (api as PagedSpaces).spacePage(feed.source.id, query: query, tag: tag, offset: offset ?? 0);
        if (!mounted || token != _request) return;
        if (!feed.source.matches(result)) {
          await readApp(context).boards.syncSpaces();
          return;
        }
        feed.replace(result, append: offset != null);
      }
      feed.query = query;
      feed.tag = tag;
    } catch (_) {
      if (mounted && token == _request) _error = '${widget.space.title} 목록을 불러오지 못했어요.';
    } finally {
      if (mounted && token == _request) setState(() => _loading = false);
    }
  }

  Widget _paged(BuildContext context, BoardPages feed, List<String> fields) {
    final block = widget.block;
    final grid = block['layout'] == 'grid';
    final p = context.palette;
    final clear = _search.text.isEmpty
        ? null
        : IconButton(
            tooltip: '검색 지우기',
            icon: const Icon(Symbols.close),
            onPressed: () {
              _debounce?.cancel();
              _search.clear();
              _load();
            },
          );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('board-query'),
                controller: _search,
                maxLength: 120,
                onChanged: (_) => _filter(),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) {
                  _debounce?.cancel();
                  _load();
                },
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                decoration: isMac
                    ? macSearch(context, '제목·본문 검색', clear: clear)
                    : floatField(
                        context,
                        InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          counterText: '',
                          prefixIcon: const Icon(Symbols.search),
                          hintText: '제목·본문 검색',
                          suffixIcon: clear,
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Text('${block['label']} · ${feed.total}', style: Theme.of(context).textTheme.titleMedium),
              if (block['tags'] && feed.tags.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  // The phone's chips already bring some of the gap with their touch target.
                  padding: EdgeInsets.only(top: isMac ? 10 : 4),
                  child: Row(
                    children: [
                      for (final tag in feed.tags)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(tag),
                            selected: tag == feed.tag,
                            showCheckmark: false,
                            onSelected: (on) {
                              _debounce?.cancel();
                              _load(tag: on ? tag : null);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              if (_loading && _retryOffset == null) const LinearProgressIndicator(),
              if (!_loading && _error == null && feed.rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text('검색 결과가 없어요.', style: TextStyle(color: p.textMuted)),
                ),
            ],
          ),
        ),
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final columns = grid ? (constraints.crossAxisExtent / 165).floor().clamp(1, 4) : 1;
            final count = (feed.rows.length / columns).ceil();
            return SliverList.builder(
              itemCount: count + 1,
              itemBuilder: (context, index) {
                if (index == count) {
                  if (_error != null) {
                    return TextButton(
                      onPressed: () => _load(offset: _retryOffset, tag: _retryTag),
                      child: Text('$_error 다시 시도'),
                    );
                  }
                  if (feed.next == null) return const SizedBox.shrink();
                  final token = _request;
                  if (!_loading) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_loading && token == _request && feed.next != null) _load(offset: feed.next, tag: feed.tag);
                    });
                  }
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox.square(dimension: 22, child: CircularProgressIndicator()),
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int j = 0; j < columns; j++) ...[
                        if (j > 0) const SizedBox(width: 12),
                        Expanded(
                          child: index * columns + j >= feed.rows.length
                              ? const SizedBox.shrink()
                              : _card(context, feed.rows[index * columns + j], fields, grid, block['layout'] == 'timeline'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.block, p = context.palette;
    final fields = List<String>.from(b['fields']);
    if (widget.pages case final feed?) return _paged(context, feed, fields);
    final allowed = List<String>.from(b['filter'] ?? []);
    final rows = widget.space.posts.where((r) => allowed.isEmpty || allowed.any((tag) => r['tags'].contains(tag))).toList();
    final tags = <String>{for (final r in rows) ...List<String>.from(r['tags'])};
    final selected = tags.contains(filter) ? filter : null;
    if (selected != null) rows.removeWhere((r) => !r['tags'].contains(selected));
    final sort = b['sort'];
    if (sort == 'title') rows.sort((a, b) => a['title'].compareTo(b['title']));
    if (sort == 'date' || sort == 'dateDesc') {
      rows.sort((a, b) {
        final String x = a['fields']['date'] ?? '', y = b['fields']['date'] ?? '';
        if (x.isEmpty != y.isEmpty) return x.isEmpty ? 1 : -1;
        return sort == 'date' ? x.compareTo(y) : y.compareTo(x);
      });
    }
    final grid = b['layout'] == 'grid', timeline = b['layout'] == 'timeline';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${b['label']} · ${rows.length}', style: Theme.of(context).textTheme.titleMedium),
        if (b['tags'] && tags.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tag in tags)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(tag),
                      selected: tag == selected,
                      showCheckmark: false,
                      onSelected: (on) => setState(() {
                        filter = on ? tag : null;
                        limit = 12;
                      }),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text('표시할 글이 없어요.', style: TextStyle(color: p.textMuted)),
          ),
        LayoutBuilder(
          builder: (context, bounds) {
            final columns = grid ? (bounds.maxWidth / 165).floor().clamp(1, 4) : 1;
            final width = (bounds.maxWidth - 12 * (columns - 1)) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [for (final r in rows.take(limit)) SizedBox(width: width, child: _card(context, r, fields, grid, timeline))],
            );
          },
        ),
        if (rows.length > limit)
          Center(
            child: TextButton(onPressed: () => setState(() => limit += 12), child: Text('더 보기 · ${rows.length - limit}개 남음')),
          ),
      ],
    );
  }

  Widget _card(BuildContext context, Json row, List<String> fields, bool grid, bool timeline) {
    final s = readApp(context), p = context.palette, t = Theme.of(context).textTheme, b = widget.block;
    final Json data = row['fields'];
    final Json? panel = row['panel'];
    final replaced = List<String>.from(panel?['replaces'] ?? const []);
    final chips = <String>{
      if (!replaced.contains('status') && fields.contains('status') && (data['status'] ?? '') != '') data['status'],
      if (b['tags']) ...List<String>.from(row['tags']),
    };
    final details = [
      for (final key in fields)
        if (key != 'status' && !(timeline && key == 'date') && (data[key] ?? '') != '') data[key] as String,
    ];
    if (details.isEmpty && !fields.contains('summary')) {
      if (row['fallback'] case {'fields': final List wanted, 'text': final String text} when fields.any(wanted.contains)) details.add(text);
    }
    final String date = fields.contains('date') ? data['date'] ?? '' : '';
    final active = s.chat.roomId == row['id'];
    final unread = s.chat.rooms.any((r) => r.id == row['id'] && s.chat.unread(r));
    final placeholder = ColoredBox(
      color: p.inputFill,
      child: Center(child: Icon(extensionSymbol(context.assistant.extensionFor(widget.space.id)?['icon']) ?? Symbols.image, size: 32, color: p.textMuted)),
    );
    final photo = row['image'] == null
        ? placeholder
        : hubPicture(
            fileUri(s.serverUrl,row['image']).toString(),
            fit: BoxFit.cover,
            cacheWidth: grid ? 640 : 240,
            errorBuilder: (_, _, _) => placeholder,
          );
    final content = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (timeline && fields.contains('date') && !replaced.contains('date'))
            Text(
              date == '' ? '일정 미정' : date,
              style: t.labelMedium!.copyWith(color: p.link, fontWeight: FontWeight.w600),
            ),
          Row(
            children: [
              if (unread)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Badge(backgroundColor: p.accent),
                ),
              Expanded(
                child: Text(
                  row['title'],
                  style: t.titleMedium!.copyWith(fontWeight: FontWeight.w600, color: active ? p.link : null),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                details.join(' · '),
                style: t.bodySmall!.copyWith(color: p.textMuted),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (panel != null) PostPanel(panel),
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final tag in chips)
                    DecoratedBox(
                      decoration: ShapeDecoration(color: active ? p.selected : p.inputFill, shape: const StadiumBorder()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text(
                          tag,
                          style: t.labelSmall!.copyWith(color: p.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    return Semantics(
      key: ValueKey('post-${row['id']}'),
      selected: active,
      child: SoftCard(
        raised: active,
        onTap: () => s.chat.openRoom(row['id']),
        child: grid
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (b['image'])
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(SoftCard.cardRadius - 6),
                        child: AspectRatio(aspectRatio: 1.4, child: photo),
                      ),
                    ),
                  content,
                ],
              )
            : Row(
                children: [
                  if (b['image'])
                    Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(width: timeline ? (isMac ? 56 : 66) : 48, height: timeline ? (isMac ? 76 : 94) : 48, child: photo),
                      ),
                    ),
                  Expanded(child: content),
                ],
              ),
      ),
    );
  }
}

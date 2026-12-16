import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

part 'space_sync.freezed.dart';

@freezed
abstract class SpaceState with _$SpaceState {
  const factory SpaceState({
    List<Space>? index,
    @Default({}) Map<String, Space> details,
    @Default(false) bool busy,
    @Default(false) bool chat,
    String? error,
  }) = _SpaceState;
}

final spaceProvider = NotifierProvider<SpaceController, SpaceState>(SpaceController.new);

class SpaceController extends Notifier<SpaceState> {
  late final app = ref.read(appProvider);
  @override
  SpaceState build() {
    ref.onDispose(() => pauseSpaces(true));
    return const SpaceState();
  }

  HubRepository get repository => app.repository;
  String get roomId => app.chat.roomId;
  Room? get room => app.chat.room;
  void setBusy(bool value) => state = state.copyWith(busy: value);
  SpaceApi? get _api => repository is SpaceApi ? repository as SpaceApi : null;
  List<Space>? get _index => state.index;
  Map<String, Space> get _details => state.details;
  bool get supportsSpaces => app.assistant.value.hasSpaces && _index != null;
  Iterable<Space> get spaces => (_index ?? const <Space>[]).where((s) => (s.forum || !s.attached) && app.assistant.value.hasSpace(s.id));
  List<Space> get pins => spaces.where((s) => s.visible && s.pinned).take(3).toList();
  Space? summary(String? id) => app.assistant.value.hasSpace(id) ? _index?.where((s) => s.id == id).firstOrNull : null;
  Space? get currentSpace => summary(roomId);

  Space? detail(String id) => _details[id];
  BoardPages? _pages;
  BoardPages pagesFor(Space doc) {
    if (_pages == null || !_pages!.source.matches(doc)) _pages = BoardPages(doc);
    return _pages!;
  }

  Json? postFor(Space doc, String id) {
    if (doc.selected?['id'] == id) return doc.selected;
    return doc.posts.where((r) => r['id'] == id).firstOrNull ??
        (_pages?.source.matches(doc) == true ? _pages!.rows.where((r) => r['id'] == id).firstOrNull : null);
  }

  bool get spaceChat => state.chat;
  bool get spaceBusy => state.busy;
  String? get spaceError => state.error;
  int _generation = 0;

  bool _paused = false;

  void showSpaceChat(bool value) {
    state = state.copyWith(chat: value);
  }

  void pauseSpaces(bool pause) {
    _paused = pause;
    if (!pause) return;
    _generation++;
  }

  void resetSpaces() {
    pauseSpaces(true);
    state = const SpaceState();
    _pages = null;
    pauseSpaces(false);
  }

  Future<void> syncSpaces() async {
    final api = _api;
    if (api == null || _paused || !app.assistant.value.hasSpaces) return;
    final token = ++_generation;

    try {
      final items = await api.spaces();
      if (token != _generation) return;
      final open = {roomId, room?.forum};
      final details = <String, Space>{};
      for (final item in items.where((s) => open.contains(s.id))) {
        final cached = _details[item.id];
        final focus = room?.forum == item.id ? roomId : null;
        if (cached != null && cached.matches(item) && (focus == null || cached.page == null || postFor(cached, focus) != null)) {
          details[item.id] = cached;
        } else {
          details[item.id] = focus != null && api is PagedSpaces ? await (api as PagedSpaces).spacePage(item.id, focus: focus) : await api.space(item.id);
          if (token != _generation) return;
        }
      }
      state = state.copyWith(index: items, details: details, error: null);
    } catch (e) {
      // A hub predating spaces can still serve chat, forums and tasks.
      if (token == _generation) state = state.copyWith(error: e.toString());
    }
  }

  void removeArchivedSpace(String id) {
    // Discard an index or detail fetch started before the archive committed.
    _generation++;
    state = state.copyWith(index: _index?.where((s) => s.id != id).toList(), details: {..._details}..remove(id));
  }

  Future<String?> writeSpace(Space space, String command, Json body) async {
    if (spaceBusy) return '저장 중이에요. 잠시 후 다시 시도해 주세요.';
    final api = _api!;
    state = state.copyWith(busy: true);
    try {
      final result = await api.updateSpace(space.id, command, {'revision': space.revision, ...body});
      if (!ref.mounted || api != _api || _paused) return null;
      _generation++;
      state = state.copyWith(
        index: [for (final item in _index!) item.id == result.id ? result : item],
        details: {..._details, space.id: result},
      );
      return null;
    } catch (e) {
      if (ref.mounted && api == _api && !_paused) await syncSpaces();
      return e.toString().contains('409') ? '화면이 바뀌었어요. 최신 내용을 확인하고 다시 저장해 주세요.' : e.toString();
    } finally {
      if (ref.mounted && api == _api) state = state.copyWith(busy: false);
    }
  }
}

/// Keep loaded cards and filters across a detail visit or a Fold posture change.
class BoardPages {
  BoardPages(this.source) {
    replace(source);
  }
  final Space source;
  String query = '';
  String? tag;
  final rows = <Json>[];
  List<String> tags = [];
  int total = 0;
  int? next;
  void replace(Space result, {bool append = false}) {
    if (!append) rows.clear();
    rows.addAll(result.posts);
    total = result.page?['total'] ?? rows.length;
    next = result.page?['next'];
    tags = result.page != null ? List<String>.from(result.page!['tags']) : {for (final r in rows) ...List<String>.from(r['tags'])}.toList();
  }
}

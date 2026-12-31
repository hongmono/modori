import 'dart:async';

import 'package:modori/core/ui/haptics.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show ValueNotifier, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/command_list.dart';
import 'package:modori/features/spaces/domain/spaces.dart';

part 'chat_controller.freezed.dart';

/// A reply while it is written. It is not [worded] before its first word.
/// [message] is what will take its place, once that is known.
typedef ReplyDraft = ({int turn, bool worded, String? message});

@freezed
abstract class ChatState with _$ChatState {
  const factory ChatState({
    @Default('chat') String roomId,
    @Default(RoomDirectory([], [])) RoomDirectory directory,
    @Default([]) List<ChatMessage> messages,
    @Default({}) Map<String, int> seen,
    String? version,
    String? error,
    int? more,
    @Default(false) bool sending,
    ChatMessage? quote,
    @Default([]) List<PlatformFile> attachments,
    @Default('') String draft,
    String? linked,

    /// Rooms where a reply is being written.
    @Default({}) Map<String, ReplyDraft> writing,
  }) = _ChatState;
}

final chatProvider = NotifierProvider<ChatController, ChatState>(ChatController.new);

class ChatController extends Notifier<ChatState> {
  late final app = ref.read(appProvider);
  late final _prefs = app.prefs;
  late final commands = CommandList(_prefs);
  static const _alerts = MethodChannel('modori/alerts');
  HubRepository get repository => app.repository;
  String get serverUrl => app.serverUrl;
  bool get _disposed => !ref.mounted;
  bool get _active => app.active;
  AppTab get tab => app.tab;
  @override
  ChatState build() {
    draft = _prefs.getString('draft') ?? '';
    return ChatState(draft: draft);
  }

  String get roomId => state.roomId;
  RoomDirectory get directory => state.directory;
  set directory(RoomDirectory value) => state = state.copyWith(directory: value);
  List<ChatMessage> get messages => state.messages;
  set messages(List<ChatMessage> value) {
    // The reply and what was shown of it change places in one frame.
    final draft = state.writing[roomId];
    final here = draft?.message != null && value.any((m) => m.id == draft!.message);
    if (here && draft!.worded) written[draft.message!] = draft.turn;
    state = state.copyWith(messages: value, writing: here ? ({...state.writing}..remove(roomId)) : state.writing);
  }

  /// Replies that were read while they were written, with the [ReplyDraft.turn]
  /// of each. They are in their place already.
  final written = <String, int>{};
  final _texts = <String, ValueNotifier<String>>{};
  int _turn = 0;

  /// What there is so far of the reply in this room.
  ValueNotifier<String> writtenIn(String room) => _texts.putIfAbsent(room, () => ValueNotifier(''));

  // A card is drawn when it is whole.
  static final _card = RegExp(r'^\s*(```|~~~)\s*(html|a2ui)', multiLine: true, caseSensitive: false);

  /// Takes one event of [WritingEvents].
  void writing(Json event) {
    if (_disposed) return;
    final room = event['room'] as String?;
    if (room == null) {
      if (state.writing.isNotEmpty) state = state.copyWith(writing: const {});
      return;
    }
    final draft = state.writing[room];
    if (event['text'] case final String text) {
      final shown = text.split(_card).first.trimRight();
      if (shown.isNotEmpty) writtenIn(room).value = shown;
      final next = (turn: draft != null && draft.message == null ? draft.turn : ++_turn, worded: shown.isNotEmpty, message: null);
      if (draft != next) _draft(room, next);
      return;
    }
    if (draft == null) return;
    final message = event['message'] as String?;
    // It stays until the message itself is read, unless nobody looks or that takes too long.
    if (message == null || room != roomId || messages.any((m) => m.id == message)) return _draft(room, null);
    final last = (turn: draft.turn, worded: draft.worded, message: message);
    _draft(room, last);
    Timer(const Duration(seconds: 8), () {
      if (!_disposed && state.writing[room] == last) _draft(room, null);
    });
  }

  /// The reply that is being written in the open room.
  ReplyDraft? get reply => state.writing[roomId];

  void _draft(String room, ReplyDraft? draft) => state = state.copyWith(writing: {...state.writing}..remove(room)..addAll({room: ?draft}));
  String? get chatError => state.error;
  set chatError(String? value) => state = state.copyWith(error: value);
  int? get more => state.more;
  set more(int? value) => state = state.copyWith(more: value);
  String? get _loadedVersion => state.version;
  set _loadedVersion(String? value) => state = state.copyWith(version: value);
  bool sending = false;
  late String draft;

  // The text editor owns keystrokes. Publish external edits, files, quotes and sends only.
  void _publishComposer() {
    if (!ref.mounted) return;
    state = state.copyWith(draft: draft, linked: linkedDraft, sending: sending, quote: quote, attachments: List.of(attachments));
  }

  void reset() {
    _generation++;
    commands.reset();
    _quotes.clear();
    _attachments.clear();
    _linkedDrafts.clear();
    _lastPages.clear();
    ownIcons = const [];
    _openingRoom = true;
    draft = _prefs.getString('draft') ?? '';
    state = ChatState(draft: draft);
  }

  Conversations? get conversations => repository is Conversations ? repository as Conversations : null;

  List<Room> get rooms => directory.rooms;
  List<Channel> get channels => directory.channels
      .where((c) => (app.assistant.value.unified || c.id != 'design') && app.assistant.value.hasChannel(c.id))
      .toList();

  Future<String?> saveNavigation(Json change) async {
    final api = repository;
    if (api is! NavigationApi) return '허브를 업데이트해 주세요.';
    return _saveChannels(() => (api as NavigationApi).saveNavigation(change));
  }

  bool get supportsLooks => repository is LooksApi && directory.looks != null;
  ChannelLook? look(String id) => directory.looks?[id];

  /// The sidebar row keeps its own name. The assistant's name belongs to the profile.
  String get mainTitle => look('chat')?.title ?? '대화';

  Future<String?> saveLook(String id, Json change) async {
    final api = repository;
    if (!supportsLooks) return '허브를 업데이트해 주세요.';
    return _saveChannels(() => (api as LooksApi).saveLook(id, change));
  }

  /// The owner's own icons as last read, so the editor opens with them.
  List<OwnIcon> ownIcons = const [];
  int _iconReads = 0;

  Future<void> loadIcons() async {
    final api = repository;
    if (api is! LooksApi) return;
    final read = ++_iconReads;
    try {
      final rows = await (api as LooksApi).icons();
      // A slower answer from before a deletion must not bring the icon back.
      if (_disposed || api != repository || read != _iconReads) return;
      ownIcons = readIcons(rows);
      if (rows != null) await KeptIcons.only({for (final own in ownIcons) own.icon.file!.split('/').last});
    } catch (_) {
      // The provided icons and uploads work without the list.
    }
  }

  Future<String?> deleteIcon(OwnIcon own) async {
    final api = repository;
    if (api is! LooksApi) return '허브를 업데이트해 주세요.';
    final error = await _saveChannels(
      () => (api as LooksApi).deleteIcon(own.icon.file!.split('/').last, [for (final c in own.usedBy) c.id]),
    );
    await loadIcons();
    return error;
  }

  Future<String?> _saveChannels(Future<void> Function() save) async {
    final api = repository;
    try {
      await save();
      if (!_disposed && api == repository) await app.refreshChannels();
      return null;
    } catch (error) {
      return error.toString().contains('409') ? '내용이 바뀌었어요. 다시 시도해 주세요.' : error.toString();
    } finally {
      if (!_disposed && api == repository) await syncChat();
    }
  }

  Channel? get activeChannel {
    final id = room?.forum ?? roomId;
    return channels.where((c) => c.id == id).firstOrNull;
  }

  bool get showingForum => room?.forum == null && activeChannel?.isForum == true;
  Iterable<Room> threads(String forum) => rooms.where((r) => r.forum == forum);
  void backToParent() {
    if (_fromTasks) {
      _fromTasks = false;
      app.selectTab(AppTab.tasks);
    } else {
      openRoom(room?.forum ?? 'chat', conversation: true);
    }
  }

  Room? get room => _find(roomId);
  Room? _find(String id) =>
      rooms.where((r) => r.id == id).firstOrNull ?? workThread(id);

  /// The thread of a piece of work. Null for channels, and once it is too old to be listed.
  Room? workThread(String id) =>
      directory.threads.where((r) => r.id == id).firstOrNull;

  /// The threads that wait for an answer of the owner.
  List<Room> get waitingWork => [
    for (final work in directory.threads)
      if (work.state == ThreadState.needsInput && work.archived != true) work,
  ];
  void openWork(String id) {
    final list = app.tab == AppTab.tasks;
    openRoom(id, conversation: true);
    _fromTasks = list;
  }

  /// The open thread was reached from the page of work, so going back leads there.
  bool _fromTasks = false;

  /// Stops the work whose thread is open.
  Future<String?> stopWork() async {
    try {
      await conversations!.action(roomId, 'stop', const {});
      await syncChat();
      return null;
    } catch (_) {
      return '멈추지 못했어요. 연결을 확인해 주세요.';
    }
  }

  /// Puts the thread away, or takes it out again.
  Future<String?> archiveWork(String id, bool archived) async {
    try {
      await conversations!.action(id, 'archive', {'archived': archived});
      await Future.wait([syncChat(), app.work.syncSessions(quiet: true)]);
      return null;
    } catch (_) {
      return archived ? '보관하지 못했어요. 연결을 확인해 주세요.' : '꺼내지 못했어요. 연결을 확인해 주세요.';
    }
  }

  bool get alerts => roomId == 'alerts';
  bool get readOnly => room?.readOnly == true || app.assistant.value.extensionFor(roomId)?['speaker'] != null;

  /// A channel can do without the composer and still have buttons to press.
  bool get writable => !readOnly && !alerts && room?.input != false;

  int _generation = 0;

  /// Nothing of the room to show yet: not in the page cache, nor read before in this session.
  bool get loadingRoom => conversations != null && _loadedVersion == null && chatError == null && !showingForum;

  // The newest page of the rooms read last, by room. The core's cache only
  // answers for the exact revision; this one stands in until the newer page comes.
  final _lastPages = <String, (String, MessagePage)>{};
  void _keepPage(String id, String version, MessagePage page) {
    _lastPages.remove(id);
    _lastPages[id] = (version, page);
    while (_lastPages.length > 8) {
      _lastPages.remove(_lastPages.keys.first);
    }
  }

  final _quotes = <String, ChatMessage>{};
  ChatMessage? get quote => _quotes[roomId];
  void replyTo(ChatMessage? message) {
    if (message == null) {
      _quotes.remove(roomId);
    } else if (message.room == roomId) {
      _quotes[roomId] = message;
    }
    _publishComposer();
  }

  String _readKey(String id) => 'read.$serverUrl.$id';
  // The original local counter followed room activity (including the owner's own posts).
  // Keep it separate from the new, server-backed engine message cursor.
  bool tracksReads(Room r) => repository is OwnerReads && r.readSeq != null;
  String _seenKey(String id) => 'seen.$serverUrl.$id';
  int seenThrough(Room r) {
    final pending = _prefs.getInt(_seenKey(r.id)) ?? 0;
    return pending > (r.readSeq ?? 0) ? pending : r.readSeq ?? 0;
  }

  int unreadCount(Room r) {
    if (!tracksReads(r)) return r.activity > (_prefs.getInt(_readKey(r.id)) ?? 0) ? 1 : 0;
    if (r.lastReply <= seenThrough(r)) return 0;
    return r.unreadCount;
  }

  bool unread(Room r) => unreadCount(r) > 0;
  int channelUnreadCount(String id) {
    // A forum lists posts. An HTML space can also have its own room without any posts.
    final posts = threads(id);
    if (posts.isNotEmpty) return posts.where(unread).length;
    final root = rooms.where((r) => r.id == id).firstOrNull;
    return root == null ? 0 : unreadCount(root);
  }

  void markRead() {
    final current = room;
    if (!_active ||
        tab != AppTab.chat ||
        current == null ||
        showingForum ||
        tracksReads(current) ||
        _loadedVersion != (current.version ?? 'empty')) {
      return;
    }
    if (unread(current)) {
      _prefs.setInt(_readKey(roomId), current.activity);
      state = state.copyWith(seen: {...state.seen, roomId: current.activity});
    }
  }

  final _publishing = <String>{};
  Future<void> _publishSeen(Room r) async {
    final key = _seenKey(r.id);
    final seq = seenThrough(r);
    if (seq <= (r.readSeq ?? 0) || !_publishing.add(key)) return;
    try {
      await (repository as OwnerReads).markRead(r.id, seq);
    } catch (_) {
      // A later directory sync retries the persisted cursor, even in a different room.
      return;
    } finally {
      _publishing.remove(key);
    }
    // Scrolling can advance the cursor while the first HTTP write is in flight.
    if (!_disposed && key == _seenKey(r.id) && seenThrough(r) > seq) unawaited(_publishSeen(r));
  }

  // A navigation, unlike a rebuild, resize or background sync, opens the room once.
  bool _openingRoom = true;
  bool takeRoomOpen(String id) {
    if (!_openingRoom || !_active || _disposed || tab != AppTab.chat || roomId != id) return false;
    _openingRoom = false;
    return true;
  }

  void sawMessage(String id, int seq) {
    final r = room;
    if (!_active || _disposed || tab != AppTab.chat || roomId != id || r == null || !tracksReads(r) || seq <= seenThrough(r)) return;
    _prefs.setInt(_seenKey(id), seq);
    final engine = messages.where((m) => !m.mine);
    final remaining = engine.where((m) => m.seq > seq);
    unawaited(
      _dismissNotifications(id, seq, r.forum == null ? remaining.length : remaining.take(1).length, [
        for (final m in engine)
          if (m.seq <= seq) m.id,
      ]),
    );
    unawaited(_publishSeen(r));
    state = state.copyWith(seen: {...state.seen, id: seq});
  }

  Future<void> _dismissNotifications(String id, int seq, int count, List<String> ids) async {
    try {
      await _alerts.invokeMethod<void>('readThrough', {'base': serverUrl, 'room': id, 'seq': seq, 'count': count, 'ids': ids});
    } on MissingPluginException {
      // Desktop and widget tests have no Android notification tray.
    } on PlatformException {
      // The authenticated delivery stream will reconcile the notification.
    }
  }

  final _attachments = <String, List<PlatformFile>>{};
  List<PlatformFile> get attachments => _attachments.putIfAbsent(roomId, () => []);
  String _draftKey(String id) => id == 'chat' ? 'draft' : 'draft.$id';

  // Only the plain draft goes to preferences or the hub.
  final _linkedDrafts = <String, String>{};
  String? get linkedDraft => _linkedDrafts[roomId];
  Completer<void>? _draftLock;
  Future<void> get readyForDraft => _draftLock?.future ?? Future.value();
  int get chatSlots => 10 - (_attachments['chat']?.length ?? 0);

  String? prepareChatDraft(String text, [List<PlatformFile> files = const []]) {
    if (files.length > chatSlots) return '첨부 파일은 한 번에 10개까지 넣을 수 있어요.';
    openRoom('chat', conversation: true);
    const marker = '\uFFFC';
    final incoming = text.replaceAll(marker, '');
    final addition = (draft.isNotEmpty && incoming.isNotEmpty ? '\n' : '') + incoming;
    final linked = linkedDraft ?? draft + marker * attachments.length;
    attachments.addAll(files);
    setDraft(draft + addition, linked: linked + addition + marker * files.length);
    _publishComposer();
    return null;
  }

  void attach(List<PlatformFile> picked, {int? at}) {
    attachments.insertAll(at ?? attachments.length, picked.take(10 - attachments.length));
    _publishComposer();
  }

  void removeAttachment(int i) {
    final linked = linkedDraft;
    if (linked != null) {
      final positions = '\uFFFC'.allMatches(linked).toList();
      if (i < positions.length) {
        final marker = positions[i];
        _linkedDrafts[roomId] = linked.replaceRange(marker.start, marker.end, '');
      }
    }
    attachments.removeAt(i);
    _publishComposer();
  }

  void openRoom(String id, {bool conversation = false}) {
    _openingRoom = true;
    _fromTasks = false;
    app.boards.showSpaceChat(conversation);
    app.showConversation();
    if (roomId != id) {
      state = state.copyWith(roomId: id);
      draft = _prefs.getString(_draftKey(id)) ?? '';
      final api = conversations;
      final version = room?.version ?? 'empty';
      final cached = room != null && api is RecentRooms ? (api as RecentRooms).cachedMessages(id, version) : null;
      // A room read before in this session opens on its last page while the newer one loads.
      final (shown, page) = cached != null ? (version, cached) : _lastPages[id] ?? (null, null);
      messages = page?.messages ?? [];
      more = page?.more;
      _loadedVersion = shown;
      chatError = null;
    }
    markRead();
    _publishComposer();
    syncChat();
  }

  Future<void> syncChat({bool force = false, bool chatOnly = false}) async {
    final api = conversations;
    if (api == null || _disposed) return;
    final screens = chatOnly ? null : app.boards.syncSpaces();
    final token = ++_generation;
    final id = roomId;

    try {
      final result = await api.directory();
      if (token != _generation || _disposed) return;

      directory = result;
      for (final r in rooms.followedBy(result.threads)) {
        if (tracksReads(r) && seenThrough(r) > r.readSeq!) unawaited(_publishSeen(r));
      }
      if (!_prefs.containsKey('readInitialized.$serverUrl')) {
        for (final r in rooms) {
          if (r.activity > 0) _prefs.setInt(_readKey(r.id), r.activity);
        }
        _prefs.setBool('readInitialized.$serverUrl', true);
      }
      chatError = null;
      if (showingForum || app.assistant.value.screenTitle(id) != null) return;
      final current = _find(id);
      if (force || _loadedVersion == null || (current?.version ?? 'empty') != _loadedVersion) {
        final page = api is RecentRooms
            ? await (api as RecentRooms).latestMessages(id, current?.version ?? 'empty')
            : await api.messages(id);
        if (token != _generation || _disposed) return;

        final old = messages;
        final latestIds = page.messages.map((m) => m.id).toSet();
        final overlap = old.isNotEmpty && page.messages.any((m) => m.id == old.first.id);
        if (!overlap || old.length <= 50) {
          messages = page.messages;
          more = page.more;
        } else {
          messages = [...page.messages, ...old.where((m) => !latestIds.contains(m.id))];
        }
        // A reply that is read at once wakes no phone, so this is where it is felt.
        final reply = messages.where((m) => !m.mine).firstOrNull;
        if (_active && defaultTargetPlatform != TargetPlatform.macOS && old.isNotEmpty && reply != null && reply.seq > old.first.seq && app.now().difference(reply.at).inSeconds < 10) {
          Haptics.play(Touch.send, Impact.light);
        }
        _loadedVersion = current?.version ?? 'empty';
        _keepPage(id, _loadedVersion!, page);
      }
    } catch (e) {
      if (!_disposed && token == _generation) chatError = e.toString();
    } finally {
      if (!_disposed && token == _generation) {
        markRead();

        await screens;
      }
    }
  }

  /// Opens a room at one of its messages, reading back as far as that takes.
  Future<void> showMessage(String room, int seq) async {
    openRoom(room, conversation: true);
    await syncChat();
    for (var pages = 0; pages < 20 && !_disposed && roomId == room && more != null && messages.every((m) => m.seq > seq); pages++) {
      final before = more;
      await older();
      if (more == before) break;
    }
    if (_disposed || roomId != room) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => app.revealMessage?.call(seq));
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> older() async {
    final hub = repository;
    final cursor = more, id = roomId;
    if (cursor == null) return;
    try {
      final page = await conversations!.messages(id, before: cursor);
      if (_disposed || hub != repository || id != roomId || more != cursor) return;
      messages = [...messages, ...page.messages];
      more = page.more;
    } catch (e) {
      if (!_disposed && hub == repository) chatError = e.toString();
    }
  }

  Future<void> act(ChatMessage message, String command, Json data) async {
    final api = conversations!;
    try {
      await api.action(message.room, command, {'messageId': message.id, ...data});
      if (_disposed || api != conversations) return;
      if (message.room == 'chat' &&
          command == 'react' &&
          !message.ownerReactions.contains(data['emoji']) &&
          const {'❤️', '👍', '😂'}.contains(data['emoji'])) {
        app.character.signal(CharacterMood.happy);
      }
      if (command == 'answer' || command == 'edit' || command == 'react') {
        // A card can be on an older page. Refresh that page too.
        if (messages.indexOf(message) >= 50) {
          final page = await conversations!.messages(message.room, before: message.seq + 1);
          if (!_disposed && api == conversations && roomId == message.room && page.messages.isNotEmpty) {
            messages = [
              for (final m in messages)
                if (m.id == message.id) page.messages.first else m,
            ];
          }
        }
      }
    } finally {
      if (!_disposed && api == conversations) await syncChat(force: true);
    }
  }

  void setDraft(String text, {String? linked}) {
    if (linked == null || linked == text) {
      _linkedDrafts.remove(roomId);
    } else {
      _linkedDrafts[roomId] = linked;
    }
    if (roomId == 'chat' && draft != text) app.character.typed(text.isNotEmpty);
    draft = text;
    _prefs.setString(_draftKey(roomId), text);
  }

  Future<void> sendSetting(String command) => sendText(command);

  /// Sends to the assistant from another screen. The chat's own draft, quote and files stay.
  Future<void> sendText(String text) async {
    final hub = repository, api = conversations;
    if (api == null) {
      final request = await hub.sendRequest(text);
      if (!_disposed && hub == repository) app.overview.addRequest(request);
      return;
    }
    await api.action('chat', 'send', {'text': text});
    if (!_disposed && hub == repository) await syncChat(force: true);
  }

  /// Snapshot the outgoing draft so the next one can be typed while the request is in flight.
  Future<String?> sendDraft() async {
    final text = draft.trim();
    if ((text.isEmpty && attachments.isEmpty) || sending || !writable) return null;
    final id = roomId;
    final hub = repository;
    final outgoing = draft;
    final parent = quote;
    final links = linkedDraft;
    final api = conversations;
    _draftLock = Completer<void>();
    sending = true;
    setDraft('');
    _publishComposer();
    try {
      if (api != null) {
        Haptics.play(Touch.send, Impact.light);
        await api.action(id, 'send', {'text': text, if (parent != null) 'replyTo': parent.id}, files: List.of(attachments));
        if (_disposed || hub != repository) return null;
        if (_quotes[id] == parent) _quotes.remove(id);
        _attachments.remove(id);
        await syncChat(force: true);
        return null;
      }
      final r = await repository.sendRequest(text);
      if (!_disposed && hub == repository) app.overview.addRequest(r);
      return null;
    } catch (e) {
      if (_disposed || hub != repository) return null;
      if (e is HubUnreachable && e.message.startsWith('전송 대기 중')) {
        if (_quotes[id] == parent) _quotes.remove(id);
        _attachments.remove(id);
        return e.message;
      }
      if (id == 'chat') app.character.signal(CharacterMood.embarrassed, ms: 2600);
      final next = _prefs.getString(_draftKey(id)) ?? '';
      final restored = [outgoing, next].where((part) => part.isNotEmpty).join('\n');
      if (links != null) _linkedDrafts[id] = links + restored.substring(outgoing.length);
      if (roomId == id) draft = restored;
      _prefs.setString(_draftKey(id), restored);
      return e.toString();
    } finally {
      sending = false;
      _draftLock?.complete();
      _draftLock = null;
      _publishComposer();
    }
  }
}
